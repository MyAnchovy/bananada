import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:flutter/foundation.dart';

/// Public photo preview nested inside a moderation queue cache item.
@immutable
final class ModerationPhotoRef {
  const ModerationPhotoRef({
    required this.id,
    required this.thumbPath,
    required this.fullPath,
  });

  final String id;
  final String thumbPath;
  final String fullPath;

  factory ModerationPhotoRef.fromJson(Map<String, dynamic> json) {
    return ModerationPhotoRef(
      id: (json['id'] ?? '').toString(),
      thumbPath: (json['thumb_path'] ?? '').toString(),
      fullPath: (json['full_path'] ?? '').toString(),
    );
  }
}

/// Tea cache awaiting moderation or hidden by an emergency safety signal.
@immutable
final class PendingCacheItem {
  const PendingCacheItem({
    required this.pointId,
    required this.title,
    required this.visibility,
    required this.cacheMode,
    required this.cacheFormat,
    required this.cacheStatus,
    required this.radiusMeters,
    required this.isSurprise,
    required this.createdAt,
    this.description,
    this.publicContentDesc,
    this.hintText,
    this.shelfVenueName,
    this.shelfVenueAddress,
    this.shelfHours,
    this.displayLat,
    this.displayLng,
    this.exactLat,
    this.exactLng,
    this.moderatorContentPhotoPath,
    this.authorId,
    this.authorName,
    this.authorTrust = TrustLevel.trusted,
    this.photos = const <ModerationPhotoRef>[],
  });

  final String pointId;
  final String title;
  final String visibility;
  final CacheMode cacheMode;
  final CacheFormat cacheFormat;
  final CacheStatus cacheStatus;
  final int radiusMeters;
  final bool isSurprise;
  final DateTime createdAt;
  final String? description;
  final String? publicContentDesc;
  final String? hintText;
  final String? shelfVenueName;
  final String? shelfVenueAddress;
  final String? shelfHours;
  final double? displayLat;
  final double? displayLng;
  final double? exactLat;
  final double? exactLng;
  final String? moderatorContentPhotoPath;
  final String? authorId;
  final String? authorName;
  final TrustLevel authorTrust;
  final List<ModerationPhotoRef> photos;

  bool get isEmergencyHidden => cacheStatus == CacheStatus.emergencyHidden;
  bool get hasSecretPhoto =>
      moderatorContentPhotoPath != null &&
      moderatorContentPhotoPath!.trim().isNotEmpty;

  double? get reviewLat => exactLat ?? displayLat;
  double? get reviewLng => exactLng ?? displayLng;

  factory PendingCacheItem.fromJson(Map<String, dynamic> json) {
    final rawPhotos = json['photos'];
    final photos = rawPhotos is List<dynamic>
        ? rawPhotos
            .whereType<Map<String, dynamic>>()
            .map(ModerationPhotoRef.fromJson)
            .toList(growable: false)
        : const <ModerationPhotoRef>[];

    return PendingCacheItem(
      pointId: (json['point_id'] ?? '').toString(),
      title: (json['title'] as String?)?.trim() ?? 'Чайный тайник',
      description: json['description'] as String?,
      visibility: (json['visibility'] as String?) ?? 'public',
      cacheMode: CacheMode.fromApi(json['cache_mode'] as String?) ??
          CacheMode.exchange,
      cacheFormat: CacheFormat.fromApi(json['cache_format'] as String?) ??
          CacheFormat.exactPoint,
      cacheStatus: CacheStatus.fromApi(json['cache_status'] as String?) ??
          CacheStatus.pendingModeration,
      radiusMeters: (json['radius_meters'] as num?)?.round() ?? 0,
      isSurprise: json['is_surprise'] == true,
      publicContentDesc: json['public_content_desc'] as String?,
      hintText: json['hint_text'] as String?,
      shelfVenueName: json['shelf_venue_name'] as String?,
      shelfVenueAddress: json['shelf_venue_address'] as String?,
      shelfHours: json['shelf_hours'] as String?,
      displayLat: (json['display_lat'] as num?)?.toDouble(),
      displayLng: (json['display_lng'] as num?)?.toDouble(),
      exactLat: (json['exact_lat'] as num?)?.toDouble(),
      exactLng: (json['exact_lng'] as num?)?.toDouble(),
      moderatorContentPhotoPath:
          json['moderator_content_photo_path'] as String?,
      authorId: json['author_id'] as String?,
      authorName: json['author_name'] as String?,
      authorTrust: TrustLevel.fromApi(json['author_trust'] as String?),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
      photos: photos,
    );
  }
}

/// Open community or emergency safety report awaiting moderator review.
@immutable
final class OpenReportItem {
  const OpenReportItem({
    required this.id,
    required this.targetType,
    required this.targetId,
    required this.reason,
    required this.isEmergencySuspicious,
    required this.weight,
    required this.reporterName,
    required this.createdAt,
    this.details,
    this.pointId,
    this.pointTitle,
    this.pointType,
    this.targetAuthorId,
  });

  final String id;
  final String targetType;
  final String targetId;
  final String reason;
  final String? details;
  final bool isEmergencySuspicious;
  final double weight;
  final String reporterName;
  final DateTime createdAt;
  final String? pointId;
  final String? pointTitle;
  final String? pointType;
  final String? targetAuthorId;

  String get reasonLabel => switch (reason) {
        'emergency_suspicious_cache' => 'Подозрительный предмет / Опасно',
        'spam' => 'Спам или реклама',
        'inaccurate' => 'Неверные данные',
        _ => reason,
      };

  factory OpenReportItem.fromJson(Map<String, dynamic> json) {
    return OpenReportItem(
      id: (json['id'] ?? '').toString(),
      targetType: (json['target_type'] ?? '').toString(),
      targetId: (json['target_id'] ?? '').toString(),
      reason: (json['reason'] ?? '').toString(),
      details: json['details'] as String?,
      isEmergencySuspicious: json['is_emergency_suspicious'] == true,
      weight: (json['weight'] as num?)?.toDouble() ?? 0.0,
      reporterName: (json['reporter_name'] as String?) ?? 'Гость',
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()) ??
          DateTime.now().toUtc(),
      pointId: json['point_id'] as String?,
      pointTitle: json['point_title'] as String?,
      pointType: json['point_type'] as String?,
      targetAuthorId: json['target_author_id'] as String?,
    );
  }
}

/// Complete moderator queue payload from `public.get_moderation_queue()`.
@immutable
final class ModerationQueue {
  const ModerationQueue({
    this.pendingCaches = const <PendingCacheItem>[],
    this.openReports = const <OpenReportItem>[],
  });

  final List<PendingCacheItem> pendingCaches;
  final List<OpenReportItem> openReports;

  int get totalCount => pendingCaches.length + openReports.length;

  factory ModerationQueue.fromRpcJson(Map<String, dynamic> json) {
    final rawCaches = json['pending_caches'];
    final rawReports = json['open_reports'];

    return ModerationQueue(
      pendingCaches: rawCaches is List<dynamic>
          ? rawCaches
              .whereType<Map<String, dynamic>>()
              .map(PendingCacheItem.fromJson)
              .toList(growable: false)
          : const <PendingCacheItem>[],
      openReports: rawReports is List<dynamic>
          ? rawReports
              .whereType<Map<String, dynamic>>()
              .map(OpenReportItem.fromJson)
              .toList(growable: false)
          : const <OpenReportItem>[],
    );
  }
}

/// Owner's Telegram link status and notification preferences (`private_accounts`).
@immutable
final class TelegramLinkStatus {
  const TelegramLinkStatus({
    required this.isLinked,
    this.notifyNewCache = true,
    this.notifyCacheFound = true,
    this.notifySpringUpdate = true,
    this.notifyReplies = true,
  });

  final bool isLinked;
  final bool notifyNewCache;
  final bool notifyCacheFound;
  final bool notifySpringUpdate;
  final bool notifyReplies;

  TelegramLinkStatus copyWith({
    bool? isLinked,
    bool? notifyNewCache,
    bool? notifyCacheFound,
    bool? notifySpringUpdate,
    bool? notifyReplies,
  }) {
    return TelegramLinkStatus(
      isLinked: isLinked ?? this.isLinked,
      notifyNewCache: notifyNewCache ?? this.notifyNewCache,
      notifyCacheFound: notifyCacheFound ?? this.notifyCacheFound,
      notifySpringUpdate: notifySpringUpdate ?? this.notifySpringUpdate,
      notifyReplies: notifyReplies ?? this.notifyReplies,
    );
  }

  factory TelegramLinkStatus.fromRow(Map<String, dynamic> row) {
    return TelegramLinkStatus(
      isLinked: row['telegram_user_id'] != null,
      notifyNewCache: row['notify_new_cache'] != false,
      notifyCacheFound: row['notify_cache_found'] != false,
      notifySpringUpdate: row['notify_spring_update'] != false,
      notifyReplies: row['notify_replies'] != false,
    );
  }
}

/// One-time 15-minute deep-link token generated by `create_telegram_link_token()`.
@immutable
final class TelegramLinkToken {
  const TelegramLinkToken({
    required this.code,
    required this.deepLink,
    required this.expiresAt,
  });

  final String code;
  final String deepLink;
  final DateTime expiresAt;

  factory TelegramLinkToken.fromRpcJson(Map<String, dynamic> json) {
    return TelegramLinkToken(
      code: (json['code'] ?? '').toString(),
      deepLink: (json['deep_link'] ?? '').toString(),
      expiresAt: DateTime.tryParse((json['expires_at'] ?? '').toString()) ??
          DateTime.now().toUtc().add(const Duration(minutes: 15)),
    );
  }
}
