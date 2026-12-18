import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

/// State and mutations for editing an existing tea spot or spring (`/point/:id/edit`).
class EditPointViewModel extends ChangeNotifier {
  EditPointViewModel({
    required this.initialDetail,
    required this.isModerator,
    required this._pointRepository,
    required this._photoUploadService,
  })  : _title = initialDetail.point.title,
        _description = initialDetail.point.description ?? '',
        _isPrivate = initialDetail.point.isPrivate,
        _photos = List<PointPhoto>.of(initialDetail.photos),
        _locationKind =
            initialDetail.spotDetails?.locationKind ?? SpotLocationKind.other,
        _heatLevel = initialDetail.spotDetails?.heatLevel ??
            initialDetail.point.heatLevel ??
            HeatLevel.thermosOnly,
        _silenceLevel = initialDetail.spotDetails?.silenceLevel ??
            initialDetail.point.silenceLevel ??
            SilenceLevel.calm,
        _hasTable = initialDetail.spotDetails?.hasTable ?? false,
        _hasBench = initialDetail.spotDetails?.hasBench ?? false,
        _hasShelter = initialDetail.spotDetails?.hasShelter ?? false,
        _hasWindProtection =
            initialDetail.spotDetails?.hasWindProtection ?? false,
        _hasWaterNearby = initialDetail.spotDetails?.hasWaterNearby ?? false,
        _hasShopNearby = initialDetail.spotDetails?.hasShopNearby ?? false,
        _seasonality =
            initialDetail.spotDetails?.seasonality ?? SeasonalityKind.allYear,
        _sesStatus =
            initialDetail.springDetails?.sesStatus ?? SesStatus.unknown;

  static const int maxGalleryBatch = 5;

  final PointDetail initialDetail;
  final bool isModerator;
  final PointRepository _pointRepository;
  final PhotoUploadService _photoUploadService;

  String _title;
  String _description;
  bool _isPrivate;
  List<PointPhoto> _photos;

  SpotLocationKind _locationKind;
  HeatLevel _heatLevel;
  SilenceLevel _silenceLevel;
  bool _hasTable;
  bool _hasBench;
  bool _hasShelter;
  bool _hasWindProtection;
  bool _hasWaterNearby;
  bool _hasShopNearby;
  SeasonalityKind _seasonality;

  SesStatus _sesStatus;

  bool _isUploadingPhoto = false;
  String? _uploadProgressText;
  bool _isMutatingPhoto = false;
  bool _isSaving = false;
  bool _photosMutated = false;
  String? _errorMessage;
  bool _isDisposed = false;

  PointCategory get category => initialDetail.point.category;
  String get pointId => initialDetail.point.id;
  bool get isMine => initialDetail.isMine;
  bool get canToggleVisibility =>
      initialDetail.isMine &&
      (!initialDetail.point.isVerifiedBy8Cha || isModerator);

  String get title => _title;
  String get description => _description;
  bool get isPrivate => _isPrivate;
  List<PointPhoto> get photos => List<PointPhoto>.unmodifiable(_photos);

  SpotLocationKind get locationKind => _locationKind;
  HeatLevel get heatLevel => _heatLevel;
  SilenceLevel get silenceLevel => _silenceLevel;
  bool get hasTable => _hasTable;
  bool get hasBench => _hasBench;
  bool get hasShelter => _hasShelter;
  bool get hasWindProtection => _hasWindProtection;
  bool get hasWaterNearby => _hasWaterNearby;
  bool get hasShopNearby => _hasShopNearby;
  SeasonalityKind get seasonality => _seasonality;
  SesStatus get sesStatus => _sesStatus;

  bool get isUploadingPhoto => _isUploadingPhoto;
  String? get uploadProgressText => _uploadProgressText;
  bool get isMutatingPhoto => _isMutatingPhoto;
  bool get isSaving => _isSaving;
  bool get photosMutated => _photosMutated;
  String? get errorMessage => _errorMessage;

  bool canEditPhoto(PointPhoto photo) => photo.isMine || isModerator;

  void setTitle(String value) {
    _title = value;
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  void setDescription(String value) {
    _description = value;
  }

  void setPrivate(bool value) {
    if (!canToggleVisibility || _isPrivate == value) {
      return;
    }
    _isPrivate = value;
    notifyListeners();
  }

  void setLocationKind(SpotLocationKind value) {
    _locationKind = value;
    notifyListeners();
  }

  void setHeatLevel(HeatLevel value) {
    _heatLevel = value;
    notifyListeners();
  }

  void setSilenceLevel(SilenceLevel value) {
    _silenceLevel = value;
    notifyListeners();
  }

  void setSeasonality(SeasonalityKind value) {
    _seasonality = value;
    notifyListeners();
  }

  void toggleTable() {
    _hasTable = !_hasTable;
    notifyListeners();
  }

  void toggleBench() {
    _hasBench = !_hasBench;
    notifyListeners();
  }

  void toggleShelter() {
    _hasShelter = !_hasShelter;
    notifyListeners();
  }

  void toggleWindProtection() {
    _hasWindProtection = !_hasWindProtection;
    notifyListeners();
  }

  void toggleWaterNearby() {
    _hasWaterNearby = !_hasWaterNearby;
    notifyListeners();
  }

  void toggleShopNearby() {
    _hasShopNearby = !_hasShopNearby;
    notifyListeners();
  }

  void setSesStatus(SesStatus value) {
    _sesStatus = value;
    notifyListeners();
  }

  /// Picks 1 photo (camera) or up to 5 photos (gallery) and attaches them.
  Future<({int addedCount, String? error})> uploadPhotos({
    required ImageSource source,
    required String? accessToken,
  }) async {
    _isUploadingPhoto = true;
    _uploadProgressText = 'Загрузка...';
    _errorMessage = null;
    _notifySafe();

    try {
      final baseOrder = _photos.isEmpty
          ? 0
          : _photos
                  .map((p) => p.sortOrder)
                  .reduce((a, b) => a > b ? a : b) +
              1;

      if (source == ImageSource.gallery) {
        final batch = await _photoUploadService.pickMultipleFromGalleryAndUpload(
          maxCount: maxGalleryBatch,
          accessToken: accessToken,
          onProgress: (current, total) {
            _uploadProgressText =
                total > 1 ? 'Фото $current из $total...' : 'Загрузка...';
            _notifySafe();
          },
        );
        if (_isDisposed) {
          return (addedCount: 0, error: null);
        }

        var attached = 0;
        String? attachError = batch.errorMessage;
        for (var i = 0; i < batch.uploaded.length; i++) {
          try {
            await _pointRepository.addPointPhoto(
              pointId: pointId,
              photo: batch.uploaded[i],
              sortOrder: (baseOrder + i).clamp(0, 100),
            );
            attached += 1;
          } on PointServiceException catch (error) {
            attachError = error.message;
            break;
          }
        }
        if (attached > 0) {
          _photosMutated = true;
          await _refreshPhotos();
        }
        return (addedCount: attached, error: attachError);
      }

      final uploaded = await _photoUploadService.pickAndUpload(
        source: source,
        accessToken: accessToken,
      );
      if (uploaded == null || _isDisposed) {
        return (addedCount: 0, error: null);
      }
      await _pointRepository.addPointPhoto(
        pointId: pointId,
        photo: uploaded,
        sortOrder: baseOrder.clamp(0, 100),
      );
      _photosMutated = true;
      await _refreshPhotos();
      return (addedCount: 1, error: null);
    } on PhotoUploadException catch (error) {
      return (addedCount: 0, error: error.message);
    } on PointServiceException catch (error) {
      return (addedCount: 0, error: error.message);
    } catch (_) {
      return (addedCount: 0, error: 'Не удалось загрузить фотографию.');
    } finally {
      _isUploadingPhoto = false;
      _uploadProgressText = null;
      _notifySafe();
    }
  }

  Future<String?> deletePhoto(PointPhoto photo) async {
    if (!canEditPhoto(photo)) {
      return 'Можно удалить только свои фотографии.';
    }
    _isMutatingPhoto = true;
    _errorMessage = null;
    _notifySafe();

    try {
      await _pointRepository.softDeleteOwnRecord(
        table: 'point_photos',
        id: photo.id,
      );
      _photosMutated = true;
      _photos = _photos.where((item) => item.id != photo.id).toList();
      await _refreshPhotos();
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось удалить фотографию.';
    } finally {
      _isMutatingPhoto = false;
      _notifySafe();
    }
  }

  Future<String?> setCoverPhoto(PointPhoto photo) async {
    if (!canEditPhoto(photo)) {
      return 'Эту фотографию нельзя назначить обложкой.';
    }
    _isMutatingPhoto = true;
    _errorMessage = null;
    _notifySafe();

    try {
      final editable = _photos.where(canEditPhoto).toList(growable: false);
      await _pointRepository.setCoverPointPhoto(
        pointId: pointId,
        coverPhotoId: photo.id,
        editablePhotos: editable,
      );
      _photosMutated = true;
      // Optimistically reorder immediately, then confirm from server.
      _photos = <PointPhoto>[
        photo,
        ..._photos.where((item) => item.id != photo.id),
      ];
      await _refreshPhotos();
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось сменить обложку.';
    } finally {
      _isMutatingPhoto = false;
      _notifySafe();
    }
  }

  Future<void> _refreshPhotos() async {
    try {
      final fresh = await _pointRepository.fetchPointDetail(pointId);
      if (!_isDisposed && fresh != null) {
        _photos = List<PointPhoto>.of(fresh.photos);
      }
    } catch (_) {
      // Keep local photo list if detail reload fails transiently.
    }
  }

  String? validateForm() {
    final trimmed = _title.trim();
    if (trimmed.length < 3 || trimmed.length > 120) {
      return 'Введите название точки (от 3 до 120 символов).';
    }
    return null;
  }

  /// Persists point & detail edits and returns the refreshed [MapPoint] or `null`.
  Future<MapPoint?> save() async {
    final validation = validateForm();
    if (validation != null) {
      _errorMessage = validation;
      notifyListeners();
      return null;
    }

    _isSaving = true;
    _errorMessage = null;
    _notifySafe();

    try {
      final hasExistingDetails = category == PointCategory.spot
          ? initialDetail.spotDetails != null
          : initialDetail.springDetails != null;

      await _pointRepository.updateSpotOrSpring(
        UpdatePointRequest(
          pointId: pointId,
          category: category,
          title: _title.trim(),
          description: _description,
          visibility:
              canToggleVisibility ? (_isPrivate ? 'private' : 'public') : null,
          hasExistingCategoryDetails: hasExistingDetails,
          locationKind: _locationKind,
          heatLevel: _heatLevel,
          silenceLevel: _silenceLevel,
          hasTable: _hasTable,
          hasBench: _hasBench,
          hasShelter: _hasShelter,
          hasWindProtection: _hasWindProtection,
          hasWaterNearby: _hasWaterNearby,
          hasShopNearby: _hasShopNearby,
          seasonality: _seasonality,
          sesStatus: _sesStatus,
        ),
      );

      final freshDetail = await _pointRepository.fetchPointDetail(pointId);
      if (freshDetail != null) {
        return freshDetail.point;
      }

      // Fallback optimistic MapPoint if reload returned null transiently.
      return MapPoint(
        id: initialDetail.point.id,
        category: initialDetail.point.category,
        title: _title.trim(),
        lat: initialDetail.point.lat,
        lng: initialDetail.point.lng,
        updatedAt: DateTime.now().toUtc(),
        visibility: canToggleVisibility
            ? (_isPrivate ? 'private' : 'public')
            : initialDetail.point.visibility,
        editorialStatus: initialDetail.point.editorialStatus,
        latestPpm: initialDetail.point.latestPpm,
        latestPh: initialDetail.point.latestPh,
        heatLevel:
            category == PointCategory.spot ? _heatLevel : initialDetail.point.heatLevel,
        silenceLevel: category == PointCategory.spot
            ? _silenceLevel
            : initialDetail.point.silenceLevel,
        coverThumbPath: _photos.isNotEmpty
            ? _photos.first.thumbPath
            : initialDetail.point.coverThumbPath,
        description: _description.trim().isEmpty ? null : _description.trim(),
      );
    } on PointServiceException catch (error) {
      _errorMessage = error.message;
      return null;
    } catch (_) {
      _errorMessage =
          'Не удалось сохранить изменения. Проверьте связь и попробуйте снова.';
      return null;
    } finally {
      _isSaving = false;
      _notifySafe();
    }
  }

  void _notifySafe() {
    if (!_isDisposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
