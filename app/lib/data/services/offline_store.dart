import 'dart:convert';

import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/offline_models.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Persistent local storage contract for offline cards, cached map points,
/// and Outbox drafts (`client_uuid`-deduplicated).
abstract interface class OfflineStore {
  Future<List<SavedOfflineCard>> loadSavedCards();
  Future<SavedOfflineCard?> getSavedCard(String pointId);
  Future<void> upsertSavedCard(SavedOfflineCard card);
  Future<void> deleteSavedCard(String pointId);

  Future<List<MapPoint>> loadCachedMapPoints();
  Future<void> saveCachedMapPoints(List<MapPoint> points);

  Future<List<OutboxDraft>> loadOutboxDrafts();
  Future<void> upsertOutboxDraft(OutboxDraft draft);
  Future<void> updateOutboxError(String clientUuid, String? errorMessage);
  Future<void> deleteOutboxDraft(String clientUuid);
}

/// Real SQLite implementation backed by `sqflite` (`bananada_offline.db`).
class SqfliteOfflineStore implements OfflineStore {
  SqfliteOfflineStore({this.dbFileName = 'bananada_offline.db'});

  final String dbFileName;
  Database? _db;
  Future<Database>? _openingFuture;

  Future<Database> _open() async {
    final existing = _db;
    if (existing != null && existing.isOpen) {
      return existing;
    }
    final inFlight = _openingFuture;
    if (inFlight != null) {
      return inFlight;
    }
    final future = _openInternal();
    _openingFuture = future;
    try {
      final db = await future;
      _db = db;
      return db;
    } finally {
      _openingFuture = null;
    }
  }

  Future<Database> _openInternal() async {
    final baseDir = await getDatabasesPath();
    final dbPath = p.join(baseDir, dbFileName);
    return openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE saved_offline_cards (
            point_id TEXT PRIMARY KEY,
            point_json TEXT NOT NULL,
            detail_json TEXT,
            tile_count INTEGER NOT NULL DEFAULT 0,
            size_bytes INTEGER NOT NULL DEFAULT 0,
            saved_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE cached_map_points (
            point_id TEXT PRIMARY KEY,
            point_json TEXT NOT NULL,
            updated_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE outbox_drafts (
            client_uuid TEXT PRIMARY KEY,
            point_id TEXT NOT NULL,
            point_title TEXT NOT NULL,
            draft_type TEXT NOT NULL,
            payload_json TEXT NOT NULL,
            created_at TEXT NOT NULL,
            last_error TEXT
          )
        ''');
      },
    );
  }

  @override
  Future<List<SavedOfflineCard>> loadSavedCards() async {
    try {
      final db = await _open();
      final rows = await db.query(
        'saved_offline_cards',
        orderBy: 'saved_at DESC',
      );
      final cards = <SavedOfflineCard>[];
      for (final row in rows) {
        final parsed = _parseSavedRow(row);
        if (parsed != null) {
          cards.add(parsed);
        }
      }
      return List<SavedOfflineCard>.unmodifiable(cards);
    } catch (_) {
      return const <SavedOfflineCard>[];
    }
  }

  @override
  Future<SavedOfflineCard?> getSavedCard(String pointId) async {
    try {
      final db = await _open();
      final rows = await db.query(
        'saved_offline_cards',
        where: 'point_id = ?',
        whereArgs: <Object>[pointId],
        limit: 1,
      );
      if (rows.isEmpty) {
        return null;
      }
      return _parseSavedRow(rows.first);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> upsertSavedCard(SavedOfflineCard card) async {
    try {
      final db = await _open();
      await db.insert(
        'saved_offline_cards',
        <String, Object?>{
          'point_id': card.point.id,
          'point_json': jsonEncode(card.point.toCacheJson()),
          'detail_json':
              card.detailJson != null ? jsonEncode(card.detailJson) : null,
          'tile_count': card.tileCount,
          'size_bytes': card.sizeBytes,
          'saved_at': card.savedAt.toUtc().toIso8601String(),
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Non-fatal persistence failure on restricted environments.
    }
  }

  @override
  Future<void> deleteSavedCard(String pointId) async {
    try {
      final db = await _open();
      await db.delete(
        'saved_offline_cards',
        where: 'point_id = ?',
        whereArgs: <Object>[pointId],
      );
    } catch (_) {
      // Ignore storage errors on cleanup.
    }
  }

  @override
  Future<List<MapPoint>> loadCachedMapPoints() async {
    try {
      final db = await _open();
      final rows = await db.query(
        'cached_map_points',
        orderBy: 'updated_at DESC',
        limit: 600,
      );
      final out = <MapPoint>[];
      for (final row in rows) {
        try {
          final map = jsonDecode(row['point_json']! as String);
          if (map is Map<String, dynamic>) {
            out.add(MapPoint.fromRpcJson(map));
          }
        } catch (_) {
          // Skip malformed cached row.
        }
      }
      return List<MapPoint>.unmodifiable(out);
    } catch (_) {
      return const <MapPoint>[];
    }
  }

  @override
  Future<void> saveCachedMapPoints(List<MapPoint> points) async {
    if (points.isEmpty) {
      return;
    }
    try {
      final db = await _open();
      final batch = db.batch();
      final capped = points.take(500);
      for (final point in capped) {
        if (point.isDemo) continue;
        batch.insert(
          'cached_map_points',
          <String, Object?>{
            'point_id': point.id,
            'point_json': jsonEncode(point.toCacheJson()),
            'updated_at': point.updatedAt.toUtc().toIso8601String(),
          },
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      await batch.commit(noResult: true);
    } catch (_) {
      // Best-effort cache write.
    }
  }

  @override
  Future<List<OutboxDraft>> loadOutboxDrafts() async {
    try {
      final db = await _open();
      final rows = await db.query(
        'outbox_drafts',
        orderBy: 'created_at ASC',
      );
      final out = <OutboxDraft>[];
      for (final row in rows) {
        try {
          final rawPayload = jsonDecode(row['payload_json']! as String);
          if (rawPayload is! Map<String, dynamic>) continue;
          out.add(
            OutboxDraft(
              clientUuid: row['client_uuid']! as String,
              pointId: row['point_id']! as String,
              pointTitle: row['point_title']! as String,
              draftType: OutboxDraftType.fromApi(row['draft_type'] as String?),
              payload: rawPayload,
              createdAt: DateTime.tryParse(row['created_at']! as String) ??
                  DateTime.now().toUtc(),
              lastError: row['last_error'] as String?,
            ),
          );
        } catch (_) {
          // Skip malformed draft row.
        }
      }
      return List<OutboxDraft>.unmodifiable(out);
    } catch (_) {
      return const <OutboxDraft>[];
    }
  }

  @override
  Future<void> upsertOutboxDraft(OutboxDraft draft) async {
    try {
      final db = await _open();
      await db.insert(
        'outbox_drafts',
        <String, Object?>{
          'client_uuid': draft.clientUuid,
          'point_id': draft.pointId,
          'point_title': draft.pointTitle,
          'draft_type': draft.draftType.apiValue,
          'payload_json': jsonEncode(draft.payload),
          'created_at': draft.createdAt.toUtc().toIso8601String(),
          'last_error': draft.lastError,
        },
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    } catch (_) {
      // Best-effort write.
    }
  }

  @override
  Future<void> updateOutboxError(String clientUuid, String? errorMessage) async {
    try {
      final db = await _open();
      await db.update(
        'outbox_drafts',
        <String, Object?>{'last_error': errorMessage},
        where: 'client_uuid = ?',
        whereArgs: <Object>[clientUuid],
      );
    } catch (_) {
      // Ignore error update failure.
    }
  }

  @override
  Future<void> deleteOutboxDraft(String clientUuid) async {
    try {
      final db = await _open();
      await db.delete(
        'outbox_drafts',
        where: 'client_uuid = ?',
        whereArgs: <Object>[clientUuid],
      );
    } catch (_) {
      // Ignore delete failure.
    }
  }

  SavedOfflineCard? _parseSavedRow(Map<String, Object?> row) {
    try {
      final pointRaw = jsonDecode(row['point_json']! as String);
      if (pointRaw is! Map<String, dynamic>) return null;
      final detailStr = row['detail_json'] as String?;
      Map<String, dynamic>? detailMap;
      if (detailStr != null && detailStr.isNotEmpty) {
        final decoded = jsonDecode(detailStr);
        if (decoded is Map<String, dynamic>) {
          detailMap = decoded;
        }
      }
      return SavedOfflineCard(
        point: MapPoint.fromRpcJson(pointRaw),
        detailJson: detailMap,
        tileCount: (row['tile_count'] as int?) ?? 0,
        sizeBytes: (row['size_bytes'] as int?) ?? 0,
        savedAt: DateTime.tryParse((row['saved_at'] as String?) ?? '') ??
            DateTime.now().toUtc(),
      );
    } catch (_) {
      return null;
    }
  }
}

/// Fast in-memory implementation for unit/widget tests and fallback mode.
class InMemoryOfflineStore implements OfflineStore {
  final Map<String, SavedOfflineCard> _saved = <String, SavedOfflineCard>{};
  final Map<String, MapPoint> _cachedPoints = <String, MapPoint>{};
  final Map<String, OutboxDraft> _drafts = <String, OutboxDraft>{};

  @override
  Future<List<SavedOfflineCard>> loadSavedCards() async {
    final list = _saved.values.toList()
      ..sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return List<SavedOfflineCard>.unmodifiable(list);
  }

  @override
  Future<SavedOfflineCard?> getSavedCard(String pointId) async =>
      _saved[pointId];

  @override
  Future<void> upsertSavedCard(SavedOfflineCard card) async {
    _saved[card.point.id] = card;
  }

  @override
  Future<void> deleteSavedCard(String pointId) async {
    _saved.remove(pointId);
  }

  @override
  Future<List<MapPoint>> loadCachedMapPoints() async =>
      List<MapPoint>.unmodifiable(_cachedPoints.values);

  @override
  Future<void> saveCachedMapPoints(List<MapPoint> points) async {
    for (final point in points) {
      if (!point.isDemo) {
        _cachedPoints[point.id] = point;
      }
    }
  }

  @override
  Future<List<OutboxDraft>> loadOutboxDrafts() async {
    final list = _drafts.values.toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return List<OutboxDraft>.unmodifiable(list);
  }

  @override
  Future<void> upsertOutboxDraft(OutboxDraft draft) async {
    _drafts[draft.clientUuid] = draft;
  }

  @override
  Future<void> updateOutboxError(String clientUuid, String? errorMessage) async {
    final cur = _drafts[clientUuid];
    if (cur != null) {
      _drafts[clientUuid] = OutboxDraft(
        clientUuid: cur.clientUuid,
        pointId: cur.pointId,
        pointTitle: cur.pointTitle,
        draftType: cur.draftType,
        payload: cur.payload,
        createdAt: cur.createdAt,
        lastError: errorMessage,
      );
    }
  }

  @override
  Future<void> deleteOutboxDraft(String clientUuid) async {
    _drafts.remove(clientUuid);
  }
}
