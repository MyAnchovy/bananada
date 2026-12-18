import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';

/// Primary category of a point on the map (`public.point_type`).
enum PointCategory {
  spot('spot', 'Место для чая'),
  spring('spring', 'Родник'),
  cache('cache', 'Чайный тайник'),
  teahouse('teahouse', 'Чайная');

  const PointCategory(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static PointCategory fromApi(String? value) {
    return switch (value) {
      'spot' => PointCategory.spot,
      'spring' => PointCategory.spring,
      'cache' => PointCategory.cache,
      'teahouse' => PointCategory.teahouse,
      _ => PointCategory.spot,
    };
  }
}

/// Editorial verification badge (`public.editorial_status`).
enum EditorialStatus {
  none('none'),
  verifiedBy8Cha('verified_by_8cha');

  const EditorialStatus(this.apiValue);

  final String apiValue;

  bool get isVerifiedBy8Cha => this == EditorialStatus.verifiedBy8Cha;

  static EditorialStatus fromApi(String? value) {
    return switch (value) {
      'verified_by_8cha' => EditorialStatus.verifiedBy8Cha,
      _ => EditorialStatus.none,
    };
  }
}

/// Descriptive brewing heat compatibility (`public.heat_level`).
enum HeatLevel {
  thermosOnly('thermos_only', 'Только термос', false),
  burnerFriendly(
    'burner_friendly',
    'Удобно для горелки (проверьте местные правила)',
    true,
  ),
  stoveFriendly(
    'stove_friendly',
    'Удобно для угольной печки (проверьте местные правила)',
    true,
  );

  const HeatLevel(this.apiValue, this.label, this.requiresFireReminder);

  final String apiValue;
  final String label;
  final bool requiresFireReminder;

  static HeatLevel? fromApi(String? value) {
    return switch (value) {
      'thermos_only' => HeatLevel.thermosOnly,
      'burner_friendly' => HeatLevel.burnerFriendly,
      'stove_friendly' => HeatLevel.stoveFriendly,
      _ => null,
    };
  }
}

/// Ambient silence level for tea spots (`public.silence_level`).
enum SilenceLevel {
  secluded('secluded', 'Уединённое'),
  calm('calm', 'Спокойное'),
  busy('busy', 'Оживлённое');

  const SilenceLevel(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static SilenceLevel? fromApi(String? value) {
    return switch (value) {
      'secluded' => SilenceLevel.secluded,
      'calm' => SilenceLevel.calm,
      'busy' => SilenceLevel.busy,
      _ => null,
    };
  }
}

/// Lifecycle mode for a tea cache (`public.cache_mode`).
enum CacheMode {
  oneTimeGift('one_time_gift', 'Разовый подарок'),
  exchange('exchange', 'Обменный сундучок');

  const CacheMode(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static CacheMode? fromApi(String? value) {
    return switch (value) {
      'one_time_gift' => CacheMode.oneTimeGift,
      'exchange' => CacheMode.exchange,
      _ => null,
    };
  }
}

/// Offline-safe search format for a tea cache (`public.cache_format`).
enum CacheFormat {
  exactPoint('exact_point', 'Точная точка и ориентир'),
  radiusPhoto('radius_photo', 'Зона поиска и фото-ориентир'),
  radiusRiddle('radius_riddle', 'Зона поиска и загадка'),
  teaShelf('tea_shelf', 'Чайная полка у своих');

  const CacheFormat(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static CacheFormat? fromApi(String? value) {
    return switch (value) {
      'exact_point' => CacheFormat.exactPoint,
      'radius_photo' => CacheFormat.radiusPhoto,
      'radius_riddle' => CacheFormat.radiusRiddle,
      'tea_shelf' => CacheFormat.teaShelf,
      _ => null,
    };
  }
}

/// Moderation and lifecycle status of a tea cache (`public.cache_status`).
enum CacheStatus {
  pendingModeration('pending_moderation', 'На модерации'),
  active('active', 'Активен'),
  stale('stale', 'Давно не проверяли'),
  needsCheck('needs_check', 'Требует проверки'),
  emergencyHidden('emergency_hidden', 'Скрыт по тревоге'),
  archived('archived', 'Архив'),
  rejected('rejected', 'Отклонён');

  const CacheStatus(this.apiValue, this.label);

  final String apiValue;
  final String label;

  bool get needsAttention =>
      this == CacheStatus.stale || this == CacheStatus.needsCheck;

  static CacheStatus? fromApi(String? value) {
    return switch (value) {
      'pending_moderation' => CacheStatus.pendingModeration,
      'active' => CacheStatus.active,
      'stale' => CacheStatus.stale,
      'needs_check' => CacheStatus.needsCheck,
      'emergency_hidden' => CacheStatus.emergencyHidden,
      'archived' => CacheStatus.archived,
      'rejected' => CacheStatus.rejected,
      _ => null,
    };
  }
}

/// Immutable domain model representing a map point returned by `get_map_points`
/// RPC or local preview seed data.
@immutable
final class MapPoint {
  const MapPoint({
    required this.id,
    required this.category,
    required this.title,
    required this.lat,
    required this.lng,
    required this.updatedAt,
    this.editorialStatus = EditorialStatus.none,
    this.visibility = 'public',
    this.isPartner = false,
    this.partnerTier = 'none',
    this.isOsmRaw = false,
    this.hasAlert = false,
    this.latestPpm,
    this.latestPh,
    this.coverThumbPath,
    this.heatLevel,
    this.silenceLevel,
    this.cacheStatus,
    this.cacheMode,
    this.cacheFormat,
    this.cacheRadiusMeters,
    this.subtitle,
    this.description,
    this.waterTasteNotes,
    this.teaHint,
    this.cacheContentsSummary,
    this.cacheHint,
    this.isDemo = false,
  });

  final String id;
  final PointCategory category;
  final String title;
  final double lat;
  final double lng;
  final DateTime updatedAt;
  final EditorialStatus editorialStatus;
  final String visibility;
  final bool isPartner;
  final String partnerTier;
  final bool isOsmRaw;
  final bool hasAlert;
  final int? latestPpm;
  final double? latestPh;
  final String? coverThumbPath;
  final HeatLevel? heatLevel;
  final SilenceLevel? silenceLevel;
  final CacheStatus? cacheStatus;
  final CacheMode? cacheMode;
  final CacheFormat? cacheFormat;
  final int? cacheRadiusMeters;
  final String? subtitle;
  final String? description;
  final String? waterTasteNotes;
  final String? teaHint;
  final String? cacheContentsSummary;
  final String? cacheHint;
  final bool isDemo;

  LatLng get coordinates => LatLng(lat, lng);

  bool get isVerifiedBy8Cha => editorialStatus.isVerifiedBy8Cha;

  bool get isPrivate => visibility == 'private';

  /// Parses a single JSON row returned by `public.get_map_points(...)`.
  factory MapPoint.fromRpcJson(Map<String, dynamic> json) {
    final rawLat = _parseDouble(json['lat']);
    final rawLng = _parseDouble(json['lng']);
    if (rawLat == null || rawLng == null) {
      throw const FormatException('MapPoint JSON missing valid lat/lng');
    }

    final rawCover = json['cover_thumb_path'] as String?;
    return MapPoint(
      id: (json['id'] ?? '').toString(),
      category: PointCategory.fromApi(json['point_type'] as String?),
      title: (json['title'] as String?)?.trim().isNotEmpty == true
          ? (json['title'] as String).trim()
          : 'Точка на карте',
      lat: rawLat,
      lng: rawLng,
      updatedAt: _parseDateTime(json['updated_at']) ?? DateTime.now().toUtc(),
      editorialStatus: EditorialStatus.fromApi(
        json['editorial_status'] as String?,
      ),
      visibility: (json['visibility'] as String?) ?? 'public',
      isPartner: json['is_partner'] == true,
      partnerTier: (json['partner_tier'] as String?) ?? 'none',
      isOsmRaw: json['is_osm_raw'] == true,
      hasAlert: json['has_alert'] == true,
      latestPpm: _parseInt(json['latest_ppm']),
      latestPh: _parseDouble(json['latest_ph']),
      coverThumbPath:
          rawCover != null && rawCover.trim().isNotEmpty ? rawCover.trim() : null,
      heatLevel: HeatLevel.fromApi(json['heat_level'] as String?),
      silenceLevel: SilenceLevel.fromApi(json['silence_level'] as String?),
      cacheStatus: CacheStatus.fromApi(json['cache_status'] as String?),
      cacheMode: CacheMode.fromApi(json['cache_mode'] as String?),
      cacheFormat: CacheFormat.fromApi(json['cache_format'] as String?),
      cacheRadiusMeters: _parseInt(json['cache_radius_meters']),
      subtitle: json['subtitle'] as String?,
      description: json['description'] as String?,
      waterTasteNotes: json['water_taste_notes'] as String?,
      teaHint: json['tea_hint'] as String?,
      cacheContentsSummary: json['cache_contents_summary'] as String?,
      cacheHint: json['cache_hint'] as String?,
      isDemo: json['is_demo'] == true,
    );
  }

  /// Serializes this point into a lossless JSON map compatible with [fromRpcJson]
  /// for SQLite offline storage and viewport caching.
  Map<String, dynamic> toCacheJson() {
    return <String, dynamic>{
      'id': id,
      'point_type': category.apiValue,
      'title': title,
      'lat': lat,
      'lng': lng,
      'updated_at': updatedAt.toUtc().toIso8601String(),
      'editorial_status': editorialStatus.apiValue,
      'visibility': visibility,
      'is_partner': isPartner,
      'partner_tier': partnerTier,
      'is_osm_raw': isOsmRaw,
      'has_alert': hasAlert,
      'latest_ppm': latestPpm,
      'latest_ph': latestPh,
      'cover_thumb_path': coverThumbPath,
      'heat_level': heatLevel?.apiValue,
      'silence_level': silenceLevel?.apiValue,
      'cache_status': cacheStatus?.apiValue,
      'cache_mode': cacheMode?.apiValue,
      'cache_format': cacheFormat?.apiValue,
      'cache_radius_meters': cacheRadiusMeters,
      'subtitle': subtitle,
      'description': description,
      'water_taste_notes': waterTasteNotes,
      'tea_hint': teaHint,
      'cache_contents_summary': cacheContentsSummary,
      'cache_hint': cacheHint,
      'is_demo': isDemo,
    };
  }

  static double? _parseDouble(Object? value) {
    if (value is num) {
      return value.toDouble();
    }
    if (value is String) {
      return double.tryParse(value);
    }
    return null;
  }

  static int? _parseInt(Object? value) {
    if (value is int) {
      return value;
    }
    if (value is num) {
      return value.round();
    }
    if (value is String) {
      return int.tryParse(value);
    }
    return null;
  }

  static DateTime? _parseDateTime(Object? value) {
    if (value is String && value.isNotEmpty) {
      return DateTime.tryParse(value);
    }
    return null;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is MapPoint &&
        other.id == id &&
        other.category == category &&
        other.title == title &&
        other.lat == lat &&
        other.lng == lng &&
        other.editorialStatus == editorialStatus &&
        other.visibility == visibility &&
        other.isOsmRaw == isOsmRaw &&
        other.hasAlert == hasAlert &&
        other.latestPpm == latestPpm &&
        other.latestPh == latestPh &&
        other.coverThumbPath == coverThumbPath &&
        other.cacheRadiusMeters == cacheRadiusMeters &&
        other.isDemo == isDemo;
  }

  @override
  int get hashCode => Object.hash(
        id,
        category,
        title,
        lat,
        lng,
        editorialStatus,
        visibility,
        isOsmRaw,
        hasAlert,
        latestPpm,
        latestPh,
        coverThumbPath,
        cacheRadiusMeters,
        isDemo,
      );
}
