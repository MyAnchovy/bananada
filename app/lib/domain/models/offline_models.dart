import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:flutter/foundation.dart';

/// Persisted offline card stored in SQLite (`saved_offline_cards`),
/// combining point metadata, optional full [PointDetail] JSON, and downloaded
/// 2x2 km micro-map tile metrics.
@immutable
final class SavedOfflineCard {
  const SavedOfflineCard({
    required this.point,
    required this.savedAt,
    this.detailJson,
    this.tileCount = 0,
    this.sizeBytes = 0,
  });

  final MapPoint point;
  final DateTime savedAt;
  final Map<String, dynamic>? detailJson;
  final int tileCount;
  final int sizeBytes;

  PointDetail? get parsedDetail {
    final raw = detailJson;
    if (raw == null) {
      return null;
    }
    try {
      return PointDetail.fromRpcJson(raw);
    } catch (_) {
      return null;
    }
  }

  String get formattedSize {
    if (sizeBytes <= 0) {
      return 'Текст и координаты';
    }
    if (sizeBytes < 1024 * 1024) {
      final kb = (sizeBytes / 1024).round().clamp(1, 999);
      return '$kb КБ ($tileCount тайлов)';
    }
    final mb = sizeBytes / (1024 * 1024);
    return '${mb.toStringAsFixed(1)} МБ ($tileCount тайлов)';
  }
}

/// Supported offline Outbox draft operations queued when network is unavailable.
enum OutboxDraftType {
  measurement('measurement', 'Замер воды (PPM/pH)'),
  teaReview('tea_review', 'Отзыв о чае на воде'),
  checkin('checkin', 'Отметка чаепития'),
  comment('comment', 'Комментарий'),
  cacheFind('cache_find', 'Отметка поиска тайника');

  const OutboxDraftType(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static OutboxDraftType fromApi(String? value) {
    return switch (value) {
      'measurement' => OutboxDraftType.measurement,
      'tea_review' => OutboxDraftType.teaReview,
      'checkin' => OutboxDraftType.checkin,
      'comment' => OutboxDraftType.comment,
      'cache_find' => OutboxDraftType.cacheFind,
      _ => OutboxDraftType.comment,
    };
  }
}

/// Persistent offline draft queued for idempotent replay via `clientUuid`.
@immutable
final class OutboxDraft {
  const OutboxDraft({
    required this.clientUuid,
    required this.pointId,
    required this.pointTitle,
    required this.draftType,
    required this.payload,
    required this.createdAt,
    this.lastError,
  });

  final String clientUuid;
  final String pointId;
  final String pointTitle;
  final OutboxDraftType draftType;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final String? lastError;

  String get summaryText {
    return switch (draftType) {
      OutboxDraftType.measurement => () {
          final ppm = payload['ppm'];
          final ph = payload['ph'];
          final parts = <String>[];
          if (ppm != null) parts.add('PPM $ppm');
          if (ph != null) parts.add('pH $ph');
          return parts.isEmpty ? 'Замер воды' : parts.join(' • ');
        }(),
      OutboxDraftType.teaReview =>
        (payload['tea_name'] as String?)?.trim().isNotEmpty == true
            ? (payload['tea_name'] as String).trim()
            : (payload['tea_category'] as String? ?? 'Отзыв о чае'),
      OutboxDraftType.checkin =>
        (payload['tea_name'] as String?)?.trim().isNotEmpty == true
            ? 'Чаепитие: ${(payload['tea_name'] as String).trim()}'
            : 'Отметка чаепития',
      OutboxDraftType.comment =>
        (payload['body'] as String?)?.trim() ?? 'Комментарий',
      OutboxDraftType.cacheFind =>
        (payload['action_label'] as String?) ?? 'Отметка у тайника',
    };
  }
}
