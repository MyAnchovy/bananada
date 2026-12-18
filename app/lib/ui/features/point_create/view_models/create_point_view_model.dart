import 'dart:async';

import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/location_service.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart';
import 'package:uuid/uuid.dart';

/// State and validation logic for the 2-step point creation wizard (`S05`).
class CreatePointViewModel extends ChangeNotifier {
  CreatePointViewModel({
    required this._pointRepository,
    required this._photoUploadService,
    required this._locationService,
    required LatLng initialCoordinates,
    PointCategory initialCategory = PointCategory.spot,
    bool initialIsPrivate = false,
    String? clientUuid,
  })  : _coordinates = initialCoordinates,
        _category = initialCategory == PointCategory.spring
            ? PointCategory.spring
            : PointCategory.spot,
        _isPrivate = initialIsPrivate,
        _clientUuid = clientUuid ?? const Uuid().v4();

  static const int maxPhotos = 5;

  static const List<String> waterTasteOptions = <String>[
    'Мягкая',
    'Сладковатая',
    'Минеральная',
    'Без запаха',
    'Жёсткая',
    'Железистая',
  ];

  final PointRepository _pointRepository;
  final PhotoUploadService _photoUploadService;
  final LocationService _locationService;
  final String _clientUuid;

  int _currentStep = 0;
  PointCategory _category;
  LatLng _coordinates;
  bool _isPrivate;
  bool _isLocating = false;
  bool _isCheckingDuplicates = false;
  List<NearbyDuplicate> _nearbyDuplicates = const <NearbyDuplicate>[];

  String _title = '';
  String _description = '';
  final List<UploadedPhoto> _photos = <UploadedPhoto>[];
  bool _isUploadingPhoto = false;
  String? _uploadProgressText;

  // Spot fields
  SpotLocationKind _locationKind = SpotLocationKind.forest;
  HeatLevel _heatLevel = HeatLevel.thermosOnly;
  SilenceLevel _silenceLevel = SilenceLevel.calm;
  bool _hasTable = false;
  bool _hasBench = false;
  bool _hasShelter = false;
  bool _hasWindProtection = false;
  bool _hasWaterNearby = false;
  bool _hasShopNearby = false;
  SeasonalityKind _seasonality = SeasonalityKind.allYear;

  // Spring fields
  String _ppmText = '';
  String _phText = '';
  final Set<String> _tasteTags = <String>{};
  String _measurementNotes = '';
  bool _includeTeaReview = false;
  TeaCategory _teaCategory = TeaCategory.lightOolong;
  String _teaName = '';
  TeaRating _teaRating = TeaRating.excellent;
  String _teaReviewNotes = '';

  bool _isSubmitting = false;
  String? _errorMessage;
  Timer? _duplicateDebounce;
  int _duplicateSeq = 0;
  bool _isDisposed = false;

  int get currentStep => _currentStep;
  PointCategory get category => _category;
  LatLng get coordinates => _coordinates;
  bool get isPrivate => _isPrivate;
  bool get isLocating => _isLocating;
  bool get isCheckingDuplicates => _isCheckingDuplicates;
  List<NearbyDuplicate> get nearbyDuplicates => _nearbyDuplicates;

  String get title => _title;
  String get description => _description;
  List<UploadedPhoto> get photos => List<UploadedPhoto>.unmodifiable(_photos);
  bool get isUploadingPhoto => _isUploadingPhoto;
  String? get uploadProgressText => _uploadProgressText;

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

  String get ppmText => _ppmText;
  String get phText => _phText;
  Set<String> get tasteTags => Set<String>.unmodifiable(_tasteTags);
  String get measurementNotes => _measurementNotes;
  bool get includeTeaReview => _includeTeaReview;
  TeaCategory get teaCategory => _teaCategory;
  String get teaName => _teaName;
  TeaRating get teaRating => _teaRating;
  String get teaReviewNotes => _teaReviewNotes;

  bool get isSubmitting => _isSubmitting;
  String? get errorMessage => _errorMessage;
  String get clientUuid => _clientUuid;

  void setStep(int step) {
    final clamped = step.clamp(0, 1);
    if (_currentStep == clamped) {
      return;
    }
    _currentStep = clamped;
    _errorMessage = null;
    notifyListeners();
  }

  void setCategory(PointCategory next) {
    if (next != PointCategory.spot && next != PointCategory.spring) {
      return;
    }
    if (_category == next) {
      return;
    }
    _category = next;
    _errorMessage = null;
    notifyListeners();
    scheduleDuplicateCheck();
  }

  void setCoordinates(LatLng next) {
    _coordinates = next;
    _errorMessage = null;
    notifyListeners();
    scheduleDuplicateCheck();
  }

  void setPrivate(bool value) {
    if (_isPrivate == value) {
      return;
    }
    _isPrivate = value;
    if (_isPrivate) {
      _duplicateDebounce?.cancel();
      _nearbyDuplicates = const <NearbyDuplicate>[];
      _isCheckingDuplicates = false;
    } else {
      scheduleDuplicateCheck();
    }
    notifyListeners();
  }

  void scheduleDuplicateCheck({Duration delay = const Duration(milliseconds: 450)}) {
    _duplicateDebounce?.cancel();
    if (_isPrivate) {
      _nearbyDuplicates = const <NearbyDuplicate>[];
      _isCheckingDuplicates = false;
      _notifySafe();
      return;
    }

    if (delay == Duration.zero) {
      unawaited(runDuplicateCheckNow());
      return;
    }

    _duplicateDebounce = Timer(delay, () {
      unawaited(runDuplicateCheckNow());
    });
  }

  Future<void> runDuplicateCheckNow() async {
    if (_isPrivate || _isDisposed) {
      return;
    }
    final seq = ++_duplicateSeq;
    _isCheckingDuplicates = true;
    _notifySafe();

    try {
      final found = await _pointRepository.checkNearbyDuplicate(
        lng: _coordinates.longitude,
        lat: _coordinates.latitude,
        category: _category,
      );
      if (_isDisposed || seq != _duplicateSeq) {
        return;
      }
      _nearbyDuplicates = found;
    } finally {
      if (!_isDisposed && seq == _duplicateSeq) {
        _isCheckingDuplicates = false;
        _notifySafe();
      }
    }
  }

  Future<LocationResult> snapToUserGps() async {
    _isLocating = true;
    _notifySafe();

    try {
      final result = await _locationService.getCurrentPosition();
      if (!_isDisposed && result.isSuccess && result.coordinates != null) {
        _coordinates = result.coordinates!;
        scheduleDuplicateCheck();
      }
      return result;
    } finally {
      _isLocating = false;
      _notifySafe();
    }
  }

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

  void setPpmText(String value) {
    _ppmText = value;
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  void setPhText(String value) {
    _phText = value;
    if (_errorMessage != null) {
      _errorMessage = null;
      notifyListeners();
    }
  }

  void toggleTasteTag(String tag) {
    if (_tasteTags.contains(tag)) {
      _tasteTags.remove(tag);
    } else if (_tasteTags.length < 10) {
      _tasteTags.add(tag);
    }
    notifyListeners();
  }

  void setMeasurementNotes(String value) {
    _measurementNotes = value;
  }

  void setIncludeTeaReview(bool value) {
    _includeTeaReview = value;
    notifyListeners();
  }

  void setTeaCategory(TeaCategory value) {
    _teaCategory = value;
    notifyListeners();
  }

  void setTeaName(String value) {
    _teaName = value;
  }

  void setTeaRating(TeaRating value) {
    _teaRating = value;
    notifyListeners();
  }

  void setTeaReviewNotes(String value) {
    _teaReviewNotes = value;
  }

  Future<String?> pickAndUploadPhoto({
    required ImageSource source,
    required String? accessToken,
  }) async {
    final remaining = maxPhotos - _photos.length;
    if (remaining <= 0) {
      return 'Можно прикрепить не более $maxPhotos фотографий.';
    }
    _isUploadingPhoto = true;
    _uploadProgressText = 'Загрузка...';
    _errorMessage = null;
    _notifySafe();

    try {
      if (source == ImageSource.gallery && remaining > 1) {
        final batch = await _photoUploadService.pickMultipleFromGalleryAndUpload(
          maxCount: remaining,
          accessToken: accessToken,
          onProgress: (current, total) {
            _uploadProgressText =
                total > 1 ? 'Фото $current из $total...' : 'Загрузка...';
            _notifySafe();
          },
        );
        if (!_isDisposed && batch.uploaded.isNotEmpty) {
          _photos.addAll(batch.uploaded.take(remaining));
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
        _photos.add(uploaded);
      }
      return null;
    } on PhotoUploadException catch (error) {
      _errorMessage = error.message;
      return error.message;
    } finally {
      _isUploadingPhoto = false;
      _uploadProgressText = null;
      _notifySafe();
    }
  }

  void removePhotoAt(int index) {
    if (index < 0 || index >= _photos.length) {
      return;
    }
    _photos.removeAt(index);
    notifyListeners();
  }

  /// Validates Step 2 form fields and returns a user-friendly Russian error or `null`.
  String? validateForm() {
    final trimmedTitle = _title.trim();
    if (trimmedTitle.length < 3 || trimmedTitle.length > 120) {
      return 'Введите название точки (от 3 до 120 символов).';
    }
    if (_coordinates.latitude == 0 && _coordinates.longitude == 0) {
      return 'Укажите точку на карте.';
    }
    if (_category == PointCategory.spring) {
      if (_ppmText.trim().isNotEmpty) {
        final parsedPpm = int.tryParse(_ppmText.trim());
        if (parsedPpm == null || parsedPpm < 0 || parsedPpm > 2000) {
          return 'PPM должен быть целым числом от 0 до 2000.';
        }
      }
      if (_phText.trim().isNotEmpty) {
        final normalizedPh = _phText.trim().replaceAll(',', '.');
        final parsedPh = double.tryParse(normalizedPh);
        if (parsedPh == null || parsedPh < 4.0 || parsedPh > 10.0) {
          return 'pH должен быть числом от 4.0 до 10.0.';
        }
      }
    }
    return null;
  }

  /// Submits the point atomically via `create_spot_or_spring` and returns its UUID.
  Future<String?> submit() async {
    final validation = validateForm();
    if (validation != null) {
      _errorMessage = validation;
      notifyListeners();
      return null;
    }

    _isSubmitting = true;
    _errorMessage = null;
    _notifySafe();

    try {
      final parsedPpm = _ppmText.trim().isEmpty
          ? null
          : int.tryParse(_ppmText.trim());
      final parsedPh = _phText.trim().isEmpty
          ? null
          : double.tryParse(_phText.trim().replaceAll(',', '.'));

      final request = CreatePointRequest(
        category: _category,
        title: _title.trim(),
        lng: _coordinates.longitude,
        lat: _coordinates.latitude,
        clientUuid: _clientUuid,
        isPrivate: _isPrivate,
        description: _description,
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
        ppm: _category == PointCategory.spring ? parsedPpm : null,
        ph: _category == PointCategory.spring ? parsedPh : null,
        tasteTags: _category == PointCategory.spring
            ? _tasteTags.toList(growable: false)
            : const <String>[],
        measurementNotes:
            _category == PointCategory.spring ? _measurementNotes : null,
        teaCategory: _category == PointCategory.spring && _includeTeaReview
            ? _teaCategory
            : null,
        teaName: _category == PointCategory.spring && _includeTeaReview
            ? _teaName
            : null,
        teaRating: _category == PointCategory.spring && _includeTeaReview
            ? _teaRating
            : null,
        teaReviewNotes: _category == PointCategory.spring && _includeTeaReview
            ? _teaReviewNotes
            : null,
        photos: List<UploadedPhoto>.unmodifiable(_photos),
      );

      return await _pointRepository.createSpotOrSpring(request);
    } on PointServiceException catch (error) {
      _errorMessage = error.message;
      return null;
    } catch (_) {
      _errorMessage = 'Не удалось сохранить точку. Проверьте связь и попробуйте снова.';
      return null;
    } finally {
      _isSubmitting = false;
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
    _duplicateDebounce?.cancel();
    super.dispose();
  }
}
