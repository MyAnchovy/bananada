import 'package:bananada/domain/models/map_point.dart';
import 'package:flutter/foundation.dart';

/// Community trust levels (`public.trust_level`).
enum TrustLevel {
  newcomer('newcomer', 'Новичок', 'assets/icons/trust_newcomer.svg'),
  trusted('trusted', 'Проверенный', 'assets/icons/trust_verified.svg'),
  keeper('keeper', 'Хранитель', 'assets/icons/trust_keeper.svg'),
  admin('admin', 'Хранитель • Админ', 'assets/icons/trust_keeper.svg');

  const TrustLevel(this.apiValue, this.label, this.svgAssetPath);

  final String apiValue;
  final String label;
  final String svgAssetPath;

  static TrustLevel fromApi(String? value) {
    return switch (value) {
      'trusted' => TrustLevel.trusted,
      'keeper' => TrustLevel.keeper,
      'admin' => TrustLevel.admin,
      _ => TrustLevel.newcomer,
    };
  }
}

/// All 9 Chinese tea categories from `public.tea_category` plus `other`.
enum TeaCategory {
  shuPuer('shu_puer', 'Шу пуэр'),
  shengPuer('sheng_puer', 'Шэн пуэр'),
  redTea('red_tea', 'Красный'),
  lightOolong('light_oolong', 'Светлый улун'),
  wuyiOolong('wuyi_oolong', 'Уишаньский улун'),
  dancong('dancong', 'Даньцун'),
  greenTea('green_tea', 'Зелёный'),
  whiteTea('white_tea', 'Белый'),
  gabaHeicha('gaba_heicha', 'Габа и хэйча'),
  other('other', 'Другой');

  const TeaCategory(this.apiValue, this.label);

  final String apiValue;
  final String label;

  /// The 9 core Chinese tea categories shown in the water passport breakdown.
  static const List<TeaCategory> nineCoreCategories = <TeaCategory>[
    TeaCategory.shuPuer,
    TeaCategory.shengPuer,
    TeaCategory.redTea,
    TeaCategory.lightOolong,
    TeaCategory.wuyiOolong,
    TeaCategory.dancong,
    TeaCategory.greenTea,
    TeaCategory.whiteTea,
    TeaCategory.gabaHeicha,
  ];

  static TeaCategory fromApi(String? value) {
    for (final item in values) {
      if (item.apiValue == value) {
        return item;
      }
    }
    return TeaCategory.other;
  }
}

/// Community brewing rating for tea on a spring's water (`public.tea_rating`).
enum TeaRating {
  excellent('excellent', 'Отлично раскрылся'),
  good('good', 'Нормально'),
  poor('poor', 'Не подошла');

  const TeaRating(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static TeaRating fromApi(String? value) {
    return switch (value) {
      'excellent' => TeaRating.excellent,
      'poor' => TeaRating.poor,
      _ => TeaRating.good,
    };
  }
}

/// Spot landscape kind (`public.spot_location_kind`).
enum SpotLocationKind {
  forest('forest', 'Лес'),
  shore('shore', 'Берег'),
  viewpoint('viewpoint', 'Видовая'),
  park('park', 'Парк'),
  quietCorner('quiet_corner', 'Тихий уголок'),
  other('other', 'Другое');

  const SpotLocationKind(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static SpotLocationKind fromApi(String? value) {
    for (final item in values) {
      if (item.apiValue == value) {
        return item;
      }
    }
    return SpotLocationKind.other;
  }
}

/// Spot accessibility seasonality (`public.seasonality_kind`).
enum SeasonalityKind {
  allYear('all_year', 'Круглый год'),
  warmSeason('warm_season', 'Тёплый сезон'),
  dryWeather('dry_weather', 'Сухая погода'),
  winterOnly('winter_only', 'Зимой');

  const SeasonalityKind(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static SeasonalityKind fromApi(String? value) {
    for (final item in values) {
      if (item.apiValue == value) {
        return item;
      }
    }
    return SeasonalityKind.allYear;
  }
}

/// Sanitary inspection status of a spring (`public.ses_status`).
enum SesStatus {
  unknown('unknown', 'Нет официальных данных СЭС'),
  officialPotable('official_potable', 'Есть отметка о проверке СЭС'),
  prohibitedSign('prohibited_sign', 'Установлен знак запрета');

  const SesStatus(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static SesStatus fromApi(String? value) {
    return switch (value) {
      'official_potable' => SesStatus.officialPotable,
      'prohibited_sign' => SesStatus.prohibitedSign,
      _ => SesStatus.unknown,
    };
  }
}

/// Public profile of the authenticated user (`public.public_profiles`).
@immutable
final class UserProfile {
  const UserProfile({
    required this.id,
    required this.displayName,
    required this.trustLevel,
    this.email,
    this.city,
    this.verifiedContributions = 0,
  });

  final String id;
  final String displayName;
  final TrustLevel trustLevel;
  final String? email;
  final String? city;
  final int verifiedContributions;

  factory UserProfile.fromJson(
    Map<String, dynamic> json, {
    String? email,
  }) {
    final rawName = (json['display_name'] as String?)?.trim();
    return UserProfile(
      id: (json['id'] ?? '').toString(),
      displayName: rawName != null && rawName.isNotEmpty
          ? rawName
          : 'Чайный путник',
      trustLevel: TrustLevel.fromApi(json['trust_level'] as String?),
      email: email,
      city: json['city'] as String?,
      verifiedContributions: _parseInt(json['verified_contributions']) ?? 0,
    );
  }
}

/// Photo uploaded via the `upload-photo` Edge Function and ready to attach to
/// a point or spot check-in.
@immutable
final class UploadedPhoto {
  const UploadedPhoto({
    required this.bucket,
    required this.fullPath,
    required this.thumbPath,
    this.publicFullUrl,
    this.publicThumbUrl,
    this.localPreviewBytes,
  });

  final String bucket;
  final String fullPath;
  final String thumbPath;
  final String? publicFullUrl;
  final String? publicThumbUrl;
  final Uint8List? localPreviewBytes;

  Map<String, String> toRpcMap() => <String, String>{
        'full_path': fullPath,
        'thumb_path': thumbPath,
      };
}

/// Approved or own photo attached to a point (`public.point_photos`).
@immutable
final class PointPhoto {
  const PointPhoto({
    required this.id,
    required this.pointId,
    required this.thumbPath,
    required this.fullPath,
    required this.createdAt,
    this.authorId,
    this.authorName,
    this.authorTrust = TrustLevel.newcomer,
    this.isMine = false,
    this.sortOrder = 0,
    this.isApproved = true,
  });

  final String id;
  final String pointId;
  final String thumbPath;
  final String fullPath;
  final DateTime createdAt;
  final String? authorId;
  final String? authorName;
  final TrustLevel authorTrust;
  final bool isMine;
  final int sortOrder;
  final bool isApproved;

  factory PointPhoto.fromJson(Map<String, dynamic> json) {
    return PointPhoto(
      id: (json['id'] ?? '').toString(),
      pointId: (json['point_id'] ?? '').toString(),
      thumbPath: (json['thumb_path'] as String?) ?? '',
      fullPath: (json['full_path'] as String?) ?? '',
      createdAt: _parseDateTime(json['created_at']) ?? DateTime.now().toUtc(),
      authorId: json['author_id'] as String?,
      authorName: json['author_name'] as String?,
      authorTrust: TrustLevel.fromApi(json['author_trust'] as String?),
      isMine: json['is_mine'] == true,
      sortOrder: _parseInt(json['sort_order']) ?? 0,
      isApproved: json['is_approved'] != false,
    );
  }
}

/// Detailed attributes for a tea spot (`public.spot_details`).
@immutable
final class SpotDetails {
  const SpotDetails({
    required this.pointId,
    this.locationKind = SpotLocationKind.other,
    this.heatLevel = HeatLevel.thermosOnly,
    this.silenceLevel = SilenceLevel.calm,
    this.hasTable = false,
    this.hasBench = false,
    this.hasShelter = false,
    this.hasWindProtection = false,
    this.hasWaterNearby = false,
    this.nearestSpringId,
    this.hasShopNearby = false,
    this.seasonality = SeasonalityKind.allYear,
  });

  final String pointId;
  final SpotLocationKind locationKind;
  final HeatLevel heatLevel;
  final SilenceLevel silenceLevel;
  final bool hasTable;
  final bool hasBench;
  final bool hasShelter;
  final bool hasWindProtection;
  final bool hasWaterNearby;
  final String? nearestSpringId;
  final bool hasShopNearby;
  final SeasonalityKind seasonality;

  List<String> get amenityLabels => <String>[
        if (hasTable) 'Стол',
        if (hasBench) 'Лавочки',
        if (hasShelter) 'Навес',
        if (hasWindProtection) 'Защита от ветра',
        if (hasWaterNearby) 'Родник рядом',
        if (hasShopNearby) 'Магазин рядом',
      ];

  factory SpotDetails.fromJson(Map<String, dynamic> json) {
    return SpotDetails(
      pointId: (json['point_id'] ?? '').toString(),
      locationKind: SpotLocationKind.fromApi(json['location_kind'] as String?),
      heatLevel:
          HeatLevel.fromApi(json['heat_level'] as String?) ??
          HeatLevel.thermosOnly,
      silenceLevel:
          SilenceLevel.fromApi(json['silence_level'] as String?) ??
          SilenceLevel.calm,
      hasTable: json['has_table'] == true,
      hasBench: json['has_bench'] == true,
      hasShelter: json['has_shelter'] == true,
      hasWindProtection: json['has_wind_protection'] == true,
      hasWaterNearby: json['has_water_nearby'] == true,
      nearestSpringId: json['nearest_spring_id'] as String?,
      hasShopNearby: json['has_shop_nearby'] == true,
      seasonality: SeasonalityKind.fromApi(json['seasonality'] as String?),
    );
  }
}

/// Detailed attributes for a spring (`public.spring_details`).
@immutable
final class SpringDetails {
  const SpringDetails({
    required this.pointId,
    this.sesStatus = SesStatus.unknown,
    this.hasContaminationAlert = false,
    this.alertNote,
    this.latestPpm,
    this.latestPh,
    this.latestMeasuredAt,
  });

  final String pointId;
  final SesStatus sesStatus;
  final bool hasContaminationAlert;
  final String? alertNote;
  final int? latestPpm;
  final double? latestPh;
  final DateTime? latestMeasuredAt;

  factory SpringDetails.fromJson(Map<String, dynamic> json) {
    return SpringDetails(
      pointId: (json['point_id'] ?? '').toString(),
      sesStatus: SesStatus.fromApi(json['ses_status'] as String?),
      hasContaminationAlert: json['has_contamination_alert'] == true,
      alertNote: json['alert_note'] as String?,
      latestPpm: _parseInt(json['latest_ppm']),
      latestPh: _parseDouble(json['latest_ph']),
      latestMeasuredAt: _parseDateTime(json['latest_measured_at']),
    );
  }
}

/// Outcome logged when searching for a tea cache (`public.cache_find_action`).
enum CacheFindAction {
  foundAndReplenished('found_and_replenished', 'Нашёл и пополнил'),
  foundAndKept('found_and_kept', 'Нашёл и забрал подарок'),
  foundEmpty('found_empty', 'Нашёл пустым'),
  notFound('not_found', 'Не удалось найти');

  const CacheFindAction(this.apiValue, this.label);

  final String apiValue;
  final String label;

  static CacheFindAction fromApi(String? value) {
    return switch (value) {
      'found_and_replenished' => CacheFindAction.foundAndReplenished,
      'found_and_kept' => CacheFindAction.foundAndKept,
      'found_empty' => CacheFindAction.foundEmpty,
      _ => CacheFindAction.notFound,
    };
  }
}

/// Safe public tea cache metadata (`public.tea_caches`).
@immutable
final class TeaCacheDetails {
  const TeaCacheDetails({
    required this.pointId,
    this.radiusMeters = 0,
    this.cacheMode,
    this.cacheFormat,
    this.cacheStatus,
    this.isSurprise = false,
    this.publicContentDesc,
    this.hintText,
    this.shelfVenueName,
    this.shelfVenueAddress,
    this.shelfHours,
    this.approvedByModerator = false,
    this.notFoundCount = 0,
    this.lastVerifiedAt,
  });

  final String pointId;
  final int radiusMeters;
  final CacheMode? cacheMode;
  final CacheFormat? cacheFormat;
  final CacheStatus? cacheStatus;
  final bool isSurprise;
  final String? publicContentDesc;
  final String? hintText;
  final String? shelfVenueName;
  final String? shelfVenueAddress;
  final String? shelfHours;
  final bool approvedByModerator;
  final int notFoundCount;
  final DateTime? lastVerifiedAt;

  bool get isFindable =>
      approvedByModerator &&
      (cacheStatus == CacheStatus.active ||
          cacheStatus == CacheStatus.stale ||
          cacheStatus == CacheStatus.needsCheck);

  factory TeaCacheDetails.fromJson(Map<String, dynamic> json) {
    return TeaCacheDetails(
      pointId: (json['point_id'] ?? '').toString(),
      radiusMeters: _parseInt(json['radius_meters']) ?? 0,
      cacheMode: CacheMode.fromApi(json['cache_mode'] as String?),
      cacheFormat: CacheFormat.fromApi(json['cache_format'] as String?),
      cacheStatus: CacheStatus.fromApi(json['cache_status'] as String?),
      isSurprise: json['is_surprise'] == true,
      publicContentDesc: json['public_content_desc'] as String?,
      hintText: json['hint_text'] as String?,
      shelfVenueName: json['shelf_venue_name'] as String?,
      shelfVenueAddress: json['shelf_venue_address'] as String?,
      shelfHours: json['shelf_hours'] as String?,
      approvedByModerator: json['approved_by_moderator'] == true,
      notFoundCount: _parseInt(json['not_found_count']) ?? 0,
      lastVerifiedAt: _parseDateTime(json['last_verified_at']),
    );
  }
}

/// Community find / replenishment log entry on a tea cache (`public.cache_finds`).
@immutable
final class CacheFind {
  const CacheFind({
    required this.id,
    required this.cacheId,
    required this.actionType,
    required this.createdAt,
    this.finderId,
    this.finderName,
    this.finderTrust = TrustLevel.newcomer,
    this.isMine = false,
    this.note,
    this.photoThumbPath,
    this.photoFullPath,
  });

  final String id;
  final String cacheId;
  final CacheFindAction actionType;
  final DateTime createdAt;
  final String? finderId;
  final String? finderName;
  final TrustLevel finderTrust;
  final bool isMine;
  final String? note;
  final String? photoThumbPath;
  final String? photoFullPath;

  factory CacheFind.fromJson(Map<String, dynamic> json) {
    return CacheFind(
      id: (json['id'] ?? '').toString(),
      cacheId: (json['cache_id'] ?? '').toString(),
      actionType: CacheFindAction.fromApi(json['action_type'] as String?),
      createdAt: _parseDateTime(json['created_at']) ?? DateTime.now().toUtc(),
      finderId: json['finder_id'] as String?,
      finderName: json['finder_name'] as String?,
      finderTrust: TrustLevel.fromApi(json['finder_trust'] as String?),
      isMine: json['is_mine'] == true,
      note: json['note'] as String?,
      photoThumbPath: json['photo_thumb_path'] as String?,
      photoFullPath: json['photo_full_path'] as String?,
    );
  }
}

/// Water reading entry on a spring (`public.spring_measurements`).
@immutable
final class SpringMeasurement {
  const SpringMeasurement({
    required this.id,
    required this.pointId,
    required this.createdAt,
    this.authorId,
    this.authorName,
    this.authorTrust = TrustLevel.newcomer,
    this.isMine = false,
    this.ppm,
    this.ph,
    this.tasteTags = const <String>[],
    this.notes,
    this.isOutlier = false,
  });

  final String id;
  final String pointId;
  final DateTime createdAt;
  final String? authorId;
  final String? authorName;
  final TrustLevel authorTrust;
  final bool isMine;
  final int? ppm;
  final double? ph;
  final List<String> tasteTags;
  final String? notes;
  final bool isOutlier;

  factory SpringMeasurement.fromJson(Map<String, dynamic> json) {
    final rawTags = json['taste_tags'];
    final tags = rawTags is List<dynamic>
        ? rawTags
            .map((item) => item.toString().trim())
            .where((item) => item.isNotEmpty)
            .toList(growable: false)
        : const <String>[];

    return SpringMeasurement(
      id: (json['id'] ?? '').toString(),
      pointId: (json['point_id'] ?? '').toString(),
      createdAt: _parseDateTime(json['created_at']) ?? DateTime.now().toUtc(),
      authorId: json['author_id'] as String?,
      authorName: json['author_name'] as String?,
      authorTrust: TrustLevel.fromApi(json['author_trust'] as String?),
      isMine: json['is_mine'] == true,
      ppm: _parseInt(json['ppm']),
      ph: _parseDouble(json['ph']),
      tasteTags: tags,
      notes: json['notes'] as String?,
      isOutlier: json['is_outlier'] == true,
    );
  }
}

/// Tea brewing review on a spring (`public.spring_tea_reviews`).
@immutable
final class SpringTeaReview {
  const SpringTeaReview({
    required this.id,
    required this.pointId,
    required this.teaCategory,
    required this.rating,
    required this.createdAt,
    this.authorId,
    this.authorName,
    this.authorTrust = TrustLevel.newcomer,
    this.isMine = false,
    this.teaName,
    this.notes,
  });

  final String id;
  final String pointId;
  final TeaCategory teaCategory;
  final TeaRating rating;
  final DateTime createdAt;
  final String? authorId;
  final String? authorName;
  final TrustLevel authorTrust;
  final bool isMine;
  final String? teaName;
  final String? notes;

  factory SpringTeaReview.fromJson(Map<String, dynamic> json) {
    return SpringTeaReview(
      id: (json['id'] ?? '').toString(),
      pointId: (json['point_id'] ?? '').toString(),
      teaCategory: TeaCategory.fromApi(json['tea_category'] as String?),
      rating: TeaRating.fromApi(json['rating'] as String?),
      createdAt: _parseDateTime(json['created_at']) ?? DateTime.now().toUtc(),
      authorId: json['author_id'] as String?,
      authorName: json['author_name'] as String?,
      authorTrust: TrustLevel.fromApi(json['author_trust'] as String?),
      isMine: json['is_mine'] == true,
      teaName: json['tea_name'] as String?,
      notes: json['notes'] as String?,
    );
  }
}

/// Date-only spot check-in (`public.spot_checkins`).
///
/// PRIVACY INVARIANT: Intentionally exposes ONLY [checkedDate] (`YYYY-MM-DD`)
/// and NEVER stores or renders hours/minutes/seconds.
@immutable
final class SpotCheckin {
  const SpotCheckin({
    required this.id,
    required this.pointId,
    required this.checkedDate,
    this.authorId,
    this.authorName,
    this.authorTrust = TrustLevel.newcomer,
    this.isMine = false,
    this.teaName,
    this.notes,
    this.photoThumbPath,
    this.photoFullPath,
  });

  final String id;
  final String pointId;

  /// Calendar date string (`YYYY-MM-DD`), never containing hours or minutes.
  final String checkedDate;
  final String? authorId;
  final String? authorName;
  final TrustLevel authorTrust;
  final bool isMine;
  final String? teaName;
  final String? notes;
  final String? photoThumbPath;
  final String? photoFullPath;

  factory SpotCheckin.fromJson(Map<String, dynamic> json) {
    final rawDate = (json['checked_date'] as String?)?.trim() ?? '';
    final dateOnlyStr = rawDate.length >= 10 ? rawDate.substring(0, 10) : rawDate;
    return SpotCheckin(
      id: (json['id'] ?? '').toString(),
      pointId: (json['point_id'] ?? '').toString(),
      checkedDate: dateOnlyStr,
      authorId: json['author_id'] as String?,
      authorName: json['author_name'] as String?,
      authorTrust: TrustLevel.fromApi(json['author_trust'] as String?),
      isMine: json['is_mine'] == true,
      teaName: json['tea_name'] as String?,
      notes: json['notes'] as String?,
      photoThumbPath: json['photo_thumb_path'] as String?,
      photoFullPath: json['photo_full_path'] as String?,
    );
  }
}

/// Plain-text community comment on a point (`public.comments`).
@immutable
final class PointComment {
  const PointComment({
    required this.id,
    required this.pointId,
    required this.body,
    required this.createdAt,
    this.authorId,
    this.authorName,
    this.authorTrust = TrustLevel.newcomer,
    this.isMine = false,
    this.isQuarantined = false,
  });

  final String id;
  final String pointId;
  final String body;
  final DateTime createdAt;
  final String? authorId;
  final String? authorName;
  final TrustLevel authorTrust;
  final bool isMine;
  final bool isQuarantined;

  factory PointComment.fromJson(Map<String, dynamic> json) {
    return PointComment(
      id: (json['id'] ?? '').toString(),
      pointId: (json['point_id'] ?? '').toString(),
      body: (json['body'] as String?) ?? '',
      createdAt: _parseDateTime(json['created_at']) ?? DateTime.now().toUtc(),
      authorId: json['author_id'] as String?,
      authorName: json['author_name'] as String?,
      authorTrust: TrustLevel.fromApi(json['author_trust'] as String?),
      isMine: json['is_mine'] == true,
      isQuarantined: json['is_quarantined'] == true,
    );
  }
}

/// Potential duplicate returned within 25 m by `public.check_nearby_duplicate`.
@immutable
final class NearbyDuplicate {
  const NearbyDuplicate({
    required this.id,
    required this.title,
    required this.category,
    required this.distanceMeters,
    this.editorialStatus = EditorialStatus.none,
  });

  final String id;
  final String title;
  final PointCategory category;
  final double distanceMeters;
  final EditorialStatus editorialStatus;

  factory NearbyDuplicate.fromJson(Map<String, dynamic> json) {
    return NearbyDuplicate(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] as String?)?.trim() ?? 'Точка рядом',
      category: PointCategory.fromApi(json['point_type'] as String?),
      distanceMeters: _parseDouble(json['distance_meters']) ?? 0,
      editorialStatus: EditorialStatus.fromApi(
        json['editorial_status'] as String?,
      ),
    );
  }
}

/// Full point aggregate returned by `public.get_point_detail(p_point_id)`.
@immutable
final class PointDetail {
  const PointDetail({
    required this.point,
    this.authorId,
    this.authorName,
    this.authorTrust = TrustLevel.newcomer,
    this.isMine = false,
    this.confirmationsCount = 0,
    this.isConfirmedByMe = false,
    this.spotDetails,
    this.springDetails,
    this.teaCache,
    this.cacheFinds = const <CacheFind>[],
    this.photos = const <PointPhoto>[],
    this.measurements = const <SpringMeasurement>[],
    this.teaReviews = const <SpringTeaReview>[],
    this.checkins = const <SpotCheckin>[],
    this.comments = const <PointComment>[],
    this.rawJson,
  });

  final MapPoint point;
  final String? authorId;
  final String? authorName;
  final TrustLevel authorTrust;
  final bool isMine;
  final int confirmationsCount;
  final bool isConfirmedByMe;
  final SpotDetails? spotDetails;
  final SpringDetails? springDetails;
  final TeaCacheDetails? teaCache;
  final List<CacheFind> cacheFinds;
  final List<PointPhoto> photos;
  final List<SpringMeasurement> measurements;
  final List<SpringTeaReview> teaReviews;
  final List<SpotCheckin> checkins;
  final List<PointComment> comments;
  final Map<String, dynamic>? rawJson;

  factory PointDetail.fromRpcJson(Map<String, dynamic> json) {
    final pointJson = json['point'];
    if (pointJson is! Map<String, dynamic>) {
      throw const FormatException('PointDetail JSON missing point object');
    }

    final spotMap = json['spot_details'] is Map<String, dynamic>
        ? json['spot_details'] as Map<String, dynamic>
        : null;
    final springMap = json['spring_details'] is Map<String, dynamic>
        ? json['spring_details'] as Map<String, dynamic>
        : null;
    final cacheMap = json['tea_cache'] is Map<String, dynamic>
        ? json['tea_cache'] as Map<String, dynamic>
        : null;

    final spotDetails = spotMap != null ? SpotDetails.fromJson(spotMap) : null;
    final springDetails =
        springMap != null ? SpringDetails.fromJson(springMap) : null;
    final teaCache = cacheMap != null ? TeaCacheDetails.fromJson(cacheMap) : null;
    final cacheFinds = _parseList(json['cache_finds'], CacheFind.fromJson);

    final photos = _parseList(json['photos'], PointPhoto.fromJson);
    final measurements = _parseList(
      json['measurements'],
      SpringMeasurement.fromJson,
    );
    final teaReviews = _parseList(
      json['tea_reviews'],
      SpringTeaReview.fromJson,
    );
    final checkins = _parseList(json['checkins'], SpotCheckin.fromJson);
    final comments = _parseList(json['comments'], PointComment.fromJson);

    final enrichedPointJson = <String, dynamic>{
      ...pointJson,
      'latest_ppm': springDetails?.latestPpm,
      'latest_ph': springDetails?.latestPh,
      'has_alert': springDetails?.hasContaminationAlert ?? false,
      'heat_level': spotDetails?.heatLevel.apiValue,
      'silence_level': spotDetails?.silenceLevel.apiValue,
      'cache_status': teaCache?.cacheStatus?.apiValue,
      'cache_mode': teaCache?.cacheMode?.apiValue,
      'cache_format': teaCache?.cacheFormat?.apiValue,
      'cache_radius_meters': teaCache?.radiusMeters,
      'cover_thumb_path': photos.isNotEmpty ? photos.first.thumbPath : null,
    };

    return PointDetail(
      point: MapPoint.fromRpcJson(enrichedPointJson),
      authorId: pointJson['author_id'] as String?,
      authorName: pointJson['author_name'] as String?,
      authorTrust: TrustLevel.fromApi(pointJson['author_trust'] as String?),
      isMine: pointJson['is_mine'] == true,
      confirmationsCount: _parseInt(pointJson['confirmations_count']) ?? 0,
      isConfirmedByMe: pointJson['is_confirmed_by_me'] == true,
      spotDetails: spotDetails,
      springDetails: springDetails,
      teaCache: teaCache,
      cacheFinds: cacheFinds,
      photos: photos,
      measurements: measurements,
      teaReviews: teaReviews,
      checkins: checkins,
      comments: comments,
      rawJson: json,
    );
  }
}

List<T> _parseList<T>(
  Object? raw,
  T Function(Map<String, dynamic> json) parser,
) {
  if (raw is! List<dynamic>) {
    return List<T>.unmodifiable(const <Never>[]);
  }
  final out = <T>[];
  for (final item in raw) {
    if (item is Map<String, dynamic>) {
      out.add(parser(item));
    }
  }
  return List<T>.unmodifiable(out);
}

double? _parseDouble(Object? value) {
  if (value is num) {
    return value.toDouble();
  }
  if (value is String) {
    return double.tryParse(value);
  }
  return null;
}

int? _parseInt(Object? value) {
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

DateTime? _parseDateTime(Object? value) {
  if (value is String && value.isNotEmpty) {
    return DateTime.tryParse(value);
  }
  return null;
}
