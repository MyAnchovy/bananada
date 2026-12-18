import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';

/// Presentation state and mutations for the full point detail screen.
class PointDetailViewModel extends ChangeNotifier {
  PointDetailViewModel({
    required this.pointId,
    required this._pointRepository,
    required this._photoUploadService,
    this.initialPoint,
  });

  final String pointId;
  final PointRepository _pointRepository;
  final PhotoUploadService _photoUploadService;
  final MapPoint? initialPoint;

  PointDetail? _detail;
  bool _isLoading = false;
  bool _isMutating = false;
  bool _isUploadingPhoto = false;
  String? _uploadProgressText;
  String? _errorMessage;
  bool _isDisposed = false;

  PointDetail? get detail => _detail;
  bool get isLoading => _isLoading;
  bool get isMutating => _isMutating;
  bool get isUploadingPhoto => _isUploadingPhoto;
  String? get uploadProgressText => _uploadProgressText;
  String? get errorMessage => _errorMessage;

  Future<void> loadDetail() async {
    _isLoading = true;
    _errorMessage = null;
    _notifySafe();

    try {
      final fetched = await _pointRepository.fetchPointDetail(
        pointId,
        fallbackPoint: initialPoint,
      );
      if (_isDisposed) {
        return;
      }
      _detail = fetched;
      if (fetched == null) {
        _errorMessage = 'Точка не найдена или была удалена.';
      }
    } on PointServiceException catch (error) {
      _errorMessage = error.message;
    } catch (_) {
      _errorMessage = 'Не удалось загрузить данные точки.';
    } finally {
      _isLoading = false;
      _notifySafe();
    }
  }

  Future<({int addedCount, String? error})> uploadAndAttachPhoto({
    required ImageSource source,
    required String? accessToken,
    int maxBatch = 5,
  }) async {
    _isUploadingPhoto = true;
    _uploadProgressText = 'Загрузка...';
    _notifySafe();

    try {
      final baseOrder = _detail?.photos.length ?? 0;
      if (source == ImageSource.gallery && maxBatch > 1) {
        final batch = await _photoUploadService.pickMultipleFromGalleryAndUpload(
          maxCount: maxBatch,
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
          await loadDetail();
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
      await loadDetail();
      return (addedCount: 1, error: null);
    } on PhotoUploadException catch (error) {
      return (addedCount: 0, error: error.message);
    } on PointServiceException catch (error) {
      return (addedCount: 0, error: error.message);
    } catch (_) {
      return (addedCount: 0, error: 'Не удалось добавить фотографию.');
    } finally {
      _isUploadingPhoto = false;
      _uploadProgressText = null;
      _notifySafe();
    }
  }

  Future<String?> addCheckin({
    String? teaName,
    String? notes,
    UploadedPhoto? photo,
  }) async {
    _isMutating = true;
    _notifySafe();

    try {
      await _pointRepository.createSpotCheckin(
        pointId: pointId,
        clientUuid: const Uuid().v4(),
        teaName: teaName,
        notes: notes,
        photo: photo,
      );
      await loadDetail();
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось сохранить отметку чаепития.';
    } finally {
      _isMutating = false;
      _notifySafe();
    }
  }

  Future<({MeasurementSubmissionResult? result, String? error})> addMeasurement({
    int? ppm,
    double? ph,
    List<String> tasteTags = const <String>[],
    String? notes,
  }) async {
    _isMutating = true;
    _notifySafe();

    try {
      final res = await _pointRepository.addSpringMeasurement(
        pointId: pointId,
        clientUuid: const Uuid().v4(),
        ppm: ppm,
        ph: ph,
        tasteTags: tasteTags,
        notes: notes,
      );
      await loadDetail();
      return (result: res, error: null);
    } on PointServiceException catch (error) {
      return (result: null, error: error.message);
    } catch (_) {
      return (result: null, error: 'Не удалось сохранить замер воды.');
    } finally {
      _isMutating = false;
      _notifySafe();
    }
  }

  Future<String?> addTeaReview({
    required TeaCategory teaCategory,
    required TeaRating rating,
    String? teaName,
    String? notes,
  }) async {
    _isMutating = true;
    _notifySafe();

    try {
      await _pointRepository.addSpringTeaReview(
        pointId: pointId,
        teaCategory: teaCategory,
        rating: rating,
        clientUuid: const Uuid().v4(),
        teaName: teaName,
        notes: notes,
      );
      await loadDetail();
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось сохранить отзыв о чае.';
    } finally {
      _isMutating = false;
      _notifySafe();
    }
  }

  Future<String?> addComment(String body) async {
    final trimmed = body.trim();
    if (trimmed.isEmpty) {
      return 'Введите текст комментария.';
    }

    _isMutating = true;
    _notifySafe();

    try {
      await _pointRepository.addComment(
        pointId: pointId,
        body: trimmed,
        clientUuid: const Uuid().v4(),
      );
      await loadDetail();
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось отправить комментарий.';
    } finally {
      _isMutating = false;
      _notifySafe();
    }
  }

  /// Logs a find/replenish/not_found record on a tea cache and returns its UUID.
  Future<({String? findId, String? error})> addCacheFind({
    required CacheFindAction actionType,
    String? note,
    UploadedPhoto? photo,
  }) async {
    _isMutating = true;
    _notifySafe();

    try {
      final findId = await _pointRepository.addCacheFind(
        cacheId: pointId,
        actionType: actionType,
        clientUuid: const Uuid().v4(),
        note: note,
        photo: photo,
      );
      await loadDetail();
      return (findId: findId, error: null);
    } on PointServiceException catch (error) {
      return (findId: null, error: error.message);
    } catch (_) {
      return (findId: null, error: 'Не удалось сохранить отметку о поиске.');
    } finally {
      _isMutating = false;
      _notifySafe();
    }
  }

  /// Toggles the exclusive «Одобрено Восьмой чашей» editorial badge (admin ONLY).
  Future<String?> toggle8ChaVerified(bool verified) async {
    _isMutating = true;
    _notifySafe();

    try {
      await _pointRepository.toggle8ChaVerified(
        pointId: pointId,
        verified: verified,
      );
      await loadDetail();
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось изменить статус «Одобрено Восьмой\u00A0чашей».';
    } finally {
      _isMutating = false;
      _notifySafe();
    }
  }

  /// Toggles community confirmation on a public point (`point_confirmations`).
  Future<String?> toggleConfirmPoint(bool currentlyConfirmed) async {
    _isMutating = true;
    _notifySafe();

    try {
      if (currentlyConfirmed) {
        await _pointRepository.unconfirmPoint(pointId);
      } else {
        await _pointRepository.confirmPoint(pointId);
      }
      await loadDetail();
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось обновить подтверждение точки.';
    } finally {
      _isMutating = false;
      _notifySafe();
    }
  }

  /// Submits a community report on this point (`public.reports`).
  Future<String?> reportPoint({
    required String reason,
    String? details,
  }) async {
    _isMutating = true;
    _notifySafe();

    try {
      await _pointRepository.reportPoint(
        pointId: pointId,
        reason: reason,
        details: details,
      );
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось отправить жалобу.';
    } finally {
      _isMutating = false;
      _notifySafe();
    }
  }

  /// Promotes the author of this point (Keeper/Admin only).
  Future<String?> promoteAuthorTrust({
    required String authorId,
    required TrustLevel newLevel,
  }) async {
    _isMutating = true;
    _notifySafe();

    try {
      await _pointRepository.promoteUserTrust(
        targetUserId: authorId,
        newLevel: newLevel,
      );
      await loadDetail();
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось повысить уровень автора.';
    } finally {
      _isMutating = false;
      _notifySafe();
    }
  }

  /// Soft-deletes an owned entity via `public.soft_delete_own_record(table, id)`.
  Future<String?> deleteOwnRecord({
    required String table,
    required String id,
  }) async {
    _isMutating = true;
    _notifySafe();

    try {
      await _pointRepository.softDeleteOwnRecord(table: table, id: id);
      if (table != 'points') {
        await loadDetail();
      }
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось удалить запись.';
    } finally {
      _isMutating = false;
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
