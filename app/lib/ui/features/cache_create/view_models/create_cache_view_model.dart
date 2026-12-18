import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/data/services/telegram_notify_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:uuid/uuid.dart';

/// State and validation logic for the 3-step Tea Cache creation wizard (`S04C`).
class CreateCacheViewModel extends ChangeNotifier {
  CreateCacheViewModel({
    required this._pointRepository,
    required this._photoUploadService,
    required this._locationService,
    required this._telegramNotifyService,
    required LatLng initialCoordinates,
    String? clientUuid,
  })  : _coordinates = initialCoordinates,
        _clientUuid = clientUuid ?? const Uuid().v4();

  static const int maxLandmarkPhotos = 5;
  static const List<int> radiusPresets = <int>[50, 100, 150, 200, 300, 500];

  final PointRepository _pointRepository;
  final PhotoUploadService _photoUploadService;
  final LocationService _locationService;
  final TelegramNotifyService _telegramNotifyService;
  final String _clientUuid;

  int _currentStep = 0;
  LatLng _coordinates;
  bool _isLocating = false;

  CacheFormat _cacheFormat = CacheFormat.radiusPhoto;
  CacheMode _cacheMode = CacheMode.exchange;
  int _radiusMeters = 150;

  String _title = '';
  String _description = '';
  bool _isSurprise = false;
  String _publicContentDesc = '';
  String _hintText = '';
  String _shelfVenueName = '';
  String _shelfVenueAddress = '';
  String _shelfHours = '';

  UploadedPhoto? _secretModeratorPhoto;
  bool _isUploadingSecretPhoto = false;

  final List<UploadedPhoto> _landmarkPhotos = <UploadedPhoto>[];
  bool _isUploadingLandmarkPhoto = false;
  String? _landmarkUploadProgressText;

  // Mandatory anti-228 safety checklist
  bool _checkRigidContainer = false;
  bool _checkLegalTeaOnly = false;
  bool _checkSafeZone = false;

  bool _isSubmitting = false;
  String? _errorMessage;
  bool _isDisposed = false;

  int get currentStep => _currentStep;
  LatLng get coordinates => _coordinates;
  bool get isLocating => _isLocating;
  CacheFormat get cacheFormat => _cacheFormat;
  CacheMode get cacheMode => _cacheMode;
  int get radiusMeters => isRadiusFormat ? _radiusMeters : 0;
  bool get isRadiusFormat =>
      _cacheFormat == CacheFormat.radiusPhoto ||
      _cacheFormat == CacheFormat.radiusRiddle;
  bool get isTeaShelf => _cacheFormat == CacheFormat.teaShelf;

  String get title => _title;
  String get description => _description;
  bool get isSurprise => _isSurprise;
  String get publicContentDesc => _publicContentDesc;
  String get hintText => _hintText;
  String get shelfVenueName => _shelfVenueName;
  String get shelfVenueAddress => _shelfVenueAddress;
  String get shelfHours => _shelfHours;

  UploadedPhoto? get secretModeratorPhoto => _secretModeratorPhoto;
  bool get isUploadingSecretPhoto => _isUploadingSecretPhoto;

  List<UploadedPhoto> get landmarkPhotos =>
      List<UploadedPhoto>.unmodifiable(_landmarkPhotos);
  bool get isUploadingLandmarkPhoto => _isUploadingLandmarkPhoto;
  String? get landmarkUploadProgressText => _landmarkUploadProgressText;

  bool get checkRigidContainer => _checkRigidContainer;
  bool get checkLegalTeaOnly => _checkLegalTeaOnly;
  bool get checkSafeZone => _checkSafeZone;
  bool get allSafetyChecksPassed =>
      _checkRigidContainer && _checkLegalTeaOnly && _checkSafeZone;

  bool get isSubmitting => _isSubmitting;
  bool get isAnyUploadActive =>
      _isUploadingSecretPhoto || _isUploadingLandmarkPhoto;
  String? get errorMessage => _errorMessage;

  void setStep(int step) {
    final clamped = step.clamp(0, 2);
    if (_currentStep == clamped) return;
    _currentStep = clamped;
    _errorMessage = null;
    notifyListeners();
  }

  void setCoordinates(LatLng next) {
    _coordinates = next;
    _errorMessage = null;
    notifyListeners();
  }

  void setCacheFormat(CacheFormat next) {
    if (_cacheFormat == next) return;
    _cacheFormat = next;
    if (isRadiusFormat && (_radiusMeters < 50 || _radiusMeters > 500)) {
      _radiusMeters = 150;
    }
    _errorMessage = null;
    notifyListeners();
  }

  void setCacheMode(CacheMode next) {
    if (_cacheMode == next) return;
    _cacheMode = next;
    notifyListeners();
  }

  void setRadiusMeters(int meters) {
    final clamped = meters.clamp(50, 500);
    if (_radiusMeters == clamped) return;
    _radiusMeters = clamped;
    notifyListeners();
  }

  void setTitle(String value) {
    _title = value;
    _clearErrorIfSet();
  }

  void setDescription(String value) {
    _description = value;
  }

  void setSurprise(bool value) {
    if (_isSurprise == value) return;
    _isSurprise = value;
    _errorMessage = null;
    notifyListeners();
  }

  void setPublicContentDesc(String value) {
    _publicContentDesc = value;
    _clearErrorIfSet();
  }

  void setHintText(String value) {
    _hintText = value;
    _clearErrorIfSet();
  }

  void setShelfVenueName(String value) {
    _shelfVenueName = value;
    _clearErrorIfSet();
  }

  void setShelfVenueAddress(String value) {
    _shelfVenueAddress = value;
  }

  void setShelfHours(String value) {
    _shelfHours = value;
  }

  void setCheckRigidContainer(bool value) {
    _checkRigidContainer = value;
    _clearErrorIfSet();
    notifyListeners();
  }

  void setCheckLegalTeaOnly(bool value) {
    _checkLegalTeaOnly = value;
    _clearErrorIfSet();
    notifyListeners();
  }

  void setCheckSafeZone(bool value) {
    _checkSafeZone = value;
    _clearErrorIfSet();
    notifyListeners();
  }

  Future<LocationResult> snapToUserGps() async {
    _isLocating = true;
    _notifySafe();
    try {
      final result = await _locationService.getCurrentPosition();
      if (!_isDisposed && result.isSuccess && result.coordinates != null) {
        _coordinates = result.coordinates!;
      }
      return result;
    } finally {
      _isLocating = false;
      _notifySafe();
    }
  }

  /// Uploads private container/content photo for moderator (`purpose: 'cache_secret'`).
  Future<String?> pickSecretPhoto({
    required ImageSource source,
    required String? accessToken,
  }) async {
    _isUploadingSecretPhoto = true;
    _errorMessage = null;
    _notifySafe();

    try {
      final uploaded = await _photoUploadService.pickAndUpload(
        source: source,
        accessToken: accessToken,
        purpose: 'cache_secret',
      );
      if (!_isDisposed && uploaded != null) {
        _secretModeratorPhoto = uploaded;
      }
      return null;
    } on PhotoUploadException catch (error) {
      _errorMessage = error.message;
      return error.message;
    } finally {
      _isUploadingSecretPhoto = false;
      _notifySafe();
    }
  }

  void clearSecretPhoto() {
    _secretModeratorPhoto = null;
    notifyListeners();
  }

  /// Uploads 1 (camera) or up to 5 (gallery) public landmark photos (`purpose: 'point'`).
  Future<String?> pickLandmarkPhotos({
    required ImageSource source,
    required String? accessToken,
  }) async {
    final remaining = maxLandmarkPhotos - _landmarkPhotos.length;
    if (remaining <= 0) {
      return 'Можно прикрепить не более $maxLandmarkPhotos фото-ориентиров.';
    }
    _isUploadingLandmarkPhoto = true;
    _landmarkUploadProgressText = 'Загрузка...';
    _errorMessage = null;
    _notifySafe();

    try {
      if (source == ImageSource.gallery && remaining > 1) {
        final batch = await _photoUploadService.pickMultipleFromGalleryAndUpload(
          maxCount: remaining,
          accessToken: accessToken,
          onProgress: (current, total) {
            _landmarkUploadProgressText =
                total > 1 ? 'Фото $current из $total...' : 'Загрузка...';
            _notifySafe();
          },
        );
        if (!_isDisposed && batch.uploaded.isNotEmpty) {
          _landmarkPhotos.addAll(batch.uploaded.take(remaining));
        }
        if (batch.errorMessage != null) {
          _errorMessage = batch.errorMessage;
          return batch.errorMessage;
        }
        return null;
      }

      final uploaded = await _photoUploadService.pickAndUpload(
        source: source,
        accessToken: accessToken,
      );
      if (!_isDisposed && uploaded != null) {
        _landmarkPhotos.add(uploaded);
      }
      return null;
    } on PhotoUploadException catch (error) {
      _errorMessage = error.message;
      return error.message;
    } finally {
      _isUploadingLandmarkPhoto = false;
      _landmarkUploadProgressText = null;
      _notifySafe();
    }
  }

  void removeLandmarkPhotoAt(int index) {
    if (index < 0 || index >= _landmarkPhotos.length) return;
    _landmarkPhotos.removeAt(index);
    notifyListeners();
  }

  String? validateDetailsStep() {
    final trimmedTitle = _title.trim();
    if (trimmedTitle.length < 3 || trimmedTitle.length > 120) {
      return 'Введите название тайника (от 3 до 120 символов).';
    }
    if (_isSurprise && _secretModeratorPhoto == null) {
      return 'Для режима «Сюрприз» обязательно приложите фото контейнера и содержимого для модератора.';
    }
    if (!_isSurprise && _publicContentDesc.trim().length < 3) {
      return 'Опишите, какой чай или посуда лежит внутри (или включите режим «Сюрприз»).';
    }
    if (_cacheFormat == CacheFormat.radiusRiddle && _hintText.trim().length < 5) {
      return 'Для формата «Зона поиска и загадка» напишите загадку или словесный ориентир.';
    }
    if (_cacheFormat == CacheFormat.teaShelf && _shelfVenueName.trim().length < 2) {
      return 'Укажите название чайной или пространства для «Чайной полки у своих».';
    }
    return null;
  }

  String? validateAll() {
    if (_coordinates.latitude == 0 && _coordinates.longitude == 0) {
      return 'Укажите точное место тайника на карте.';
    }
    final detailsError = validateDetailsStep();
    if (detailsError != null) {
      return detailsError;
    }
    if (!allSafetyChecksPassed) {
      return 'Подтвердите все три пункта правил безопасности перед отправкой на модерацию.';
    }
    return null;
  }

  Future<CreateTeaCacheResult?> submit({required String? accessToken}) async {
    final validation = validateAll();
    if (validation != null) {
      _errorMessage = validation;
      notifyListeners();
      return null;
    }

    _isSubmitting = true;
    _errorMessage = null;
    _notifySafe();

    try {
      final result = await _pointRepository.createTeaCache(
        CreateTeaCacheRequest(
          title: _title.trim(),
          exactLng: _coordinates.longitude,
          exactLat: _coordinates.latitude,
          cacheMode: _cacheMode,
          cacheFormat: _cacheFormat,
          radiusMeters: radiusMeters,
          clientUuid: _clientUuid,
          description: _description,
          isSurprise: _isSurprise,
          publicContentDesc: _isSurprise ? null : _publicContentDesc,
          hintText: _hintText,
          moderatorContentPhotoPath: _secretModeratorPhoto?.fullPath,
          shelfVenueName: isTeaShelf ? _shelfVenueName : null,
          shelfVenueAddress: isTeaShelf ? _shelfVenueAddress : null,
          shelfHours: isTeaShelf ? _shelfHours : null,
          landmarkPhotos: List<UploadedPhoto>.unmodifiable(_landmarkPhotos),
        ),
      );

      // Notify linked moderators in Telegram (best-effort, deduplicated server-side)
      await _telegramNotifyService.notifyCachePending(
        pointId: result.pointId,
        accessToken: accessToken,
      );

      return result;
    } on PointServiceException catch (error) {
      _errorMessage = error.message;
      return null;
    } catch (_) {
      _errorMessage =
          'Не удалось отправить тайник. Проверьте связь и попробуйте снова.';
      return null;
    } finally {
      _isSubmitting = false;
      _notifySafe();
    }
  }

  void _clearErrorIfSet() {
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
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
