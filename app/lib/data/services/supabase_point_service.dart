import 'dart:async';

import 'package:bananada/core/utils/russian_date_format.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/moderation_models.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:flutter/foundation.dart';
import 'package:latlong2/latlong.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// User-facing error raised by point RPCs and PostgREST mutations.
class PointServiceException implements Exception {
  const PointServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Immutable request payload matching `public.create_spot_or_spring(...)`.
@immutable
final class CreatePointRequest {
  const CreatePointRequest({
    required this.category,
    required this.title,
    required this.lng,
    required this.lat,
    required this.clientUuid,
    this.isPrivate = false,
    this.description,
    this.locationKind = SpotLocationKind.other,
    this.heatLevel = HeatLevel.thermosOnly,
    this.silenceLevel = SilenceLevel.calm,
    this.hasTable = false,
    this.hasBench = false,
    this.hasShelter = false,
    this.hasWindProtection = false,
    this.hasWaterNearby = false,
    this.hasShopNearby = false,
    this.seasonality = SeasonalityKind.allYear,
    this.sesStatus = SesStatus.unknown,
    this.ppm,
    this.ph,
    this.tasteTags = const <String>[],
    this.measurementNotes,
    this.teaCategory,
    this.teaName,
    this.teaRating,
    this.teaReviewNotes,
    this.photos = const <UploadedPhoto>[],
  });

  final PointCategory category;
  final String title;
  final double lng;
  final double lat;
  final String clientUuid;
  final bool isPrivate;
  final String? description;
  final SpotLocationKind locationKind;
  final HeatLevel heatLevel;
  final SilenceLevel silenceLevel;
  final bool hasTable;
  final bool hasBench;
  final bool hasShelter;
  final bool hasWindProtection;
  final bool hasWaterNearby;
  final bool hasShopNearby;
  final SeasonalityKind seasonality;
  final SesStatus sesStatus;
  final int? ppm;
  final double? ph;
  final List<String> tasteTags;
  final String? measurementNotes;
  final TeaCategory? teaCategory;
  final String? teaName;
  final TeaRating? teaRating;
  final String? teaReviewNotes;
  final List<UploadedPhoto> photos;
}

/// Immutable request payload for editing an existing tea spot or spring.
@immutable
final class UpdatePointRequest {
  const UpdatePointRequest({
    required this.pointId,
    required this.category,
    required this.title,
    this.description,
    this.visibility,
    this.hasExistingCategoryDetails = true,
    this.locationKind = SpotLocationKind.other,
    this.heatLevel = HeatLevel.thermosOnly,
    this.silenceLevel = SilenceLevel.calm,
    this.hasTable = false,
    this.hasBench = false,
    this.hasShelter = false,
    this.hasWindProtection = false,
    this.hasWaterNearby = false,
    this.hasShopNearby = false,
    this.seasonality = SeasonalityKind.allYear,
    this.sesStatus = SesStatus.unknown,
  });

  final String pointId;
  final PointCategory category;
  final String title;
  final String? description;
  /// `'public'` or `'private'`; `null` leaves visibility untouched (e.g. moderator edit).
  final String? visibility;
  final bool hasExistingCategoryDetails;
  final SpotLocationKind locationKind;
  final HeatLevel heatLevel;
  final SilenceLevel silenceLevel;
  final bool hasTable;
  final bool hasBench;
  final bool hasShelter;
  final bool hasWindProtection;
  final bool hasWaterNearby;
  final bool hasShopNearby;
  final SeasonalityKind seasonality;
  final SesStatus sesStatus;
}

/// Result returned when inserting a water measurement so the UI can transparently
/// notify the user if the server outlier trigger flagged the reading.
@immutable
final class MeasurementSubmissionResult {
  const MeasurementSubmissionResult({
    required this.id,
    required this.isOutlier,
  });

  final String id;
  final bool isOutlier;
}

/// Immutable request payload matching `public.create_tea_cache(...)` plus optional
/// public landmark photos attached right after creation.
@immutable
final class CreateTeaCacheRequest {
  const CreateTeaCacheRequest({
    required this.title,
    required this.exactLng,
    required this.exactLat,
    required this.cacheMode,
    required this.cacheFormat,
    required this.clientUuid,
    this.radiusMeters = 0,
    this.description,
    this.isSurprise = false,
    this.publicContentDesc,
    this.hintText,
    this.moderatorContentPhotoPath,
    this.shelfVenueName,
    this.shelfVenueAddress,
    this.shelfHours,
    this.landmarkPhotos = const <UploadedPhoto>[],
  });

  final String title;
  final double exactLng;
  final double exactLat;
  final CacheMode cacheMode;
  final CacheFormat cacheFormat;
  final String clientUuid;
  final int radiusMeters;
  final String? description;
  final bool isSurprise;
  final String? publicContentDesc;
  final String? hintText;
  final String? moderatorContentPhotoPath;
  final String? shelfVenueName;
  final String? shelfVenueAddress;
  final String? shelfHours;
  final List<UploadedPhoto> landmarkPhotos;
}

/// Safe public response from `public.create_tea_cache(...)` (never includes exact coords).
@immutable
final class CreateTeaCacheResult {
  const CreateTeaCacheResult({
    required this.pointId,
    required this.displayLat,
    required this.displayLng,
    required this.radiusMeters,
    required this.cacheStatus,
  });

  final String pointId;
  final double displayLat;
  final double displayLng;
  final int radiusMeters;
  final CacheStatus cacheStatus;
}

/// Stateless Supabase service for Stage 4 point creation, detail reads,
/// check-ins, water measurements, tea reviews, photos, comments, and soft-delete.
class SupabasePointService {
  SupabasePointService({
    this._client,
    this.requestTimeout = const Duration(seconds: 10),
  });

  final SupabaseClient? _client;
  final Duration requestTimeout;

  bool get isAvailable => _client != null;

  /// Calls `public.get_point_detail(p_point_id)`.
  Future<PointDetail?> fetchPointDetail(String pointId) async {
    final client = _client;
    if (client == null) {
      return null;
    }

    try {
      final dynamic response = await client
          .rpc<dynamic>(
            'get_point_detail',
            params: <String, dynamic>{'p_point_id': pointId},
          )
          .timeout(requestTimeout);

      if (response is! Map<String, dynamic>) {
        return null;
      }
      return PointDetail.fromRpcJson(response);
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Не удалось загрузить карточку точки. Проверьте связь.',
      );
    }
  }

  /// Calls `public.check_nearby_duplicate(p_lng, p_lat, p_type)`.
  Future<List<NearbyDuplicate>> checkNearbyDuplicate({
    required double lng,
    required double lat,
    required PointCategory category,
  }) async {
    final client = _client;
    if (client == null || client.auth.currentUser == null) {
      return const <NearbyDuplicate>[];
    }
    if (category != PointCategory.spot && category != PointCategory.spring) {
      return const <NearbyDuplicate>[];
    }

    try {
      final dynamic response = await client
          .rpc<dynamic>(
            'check_nearby_duplicate',
            params: <String, dynamic>{
              'p_lng': lng,
              'p_lat': lat,
              'p_type': category.apiValue,
            },
          )
          .timeout(requestTimeout);

      if (response is! List<dynamic>) {
        return const <NearbyDuplicate>[];
      }
      return response
          .whereType<Map<String, dynamic>>()
          .map(NearbyDuplicate.fromJson)
          .toList(growable: false);
    } catch (_) {
      return const <NearbyDuplicate>[];
    }
  }

  /// Calls atomic `public.create_spot_or_spring(...)` and returns the created UUID.
  Future<String> createSpotOrSpring(CreatePointRequest request) async {
    final client = _requireAuthedClient();

    try {
      final dynamic response = await client
          .rpc<dynamic>(
            'create_spot_or_spring',
            params: <String, dynamic>{
              'p_point_type': request.category.apiValue,
              'p_title': request.title.trim(),
              'p_lng': request.lng,
              'p_lat': request.lat,
              'p_visibility': request.isPrivate ? 'private' : 'public',
              'p_description': _nullIfBlank(request.description),
              'p_client_uuid': request.clientUuid,
              'p_location_kind': request.locationKind.apiValue,
              'p_heat_level': request.heatLevel.apiValue,
              'p_silence_level': request.silenceLevel.apiValue,
              'p_has_table': request.hasTable,
              'p_has_bench': request.hasBench,
              'p_has_shelter': request.hasShelter,
              'p_has_wind_protection': request.hasWindProtection,
              'p_has_water_nearby': request.hasWaterNearby,
              'p_nearest_spring_id': null,
              'p_has_shop_nearby': request.hasShopNearby,
              'p_seasonality': request.seasonality.apiValue,
              'p_ses_status': request.sesStatus.apiValue,
              'p_has_contamination_alert': false,
              'p_alert_note': null,
              'p_ppm': request.ppm,
              'p_ph': request.ph,
              'p_taste_tags': request.tasteTags,
              'p_measurement_notes': _nullIfBlank(request.measurementNotes),
              'p_tea_category': request.teaCategory?.apiValue,
              'p_tea_name': _nullIfBlank(request.teaName),
              'p_tea_rating': request.teaRating?.apiValue,
              'p_tea_review_notes': _nullIfBlank(request.teaReviewNotes),
              'p_photos': request.photos.map((p) => p.toRpcMap()).toList(),
            },
          )
          .timeout(requestTimeout);

      if (response is Map<String, dynamic> && response['ok'] == true) {
        final pointId = (response['point_id'] ?? '').toString();
        if (pointId.isNotEmpty) {
          return pointId;
        }
      }
      throw const PointServiceException('Не удалось создать точку на сервере.');
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Сервер не ответил вовремя. Попробуйте сохранить точку ещё раз.',
      );
    }
  }

  /// Updates an existing spot or spring (`public.points` + category detail row).
  Future<void> updateSpotOrSpring(UpdatePointRequest request) async {
    final client = _requireAuthedClient();

    try {
      final pointPatch = <String, dynamic>{
        'title': request.title.trim(),
        'description': _nullIfBlank(request.description),
        if (request.visibility != null) 'visibility': request.visibility,
      };
      await client
          .from('points')
          .update(pointPatch)
          .eq('id', request.pointId)
          .timeout(requestTimeout);

      if (request.category == PointCategory.spot) {
        final spotPatch = <String, dynamic>{
          'location_kind': request.locationKind.apiValue,
          'heat_level': request.heatLevel.apiValue,
          'silence_level': request.silenceLevel.apiValue,
          'has_table': request.hasTable,
          'has_bench': request.hasBench,
          'has_shelter': request.hasShelter,
          'has_wind_protection': request.hasWindProtection,
          'has_water_nearby': request.hasWaterNearby,
          'has_shop_nearby': request.hasShopNearby,
          'seasonality': request.seasonality.apiValue,
        };
        if (request.hasExistingCategoryDetails) {
          await client
              .from('spot_details')
              .update(spotPatch)
              .eq('point_id', request.pointId)
              .timeout(requestTimeout);
        } else {
          await client.from('spot_details').insert(<String, dynamic>{
            'point_id': request.pointId,
            ...spotPatch,
          }).timeout(requestTimeout);
        }
      } else if (request.category == PointCategory.spring) {
        final springPatch = <String, dynamic>{
          'ses_status': request.sesStatus.apiValue,
        };
        if (request.hasExistingCategoryDetails) {
          await client
              .from('spring_details')
              .update(springPatch)
              .eq('point_id', request.pointId)
              .timeout(requestTimeout);
        } else {
          await client.from('spring_details').insert(<String, dynamic>{
            'point_id': request.pointId,
            ...springPatch,
          }).timeout(requestTimeout);
        }
      }
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Сервер не ответил вовремя. Попробуйте сохранить изменения ещё раз.',
      );
    }
  }

  /// Updates `sort_order` on editable photos so [coverPhotoId] becomes the cover (`0`).
  Future<void> setCoverPointPhoto({
    required String pointId,
    required String coverPhotoId,
    required List<PointPhoto> editablePhotos,
  }) async {
    final client = _requireAuthedClient();

    try {
      final ordered = <PointPhoto>[
        ...editablePhotos.where((photo) => photo.id == coverPhotoId),
        ...editablePhotos.where((photo) => photo.id != coverPhotoId),
      ];
      for (var i = 0; i < ordered.length; i++) {
        final targetOrder = i.clamp(0, 100);
        if (ordered[i].sortOrder == targetOrder) {
          continue;
        }
        await client
            .from('point_photos')
            .update(<String, dynamic>{'sort_order': targetOrder})
            .eq('id', ordered[i].id)
            .eq('point_id', pointId)
            .timeout(requestTimeout);
      }
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Не удалось обновить обложку фотографии. Проверьте связь.',
      );
    }
  }

  /// Calls `public.create_spot_checkin(...)` (date-only anti-stalking privacy).
  Future<SpotCheckin> createSpotCheckin({
    required String pointId,
    required String clientUuid,
    String? teaName,
    String? notes,
    UploadedPhoto? photo,
    DateTime? checkedDate,
  }) async {
    final client = _requireAuthedClient();

    try {
      final dynamic response = await client
          .rpc<dynamic>(
            'create_spot_checkin',
            params: <String, dynamic>{
              'p_point_id': pointId,
              'p_tea_name': _nullIfBlank(teaName),
              'p_notes': _nullIfBlank(notes),
              'p_photo_thumb_path': photo?.thumbPath,
              'p_photo_full_path': photo?.fullPath,
              'p_client_uuid': clientUuid,
              'p_checked_date': checkedDate != null
                  ? RussianDateFormat.toIsoDate(checkedDate)
                  : null,
            },
          )
          .timeout(requestTimeout);

      if (response is Map<String, dynamic>) {
        return SpotCheckin.fromJson(<String, dynamic>{
          ...response,
          'is_mine': true,
        });
      }
      throw const PointServiceException('Не удалось сохранить отметку чаепития.');
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Превышено время ожидания. Проверьте интернет и попробуйте снова.',
      );
    }
  }

  /// Inserts a water reading into `public.spring_measurements` (NEVER sends `is_outlier`).
  Future<MeasurementSubmissionResult> addSpringMeasurement({
    required String pointId,
    required String clientUuid,
    int? ppm,
    double? ph,
    List<String> tasteTags = const <String>[],
    String? notes,
  }) async {
    final client = _requireAuthedClient();
    final userId = client.auth.currentUser!.id;

    try {
      final row = await client
          .from('spring_measurements')
          .insert(<String, dynamic>{
            'point_id': pointId,
            'author_id': userId,
            'ppm': ppm,
            'ph': ph,
            'taste_tags': tasteTags,
            'notes': _nullIfBlank(notes),
            'client_uuid': clientUuid,
          })
          .select('id, is_outlier')
          .single()
          .timeout(requestTimeout);

      return MeasurementSubmissionResult(
        id: (row['id'] ?? '').toString(),
        isOutlier: row['is_outlier'] == true,
      );
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Не удалось сохранить замер воды. Проверьте связь.',
      );
    }
  }

  /// Inserts a tea pairing review into `public.spring_tea_reviews`.
  Future<void> addSpringTeaReview({
    required String pointId,
    required TeaCategory teaCategory,
    required TeaRating rating,
    required String clientUuid,
    String? teaName,
    String? notes,
  }) async {
    final client = _requireAuthedClient();
    final userId = client.auth.currentUser!.id;

    try {
      await client
          .from('spring_tea_reviews')
          .insert(<String, dynamic>{
            'point_id': pointId,
            'author_id': userId,
            'tea_category': teaCategory.apiValue,
            'tea_name': _nullIfBlank(teaName),
            'rating': rating.apiValue,
            'notes': _nullIfBlank(notes),
            'client_uuid': clientUuid,
          })
          .timeout(requestTimeout);
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Не удалось сохранить отзыв о чае. Проверьте связь.',
      );
    }
  }

  /// Attaches an already-uploaded photo to `public.point_photos`.
  Future<void> addPointPhoto({
    required String pointId,
    required UploadedPhoto photo,
    int sortOrder = 0,
  }) async {
    final client = _requireAuthedClient();
    final userId = client.auth.currentUser!.id;

    try {
      await client
          .from('point_photos')
          .insert(<String, dynamic>{
            'point_id': pointId,
            'author_id': userId,
            'thumb_path': photo.thumbPath,
            'full_path': photo.fullPath,
            'sort_order': sortOrder,
          })
          .timeout(requestTimeout);
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Не удалось прикрепить фотографию. Проверьте связь.',
      );
    }
  }

  /// Inserts a plain-text community comment into `public.comments`.
  Future<void> addComment({
    required String pointId,
    required String body,
    required String clientUuid,
  }) async {
    final client = _requireAuthedClient();
    final userId = client.auth.currentUser!.id;

    try {
      await client
          .from('comments')
          .insert(<String, dynamic>{
            'point_id': pointId,
            'author_id': userId,
            'body': body.trim(),
            'client_uuid': clientUuid,
          })
          .timeout(requestTimeout);
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Не удалось отправить комментарий. Проверьте связь.',
      );
    }
  }

  /// Calls `public.create_tea_cache(...)` and attaches optional public landmark photos.
  Future<CreateTeaCacheResult> createTeaCache(
    CreateTeaCacheRequest request,
  ) async {
    final client = _requireAuthedClient();

    try {
      final dynamic response = await client
          .rpc<dynamic>(
            'create_tea_cache',
            params: <String, dynamic>{
              'p_title': request.title.trim(),
              'p_exact_lng': request.exactLng,
              'p_exact_lat': request.exactLat,
              'p_cache_mode': request.cacheMode.apiValue,
              'p_cache_format': request.cacheFormat.apiValue,
              'p_radius_meters': request.radiusMeters,
              'p_visibility': 'public',
              'p_description': _nullIfBlank(request.description),
              'p_is_surprise': request.isSurprise,
              'p_public_content_desc': request.isSurprise
                  ? null
                  : _nullIfBlank(request.publicContentDesc),
              'p_hint_text': _nullIfBlank(request.hintText),
              'p_moderator_content_photo_path':
                  _nullIfBlank(request.moderatorContentPhotoPath),
              'p_shelf_venue_name': _nullIfBlank(request.shelfVenueName),
              'p_shelf_venue_address': _nullIfBlank(request.shelfVenueAddress),
              'p_shelf_hours': _nullIfBlank(request.shelfHours),
              'p_client_uuid': request.clientUuid,
            },
          )
          .timeout(requestTimeout);

      if (response is! Map<String, dynamic> || response['ok'] != true) {
        throw const PointServiceException('Не удалось создать чайный тайник.');
      }

      final pointId = (response['point_id'] ?? '').toString();
      if (pointId.isEmpty) {
        throw const PointServiceException('Сервер не вернул ID тайника.');
      }

      // Attach optional public landmark photos (best-effort per photo)
      for (var i = 0; i < request.landmarkPhotos.length; i++) {
        await addPointPhoto(
          pointId: pointId,
          photo: request.landmarkPhotos[i],
          sortOrder: i,
        );
      }

      return CreateTeaCacheResult(
        pointId: pointId,
        displayLat: (response['display_lat'] as num?)?.toDouble() ??
            request.exactLat,
        displayLng: (response['display_lng'] as num?)?.toDouble() ??
            request.exactLng,
        radiusMeters:
            (response['radius_meters'] as num?)?.round() ?? request.radiusMeters,
        cacheStatus: CacheStatus.fromApi(response['cache_status'] as String?) ??
            CacheStatus.pendingModeration,
      );
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Сервер не ответил вовремя. Попробуйте отправить тайник ещё раз.',
      );
    }
  }

  /// Inserts a cache find/replenish/not_found log entry into `public.cache_finds`.
  Future<String> addCacheFind({
    required String cacheId,
    required CacheFindAction actionType,
    required String clientUuid,
    String? note,
    UploadedPhoto? photo,
  }) async {
    final client = _requireAuthedClient();
    final userId = client.auth.currentUser!.id;

    try {
      final row = await client
          .from('cache_finds')
          .insert(<String, dynamic>{
            'cache_id': cacheId,
            'finder_id': userId,
            'action_type': actionType.apiValue,
            'note': _nullIfBlank(note),
            'photo_thumb_path': photo?.thumbPath,
            'photo_full_path': photo?.fullPath,
            'client_uuid': clientUuid,
          })
          .select('id')
          .single()
          .timeout(requestTimeout);
      return (row['id'] ?? '').toString();
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Не удалось сохранить отметку о поиске. Проверьте связь.',
      );
    }
  }

  /// Toggles the exclusive «Одобрено Восьмой чашей» editorial badge (admin ONLY).
  Future<EditorialStatus> toggle8ChaVerified({
    required String pointId,
    required bool verified,
  }) async {
    final client = _requireAuthedClient();

    try {
      final dynamic response = await client
          .rpc<dynamic>(
            'toggle_8cha_verified',
            params: <String, dynamic>{
              'p_point_id': pointId,
              'p_verified': verified,
            },
          )
          .timeout(requestTimeout);

      if (response is Map<String, dynamic> && response['ok'] == true) {
        return EditorialStatus.fromApi(response['editorial_status'] as String?);
      }
      throw const PointServiceException('Не удалось изменить статус проверки.');
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException('Превышено время ожидания сервера.');
    }
  }

  /// Fetches pending caches and open reports via `public.get_moderation_queue()` (keeper/admin).
  Future<ModerationQueue> fetchModerationQueue() async {
    final client = _requireAuthedClient();

    try {
      final dynamic response = await client
          .rpc<dynamic>('get_moderation_queue')
          .timeout(requestTimeout);
      if (response is Map<String, dynamic>) {
        return ModerationQueue.fromRpcJson(response);
      }
      return const ModerationQueue();
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Не удалось загрузить очередь модерации. Проверьте связь.',
      );
    }
  }

  /// Approves or rejects a tea cache via `public.moderate_tea_cache`.
  Future<CacheStatus> moderateTeaCache({
    required String cacheId,
    required bool approve,
  }) async {
    final client = _requireAuthedClient();

    try {
      final dynamic response = await client
          .rpc<dynamic>(
            'moderate_tea_cache',
            params: <String, dynamic>{
              'p_cache_id': cacheId,
              'p_approve': approve,
            },
          )
          .timeout(requestTimeout);

      if (response is Map<String, dynamic> && response['ok'] == true) {
        return CacheStatus.fromApi(response['cache_status'] as String?) ??
            (approve ? CacheStatus.active : CacheStatus.rejected);
      }
      throw const PointServiceException('Не удалось выполнить модерацию тайника.');
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException('Превышено время ожидания сервера.');
    }
  }

  /// Resolves an open report via `public.resolve_report` (`dismiss`, `hide_target`, `ban_author`).
  Future<void> resolveReport({
    required String reportId,
    required String action,
  }) async {
    final client = _requireAuthedClient();

    try {
      await client
          .rpc<dynamic>(
            'resolve_report',
            params: <String, dynamic>{
              'p_report_id': reportId,
              'p_action': action,
            },
          )
          .timeout(requestTimeout);
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException('Превышено время ожидания сервера.');
    }
  }

  /// Bans a non-admin user via `public.set_user_moderation_flags` (admin ONLY).
  Future<void> banUser({
    required String userId,
    String? reason,
  }) async {
    final client = _requireAuthedClient();

    try {
      await client
          .rpc<dynamic>(
            'set_user_moderation_flags',
            params: <String, dynamic>{
              'p_target_user_id': userId,
              'p_is_shadowbanned': null,
              'p_is_banned': true,
              'p_ban_reason': _nullIfBlank(reason) ?? 'Заблокирован модератором',
            },
          )
          .timeout(requestTimeout);
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException('Превышено время ожидания сервера.');
    }
  }

  /// Loads the authenticated user's own tea caches (including pending moderation).
  Future<List<MapPoint>> fetchMyCaches() async {
    final client = _client;
    if (client == null || client.auth.currentUser == null) {
      return const <MapPoint>[];
    }
    try {
      final dynamic response = await client
          .rpc<dynamic>('get_my_caches')
          .timeout(requestTimeout);
      if (response is! List<dynamic>) {
        return const <MapPoint>[];
      }
      return response
          .whereType<Map<String, dynamic>>()
          .map(MapPoint.fromRpcJson)
          .toList(growable: false);
    } catch (_) {
      return const <MapPoint>[];
    }
  }

  /// Reads the signed-in user's Telegram link status and notification flags.
  Future<TelegramLinkStatus?> fetchTelegramLinkStatus() async {
    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      return null;
    }
    try {
      final row = await client
          .from('private_accounts')
          .select(
            'telegram_user_id, notify_new_cache, notify_cache_found, '
            'notify_spring_update, notify_replies',
          )
          .eq('id', user.id)
          .maybeSingle()
          .timeout(requestTimeout);
      if (row == null) {
        return null;
      }
      return TelegramLinkStatus.fromRow(row);
    } catch (_) {
      return null;
    }
  }

  /// Updates the user's Telegram notification toggles on `private_accounts`.
  Future<void> updateTelegramNotificationPrefs({
    bool? notifyNewCache,
    bool? notifyCacheFound,
    bool? notifySpringUpdate,
    bool? notifyReplies,
  }) async {
    final client = _requireAuthedClient();
    final userId = client.auth.currentUser!.id;
    final patch = <String, dynamic>{
      'notify_new_cache': ?notifyNewCache,
      'notify_cache_found': ?notifyCacheFound,
      'notify_spring_update': ?notifySpringUpdate,
      'notify_replies': ?notifyReplies,
    };
    if (patch.isEmpty) {
      return;
    }
    try {
      await client
          .from('private_accounts')
          .update(patch)
          .eq('id', userId)
          .timeout(requestTimeout);
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException('Не удалось обновить настройки уведомлений.');
    }
  }

  /// Generates a one-time 15-minute deep-link token for `@bananada_bot`.
  Future<TelegramLinkToken> createTelegramLinkToken() async {
    final client = _requireAuthedClient();

    try {
      final dynamic response = await client
          .rpc<dynamic>('create_telegram_link_token')
          .timeout(requestTimeout);
      if (response is Map<String, dynamic> && response['ok'] == true) {
        return TelegramLinkToken.fromRpcJson(response);
      }
      throw const PointServiceException('Не удалось создать ссылку для Telegram.');
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException('Превышено время ожидания сервера.');
    }
  }

  /// Unlinks the user's Telegram account from notifications.
  Future<void> unlinkTelegram() async {
    final client = _requireAuthedClient();

    try {
      await client.rpc<dynamic>('unlink_my_telegram').timeout(requestTimeout);
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException('Не удалось отключить Telegram.');
    }
  }

  /// Soft-deletes an owned record strictly via `public.soft_delete_own_record`.
  Future<void> softDeleteOwnRecord({
    required String table,
    required String id,
  }) async {
    final client = _requireAuthedClient();

    try {
      await client
          .rpc<dynamic>(
            'soft_delete_own_record',
            params: <String, dynamic>{
              'p_table': table,
              'p_id': id,
            },
          )
          .timeout(requestTimeout);
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException(
        'Не удалось удалить запись. Проверьте подключение к сети.',
      );
    }
  }

  /// Queries the authenticated user's private points (`visibility = 'private'`).
  Future<List<MapPoint>> fetchMyPrivatePoints() async {
    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      return const <MapPoint>[];
    }

    try {
      final rows = await client
          .from('points')
          .select(
            'id, point_type, visibility, editorial_status, title, '
            'description, location, updated_at',
          )
          .eq('author_id', user.id)
          .eq('visibility', 'private')
          .eq('is_deleted', false)
          .order('updated_at', ascending: false)
          .limit(200)
          .timeout(requestTimeout);

      final result = <MapPoint>[];
      for (final row in rows) {
        final coords = decodeLocationPoint(row['location']);
        if (coords == null) {
          continue;
        }
        result.add(
          MapPoint.fromRpcJson(<String, dynamic>{
            ...row,
            'lat': coords.latitude,
            'lng': coords.longitude,
          }),
        );
      }
      return List<MapPoint>.unmodifiable(result);
    } catch (_) {
      return const <MapPoint>[];
    }
  }

  /// Confirms that a public point exists and is accurate (`point_confirmations`).
  /// Two confirmations from trusted+ users automatically promote newcomers.
  Future<void> confirmPoint(String pointId) async {
    final client = _requireAuthedClient();
    final userId = client.auth.currentUser!.id;
    try {
      await client
          .from('point_confirmations')
          .insert(<String, dynamic>{
            'point_id': pointId,
            'user_id': userId,
          })
          .timeout(requestTimeout);
    } on PostgrestException catch (error) {
      if (error.code == '23505') {
        return;
      }
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException('Не удалось подтвердить точку.');
    }
  }

  /// Removes the caller's previous confirmation on a point.
  Future<void> unconfirmPoint(String pointId) async {
    final client = _requireAuthedClient();
    final userId = client.auth.currentUser!.id;
    try {
      await client
          .from('point_confirmations')
          .delete()
          .eq('point_id', pointId)
          .eq('user_id', userId)
          .timeout(requestTimeout);
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException('Не удалось снять подтверждение.');
    }
  }

  /// Submits a weighted community report against a point (`public.reports`).
  Future<void> reportPoint({
    required String pointId,
    required String reason,
    String? details,
  }) async {
    final client = _requireAuthedClient();
    final userId = client.auth.currentUser!.id;
    try {
      await client
          .from('reports')
          .insert(<String, dynamic>{
            'target_type': 'point',
            'target_id': pointId,
            'reporter_id': userId,
            'reason': reason.trim(),
            'details': _nullIfBlank(details),
            'is_emergency_suspicious': false,
          })
          .timeout(requestTimeout);
    } on PostgrestException catch (error) {
      if (error.code == '23505') {
        throw const PointServiceException(
          'Вы уже отправляли жалобу на эту точку. Она в очереди проверки.',
        );
      }
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException('Не удалось отправить жалобу.');
    }
  }

  /// Promotes a community member's trust level (keeper can grant `trusted`;
  /// admin can grant `trusted` or `keeper`).
  Future<void> promoteUserTrust({
    required String targetUserId,
    required TrustLevel newLevel,
  }) async {
    final client = _requireAuthedClient();
    try {
      await client.rpc<dynamic>(
        'promote_user_trust',
        params: <String, dynamic>{
          'p_target_user_id': targetUserId,
          'p_new_level': newLevel.apiValue,
        },
      ).timeout(requestTimeout);
    } on PostgrestException catch (error) {
      throw PointServiceException(_mapError(error.message));
    } on TimeoutException {
      throw const PointServiceException('Не удалось обновить уровень доверия.');
    }
  }

  /// Decodes either a PostGIS GeoJSON Point map or a hex EWKB/WKB Point string
  /// (`ST_MakePoint(lng, lat)`) into a [LatLng] coordinate pair.
  static LatLng? decodeLocationPoint(Object? raw) {
    if (raw is Map<String, dynamic>) {
      final coords = raw['coordinates'];
      if (coords is List<dynamic> && coords.length >= 2) {
        final lng = coords[0] is num ? (coords[0] as num).toDouble() : null;
        final lat = coords[1] is num ? (coords[1] as num).toDouble() : null;
        if (lng != null &&
            lat != null &&
            lng.isFinite &&
            lat.isFinite &&
            lat >= -90 &&
            lat <= 90 &&
            lng >= -180 &&
            lng <= 180) {
          return LatLng(lat, lng);
        }
      }
      return null;
    }
    return decodeEwkbPoint(raw?.toString());
  }

  /// Decodes a PostGIS hex EWKB / WKB Point string (`ST_MakePoint(lng, lat)`)
  /// into a [LatLng] coordinate pair.
  static LatLng? decodeEwkbPoint(String? hex) {
    if (hex == null) {
      return null;
    }
    final clean = hex.trim();
    if (clean.length < 42 || clean.length.isOdd) {
      return null;
    }
    try {
      final byteCount = clean.length ~/ 2;
      final bytes = Uint8List(byteCount);
      for (var i = 0; i < byteCount; i++) {
        bytes[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
      }
      final data = ByteData.sublistView(bytes);
      final endian = bytes[0] == 1 ? Endian.little : Endian.big;
      final geomType = data.getUint32(1, endian);
      final hasSrid = (geomType & 0x20000000) != 0;
      final baseType = geomType & 0x000000FF;
      if (baseType != 1) {
        return null;
      }
      final offset = hasSrid ? 9 : 5;
      if (byteCount < offset + 16) {
        return null;
      }
      final lng = data.getFloat64(offset, endian);
      final lat = data.getFloat64(offset + 8, endian);
      if (!lng.isFinite || !lat.isFinite || lat < -90 || lat > 90 || lng < -180 || lng > 180) {
        return null;
      }
      return LatLng(lat, lng);
    } catch (_) {
      return null;
    }
  }

  SupabaseClient _requireAuthedClient() {
    final client = _client;
    if (client == null) {
      throw const PointServiceException(
        'Облако Supabase не подключено. Изменения недоступны в демо-режиме.',
      );
    }
    if (client.auth.currentUser == null) {
      throw const PointServiceException('Для этого действия войдите в аккаунт.');
    }
    return client;
  }

  static String? _nullIfBlank(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  static String _mapError(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('authentication required') || lower.contains('jwt')) {
      return 'Войдите в аккаунт, чтобы выполнить это действие.';
    }
    if (lower.contains('banned')) {
      return 'Доступ к публикации ограничен модератором.';
    }
    if (lower.contains('daily limit')) {
      return 'Достигнут суточный лимит для новичков. Попробуйте снова завтра.';
    }
    if (lower.contains('cannot include links')) {
      return 'Новичкам временно недоступны ссылки и @ники в описаниях и комментариях.';
    }
    if (lower.contains('cannot delete or hide verified_by_8cha')) {
      return 'Точки, одобренные Восьмой\u00A0чашей, нельзя скрыть в личные или удалить.';
    }
    if (lower.contains('cannot delete verified_by_8cha')) {
      return 'Точки, одобренные Восьмой\u00A0чашей, защищены от удаления.';
    }
    if (lower.contains('upload-photo pipeline')) {
      return 'Фотографию нужно загрузить заново перед сохранением.';
    }
    if (lower.contains('only trusted members can create tea caches') ||
        lower.contains('newcomers cannot create tea caches')) {
      return 'Создавать чайные тайники могут проверенные участники. Получите 2 подтверждения ваших точек или приглашение Хранителя.';
    }
    if (lower.contains('surprise caches require a moderator content photo')) {
      return 'Для тайника-сюрприза обязательно фото контейнера и содержимого для проверки модератором.';
    }
    if (lower.contains('at most 1 find entry per tea cache within 24 hours')) {
      return 'Вы уже оставляли отметку у этого тайника за последние 24 часа.';
    }
    if (lower.contains('inactive, unapproved, or hidden tea cache')) {
      return 'Этот тайник сейчас на модерации, скрыт или уже в архиве.';
    }
    if (lower.contains('private point')) {
      return 'Статус «Одобрено Восьмой\u00A0чашей» можно выдать только публичной точке.';
    }
    if (lower.contains('cannot confirm your own point')) {
      return 'Свою точку подтверждать нельзя: её подтвердят другие участники.';
    }
    if (lower.contains('only active public points can be confirmed')) {
      return 'Подтверждать можно только активные публичные точки.';
    }
    if (lower.contains('non_empty')) {
      return 'Укажите хотя бы один параметр: PPM, pH, теги вкуса или заметку.';
    }
    return 'Не удалось выполнить запрос. Попробуйте ещё раз.';
  }
}
