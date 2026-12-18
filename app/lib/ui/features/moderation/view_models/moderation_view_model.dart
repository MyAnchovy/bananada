import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/data/services/telegram_notify_service.dart';
import 'package:bananada/domain/models/moderation_models.dart';
import 'package:flutter/foundation.dart';

/// Presentation state and moderation actions for the in-app S12 queue screen.
class ModerationViewModel extends ChangeNotifier {
  ModerationViewModel({
    required this._pointRepository,
    required this._telegramNotifyService,
  });

  final PointRepository _pointRepository;
  final TelegramNotifyService _telegramNotifyService;

  ModerationQueue _queue = const ModerationQueue();
  bool _isLoading = false;
  bool _isMutating = false;
  String? _errorMessage;
  final Map<String, String> _signedSecretUrls = <String, String>{};
  final Set<String> _loadingSecretPhotoIds = <String>{};
  bool _isDisposed = false;

  ModerationQueue get queue => _queue;
  bool get isLoading => _isLoading;
  bool get isMutating => _isMutating;
  String? get errorMessage => _errorMessage;

  String? signedSecretUrlFor(String pointId) => _signedSecretUrls[pointId];
  bool isLoadingSecretPhoto(String pointId) =>
      _loadingSecretPhotoIds.contains(pointId);

  Future<void> loadQueue() async {
    _isLoading = true;
    _errorMessage = null;
    _notifySafe();

    try {
      final fetched = await _pointRepository.fetchModerationQueue();
      if (!_isDisposed) {
        _queue = fetched;
      }
    } on PointServiceException catch (error) {
      _errorMessage = error.message;
    } catch (_) {
      _errorMessage = 'Не удалось загрузить очередь модерации.';
    } finally {
      _isLoading = false;
      _notifySafe();
    }
  }

  Future<String?> loadSecretPhoto({
    required String pointId,
    required String? accessToken,
  }) async {
    _loadingSecretPhotoIds.add(pointId);
    _notifySafe();

    try {
      final url = await _telegramNotifyService.fetchModeratorSecretPhotoUrl(
        pointId: pointId,
        accessToken: accessToken,
      );
      if (!_isDisposed && url != null) {
        _signedSecretUrls[pointId] = url;
      }
      return url == null ? 'Не удалось получить фото контейнера.' : null;
    } finally {
      _loadingSecretPhotoIds.remove(pointId);
      _notifySafe();
    }
  }

  Future<String?> moderateCache({
    required String cacheId,
    required bool approve,
    required String? accessToken,
  }) async {
    _isMutating = true;
    _notifySafe();

    try {
      await _pointRepository.moderateTeaCache(
        cacheId: cacheId,
        approve: approve,
      );
      await _telegramNotifyService.notifyCacheModerated(
        pointId: cacheId,
        accessToken: accessToken,
      );
      await loadQueue();
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось сохранить решение модератора.';
    } finally {
      _isMutating = false;
      _notifySafe();
    }
  }

  Future<String?> banAuthorAndRejectCache({
    required String cacheId,
    required String authorId,
  }) async {
    _isMutating = true;
    _notifySafe();

    try {
      await _pointRepository.banUser(
        userId: authorId,
        reason: 'Заблокирован при проверке чайного тайника',
      );
      await _pointRepository.moderateTeaCache(
        cacheId: cacheId,
        approve: false,
      );
      await loadQueue();
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось заблокировать автора.';
    } finally {
      _isMutating = false;
      _notifySafe();
    }
  }

  Future<String?> resolveReport({
    required String reportId,
    required String action,
  }) async {
    _isMutating = true;
    _notifySafe();

    try {
      await _pointRepository.resolveReport(reportId: reportId, action: action);
      await loadQueue();
      return null;
    } on PointServiceException catch (error) {
      return error.message;
    } catch (_) {
      return 'Не удалось обработать жалобу.';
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
