import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/data/services/telegram_notify_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/offline_models.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:bananada/ui/core/widgets/auth_email_otp_sheet.dart';
import 'package:bananada/ui/core/widgets/navigator_chooser_sheet.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:bananada/ui/features/map/widgets/emergency_cache_alert_dialog.dart';
import 'package:bananada/ui/features/point_detail/view_models/point_detail_view_model.dart';
import 'package:bananada/ui/features/point_detail/widgets/add_checkin_sheet.dart';
import 'package:bananada/ui/features/point_detail/widgets/add_measurement_sheet.dart';
import 'package:bananada/ui/features/point_detail/widgets/add_tea_review_sheet.dart';
import 'package:bananada/ui/features/point_detail/widgets/cache_detail_section.dart';
import 'package:bananada/ui/features/point_detail/widgets/comments_section.dart';
import 'package:bananada/ui/features/point_detail/widgets/log_cache_find_sheet.dart';
import 'package:bananada/ui/features/point_detail/widgets/photo_gallery_section.dart';
import 'package:bananada/ui/features/point_detail/widgets/spot_checkins_section.dart';
import 'package:bananada/ui/features/point_detail/widgets/spring_water_passport_section.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

/// Full scrollable detail screen (`/point/:id`) for spots, springs, and caches.
class PointDetailScreen extends StatefulWidget {
  const PointDetailScreen({
    required this.pointId,
    required this.mapViewModel,
    required this.authViewModel,
    required this.pointRepository,
    required this.photoUploadService,
    this.telegramNotifyService,
    this.initialPoint,
    super.key,
  });

  final String pointId;
  final MapPoint? initialPoint;
  final MapViewModel mapViewModel;
  final AuthViewModel authViewModel;
  final PointRepository pointRepository;
  final PhotoUploadService photoUploadService;
  final TelegramNotifyService? telegramNotifyService;

  @override
  State<PointDetailScreen> createState() => _PointDetailScreenState();
}

class _PointDetailScreenState extends State<PointDetailScreen> {
  late final PointDetailViewModel _viewModel;

  @override
  void initState() {
    super.initState();
    _viewModel = PointDetailViewModel(
      pointId: widget.pointId,
      pointRepository: widget.pointRepository,
      photoUploadService: widget.photoUploadService,
      initialPoint: widget.initialPoint,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _viewModel.loadDetail();
      }
    });
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  void _showSnack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _confirmDeleteDialog(String title, String body) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(body)),
        actions: <Widget>[
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textSecondary,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.dangerDark,
            ),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _handleAddPhoto(ImageSource source) async {
    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите по Email, чтобы прикреплять фотографии к точкам.',
    );
    if (!authed || !mounted) {
      return;
    }
    final outcome = await _viewModel.uploadAndAttachPhoto(
      source: source,
      accessToken: widget.authViewModel.accessToken,
    );
    if (outcome.addedCount > 0) {
      final updated = _viewModel.detail?.point;
      if (updated != null && !updated.isDemo) {
        widget.mapViewModel.insertOrUpdateLocalPoint(updated);
      }
    }
    if (outcome.error != null) {
      _showSnack(outcome.error!);
    } else if (outcome.addedCount == 1) {
      _showSnack('Фотография добавлена.');
    } else if (outcome.addedCount > 1) {
      _showSnack('Добавлено фотографий: ${outcome.addedCount}.');
    }
  }

  Future<void> _handleEditPoint(PointDetail detail) async {
    final changed = await context.push<bool>(
      '/point/${detail.point.id}/edit',
      extra: detail,
    );
    if (changed == true && mounted) {
      await _viewModel.loadDetail();
      final updated = _viewModel.detail?.point;
      if (updated != null && !updated.isDemo) {
        widget.mapViewModel.insertOrUpdateLocalPoint(updated);
        widget.mapViewModel.loadMyPrivatePoints(widget.pointRepository);
      }
    }
  }

  Future<void> _handleAddCheckin() async {
    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите по Email, чтобы оставить отметку о чаепитии.',
    );
    if (!authed || !mounted) {
      return;
    }

    final draft = await AddCheckinSheet.show(
      context,
      photoUploadService: widget.photoUploadService,
      accessToken: widget.authViewModel.accessToken,
    );
    if (draft == null || !mounted) {
      return;
    }

    final err = await _viewModel.addCheckin(
      teaName: draft.teaName,
      notes: draft.notes,
      photo: draft.photo,
    );
    if (err != null) {
      _showSnack(err);
    } else {
      _showSnack('Отметка о чаепитии добавлена.');
    }
  }

  Future<void> _handleAddMeasurement() async {
    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите по Email, чтобы добавить замер воды.',
    );
    if (!authed || !mounted) {
      return;
    }

    final draft = await AddMeasurementSheet.show(context);
    if (draft == null || !mounted) {
      return;
    }

    final outcome = await _viewModel.addMeasurement(
      ppm: draft.ppm,
      ph: draft.ph,
      tasteTags: draft.tasteTags,
      notes: draft.notes,
    );
    if (outcome.error != null) {
      _showOutboxFallbackSnack(
        errorMessage: outcome.error!,
        draftType: OutboxDraftType.measurement,
        payload: <String, dynamic>{
          'ppm': draft.ppm,
          'ph': draft.ph,
          'taste_tags': draft.tasteTags,
          'notes': draft.notes,
        },
      );
    } else {
      final updated = _viewModel.detail?.point;
      if (updated != null && !updated.isDemo) {
        widget.mapViewModel.insertOrUpdateLocalPoint(updated);
      }
      if (outcome.result?.isOutlier == true) {
        _showSnack(
          'Замер сохранён и помечен как аномальный (сильно отличается от медианы).',
        );
      } else {
        _showSnack('Замер воды сохранён.');
      }
    }
  }

  Future<void> _handleAddTeaReview() async {
    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите по Email, чтобы оставить отзыв о чае.',
    );
    if (!authed || !mounted) {
      return;
    }

    final draft = await AddTeaReviewSheet.show(context);
    if (draft == null || !mounted) {
      return;
    }

    final err = await _viewModel.addTeaReview(
      teaCategory: draft.teaCategory,
      rating: draft.rating,
      teaName: draft.teaName,
      notes: draft.notes,
    );
    if (err != null) {
      _showOutboxFallbackSnack(
        errorMessage: err,
        draftType: OutboxDraftType.teaReview,
        payload: <String, dynamic>{
          'tea_category': draft.teaCategory.apiValue,
          'rating': draft.rating.apiValue,
          'tea_name': draft.teaName,
          'notes': draft.notes,
        },
      );
    } else {
      _showSnack('Отзыв о чае сохранён.');
    }
  }

  Future<bool> _handleAddComment(String body) async {
    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите, чтобы писать комментарии.',
    );
    if (!authed || !mounted) {
      return false;
    }

    final err = await _viewModel.addComment(body);
    if (err != null) {
      _showOutboxFallbackSnack(
        errorMessage: err,
        draftType: OutboxDraftType.comment,
        payload: <String, dynamic>{'body': body.trim()},
      );
      return false;
    }
    return true;
  }

  void _showOutboxFallbackSnack({
    required String errorMessage,
    required OutboxDraftType draftType,
    required Map<String, dynamic> payload,
  }) {
    if (!mounted) return;
    final point = _viewModel.detail?.point ?? widget.initialPoint;
    if (point == null || point.isDemo) {
      _showSnack(errorMessage);
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 6),
          content: Text(errorMessage),
          action: SnackBarAction(
            label: 'В черновики',
            onPressed: () {
              widget.mapViewModel.queueOutboxDraft(
                OutboxDraft(
                  clientUuid: const Uuid().v4(),
                  pointId: point.id,
                  pointTitle: point.title,
                  draftType: draftType,
                  payload: payload,
                  createdAt: DateTime.now().toUtc(),
                ),
              );
              _showSnack('Сохранено в разделе «Офлайн», вкладка «Черновики».');
            },
          ),
        ),
      );
  }

  Future<void> _sharePoint(PointDetail detail) async {
    final p = detail.point;
    final lines = <String>[
      '${p.category.label}: ${p.title}',
    ];
    if (p.isVerifiedBy8Cha) {
      lines.add('Одобрено Восьмой\u00A0чашей');
    }
    if (p.category == PointCategory.spring) {
      final ppm = detail.springDetails?.latestPpm ?? p.latestPpm;
      final ph = detail.springDetails?.latestPh ?? p.latestPh;
      final waterParts = <String>[];
      if (ppm != null) waterParts.add('PPM $ppm');
      if (ph != null) waterParts.add('pH ${ph.toStringAsFixed(1)}');
      if (waterParts.isNotEmpty) {
        lines.add('Вода: ${waterParts.join(', ')}');
      }
    }
    if (p.category == PointCategory.cache && detail.teaCache != null) {
      final tc = detail.teaCache!;
      lines.add('Формат: ${tc.cacheFormat?.label ?? 'Чайный тайник'}');
      if (tc.radiusMeters > 0) {
        lines.add('Зона поиска: радиус ${tc.radiusMeters} м');
      }
    }
    final latStr = p.lat.toStringAsFixed(5);
    final lngStr = p.lng.toStringAsFixed(5);
    lines.add('Координаты: $latStr, $lngStr');
    lines.add('Яндекс Карты: https://yandex.ru/maps/?pt=$lngStr,$latStr&z=16&l=map');
    lines.add('Найдено в «Бананаде» (Восьмая\u00A0чаша): https://t.me/eighthbowltea');

    await SharePlus.instance.share(
      ShareParams(text: lines.join('\n')),
    );
  }

  Future<void> _handleToggleConfirm(PointDetail detail) async {
    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите, чтобы подтвердить актуальность точки.',
    );
    if (!authed || !mounted) return;

    final wasConfirmed = detail.isConfirmedByMe;
    final err = await _viewModel.toggleConfirmPoint(wasConfirmed);
    if (err != null) {
      _showSnack(err);
    } else {
      _showSnack(
        wasConfirmed
            ? 'Подтверждение снято.'
            : 'Спасибо! Вы подтвердили, что точка актуальна.',
      );
    }
  }

  Future<void> _handleReportPoint(PointDetail detail) async {
    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите, чтобы отправить жалобу модераторам.',
    );
    if (!authed || !mounted) return;

    final reasons = const <String>[
      'Точки не существует / пересохла',
      'Неверные координаты',
      'Спам или реклама',
      'Опасное или закрытое место',
    ];
    String selectedReason = reasons.first;
    final detailsCtrl = TextEditingController();

    final submitted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setLocalState) => AlertDialog(
          title: const Text('Пожаловаться на точку'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                RadioGroup<String>(
                  groupValue: selectedReason,
                  onChanged: (value) {
                    if (value != null) {
                      setLocalState(() => selectedReason = value);
                    }
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      for (final reason in reasons)
                        RadioListTile<String>(
                          value: reason,
                          contentPadding: EdgeInsets.zero,
                          visualDensity: VisualDensity.standard,
                          title: Text(
                            reason,
                            style: Theme.of(dialogContext)
                                .textTheme
                                .bodyMedium
                                ?.copyWith(color: AppColors.textPrimary),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: detailsCtrl,
                  maxLines: 3,
                  maxLength: 400,
                  decoration: const InputDecoration(
                    labelText: 'Подробности (необязательно)',
                    hintText: 'Что именно не так на месте...',
                  ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: AppColors.textSecondary,
              ),
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Отмена'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.dangerDark,
              ),
              child: const Text('Отправить'),
            ),
          ],
        ),
      ),
    );

    final details = detailsCtrl.text.trim();
    detailsCtrl.dispose();
    if (submitted != true || !mounted) return;

    final err = await _viewModel.reportPoint(
      reason: selectedReason,
      details: details.isEmpty ? null : details,
    );
    if (err != null) {
      _showSnack(err);
    } else {
      _showSnack('Жалоба отправлена в очередь модерации.');
    }
  }

  Future<void> _handlePromoteAuthor(
    PointDetail detail,
    TrustLevel targetLevel,
  ) async {
    final authorId = detail.authorId;
    if (authorId == null) return;
    final err = await _viewModel.promoteAuthorTrust(
      authorId: authorId,
      newLevel: targetLevel,
    );
    if (err != null) {
      _showSnack(err);
    } else {
      _showSnack(
        'Уровень автора обновлён: ${targetLevel.label}.',
      );
    }
  }

  Future<void> _handleDeleteOwnPoint(MapPoint point) async {
    final confirmed = await _confirmDeleteDialog(
      'Удалить точку?',
      'Точка «${point.title}» будет скрыта с карты.',
    );
    if (!confirmed || !mounted) {
      return;
    }

    final err = await _viewModel.deleteOwnRecord(
      table: 'points',
      id: point.id,
    );
    if (err != null) {
      _showSnack(err);
      return;
    }

    widget.mapViewModel.removeLocalPoint(point.id);
    widget.mapViewModel.loadMyPrivatePoints(widget.pointRepository);
    _showSnack('Точка удалена.');
    if (mounted) {
      context.pop();
    }
  }

  Future<void> _handleDeleteSubRecord({
    required String table,
    required String id,
    required String label,
  }) async {
    final confirmed = await _confirmDeleteDialog(
      'Удалить $label?',
      'Запись будет скрыта из карточки точки.',
    );
    if (!confirmed || !mounted) {
      return;
    }

    final err = await _viewModel.deleteOwnRecord(table: table, id: id);
    if (err != null) {
      _showSnack(err);
    } else {
      final updated = _viewModel.detail?.point;
      if (updated != null && !updated.isDemo) {
        widget.mapViewModel.insertOrUpdateLocalPoint(updated);
      }
      _showSnack('Запись удалена.');
    }
  }

  Future<void> _handleLogCacheFind(PointDetail detail) async {
    final authed = await AuthEmailOtpSheet.ensureAuthenticated(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите, чтобы оставить отметку о поиске тайника.',
    );
    if (!authed || !mounted) {
      return;
    }

    final draft = await LogCacheFindSheet.show(
      context,
      cacheMode: detail.teaCache?.cacheMode ??
          detail.point.cacheMode ??
          CacheMode.exchange,
      photoUploadService: widget.photoUploadService,
      accessToken: widget.authViewModel.accessToken,
    );
    if (draft == null || !mounted) {
      return;
    }

    final outcome = await _viewModel.addCacheFind(
      actionType: draft.actionType,
      note: draft.note,
      photo: draft.photo,
    );
    if (outcome.error != null) {
      _showSnack(outcome.error!);
      return;
    }

    if (outcome.findId != null && outcome.findId!.isNotEmpty) {
      final tg = widget.telegramNotifyService ?? DefaultTelegramNotifyService();
      await tg.notifyCacheFound(
        findId: outcome.findId!,
        accessToken: widget.authViewModel.accessToken,
      );
    }

    final updated = _viewModel.detail?.point;
    if (updated != null && !updated.isDemo) {
      widget.mapViewModel.insertOrUpdateLocalPoint(updated);
    }
    _showSnack('Отметка о поиске сохранена!');
  }

  Future<void> _handleToggle8ChaVerified(bool verified) async {
    final err = await _viewModel.toggle8ChaVerified(verified);
    if (!mounted) return;
    if (err != null) {
      _showSnack(err);
      return;
    }
    final updated = _viewModel.detail?.point;
    if (updated != null && !updated.isDemo) {
      widget.mapViewModel.insertOrUpdateLocalPoint(updated);
    }
    _showSnack(
      verified
          ? 'Выдан статус «Одобрено Восьмой\u00A0чашей»!'
          : 'Статус «Одобрено Восьмой\u00A0чашей» снят.',
    );
  }

  Future<void> _copyCoords(MapPoint point) async {
    final formatted =
        '${point.lat.toStringAsFixed(5)}, ${point.lng.toStringAsFixed(5)}';
    await Clipboard.setData(ClipboardData(text: formatted));
    _showSnack('Координаты скопированы: $formatted');
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        _viewModel,
        widget.mapViewModel,
        widget.authViewModel,
      ]),
      builder: (context, _) {
        final detail = _viewModel.detail;
        final point = detail?.point ?? widget.initialPoint;
        final trust = widget.authViewModel.profile?.trustLevel;
        final isModerator =
            trust == TrustLevel.keeper || trust == TrustLevel.admin;
        final isAdmin = trust == TrustLevel.admin;
        final canEditPoint = detail != null &&
            !detail.point.isDemo &&
            (detail.point.category == PointCategory.spot ||
                detail.point.category == PointCategory.spring) &&
            (detail.isMine || (isModerator && !detail.point.isPrivate));
        final canDeletePoint = detail != null &&
            !detail.point.isDemo &&
            ((detail.isMine && !detail.point.isVerifiedBy8Cha) ||
                (isModerator && !detail.point.isPrivate));

        return Scaffold(
          appBar: AppBar(
            title: Text(point?.category.label ?? 'Карточка точки'),
            actions: <Widget>[
              if (detail != null && !detail.point.isPrivate)
                IconButton(
                  onPressed: () => _sharePoint(detail),
                  tooltip: 'Поделиться точкой',
                  icon: const Icon(Icons.share_outlined),
                ),
              if (canEditPoint)
                IconButton(
                  onPressed: _viewModel.isMutating
                      ? null
                      : () => _handleEditPoint(detail),
                  tooltip: 'Редактировать точку',
                  icon: const Icon(Icons.edit_outlined),
                ),
              if (canDeletePoint && !canEditPoint)
                IconButton(
                  onPressed: _viewModel.isMutating
                      ? null
                      : () => _handleDeleteOwnPoint(detail.point),
                  tooltip: detail.isMine
                      ? 'Удалить свою точку'
                      : 'Удалить точку',
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: _viewModel.isMutating ? null : AppColors.dangerDark,
                  ),
                ),
            ],
          ),
          body: _buildBody(
            context,
            detail,
            isModerator: isModerator,
            isAdmin: isAdmin,
            showBottomDelete: canDeletePoint && canEditPoint,
          ),
        );
      },
    );
  }

  Widget _buildBody(
    BuildContext context,
    PointDetail? detail, {
    required bool isModerator,
    required bool isAdmin,
    bool showBottomDelete = false,
  }) {
    final textTheme = Theme.of(context).textTheme;

    if (_viewModel.isLoading && detail == null) {
      return const Center(
        child: CircularProgressIndicator(
          color: AppColors.spotPrimary,
          semanticsLabel: 'Загрузка карточки точки',
        ),
      );
    }

    if (detail == null) {
      return Center(
        child: Padding(
          padding: AppSpacing.dialogPadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(
                Icons.explore_off_rounded,
                size: 48,
                color: AppColors.textMuted,
              ),
              const SizedBox(height: AppSpacing.sm),
              Text(
                _viewModel.errorMessage ?? 'Не удалось открыть точку.',
                textAlign: TextAlign.center,
                style: textTheme.titleMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton(
                onPressed: _viewModel.loadDetail,
                child: const Text('Повторить'),
              ),
            ],
          ),
        ),
      );
    }

    final point = detail.point;
    final isSavedOffline = widget.mapViewModel.isSavedOffline(point.id);
    final accent = switch (point.category) {
      PointCategory.spot => AppColors.spotPrimary,
      PointCategory.spring => AppColors.springPrimary,
      PointCategory.cache => AppColors.cachePrimary,
      PointCategory.teahouse => AppColors.eighthCupText,
    };

    return RefreshIndicator(
      onRefresh: _viewModel.loadDetail,
      child: ListView(
        padding: AppSpacing.screenListPadding,
        children: <Widget>[
          // Gallery
          PhotoGallerySection(
            photos: detail.photos,
            isUploading: _viewModel.isUploadingPhoto,
            uploadProgressText: _viewModel.uploadProgressText,
            isDemoPoint: point.isDemo,
            isModerator: isModerator,
            onPickSource: _handleAddPhoto,
            onDeleteOwnPhoto: (photo) => _handleDeleteSubRecord(
              table: 'point_photos',
              id: photo.id,
              label: 'фотографию',
            ),
          ),
          const SizedBox(height: AppSpacing.md),

          // Badges & Title
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: <Widget>[
              if (point.isVerifiedBy8Cha)
                const _DetailBadge(
                  icon: Icons.verified_rounded,
                  label: 'Одобрено Восьмой\u00A0чашей',
                  background: AppColors.eighthCupSoft,
                  foreground: AppColors.eighthCupText,
                ),
              if (point.isPrivate)
                const _DetailBadge(
                  icon: Icons.lock_outline_rounded,
                  label: 'Личная точка',
                  background: AppColors.privateSoft,
                  foreground: AppColors.privatePrimary,
                ),
              if (point.isOsmRaw)
                const _DetailBadge(
                  icon: Icons.public_rounded,
                  label: 'OSM без замеров',
                  background: AppColors.surfaceSecondary,
                  foreground: AppColors.textSecondary,
                ),
              if (point.isDemo)
                const _DetailBadge(
                  icon: Icons.visibility_outlined,
                  label: 'Демо-превью',
                  background: AppColors.surfaceSecondary,
                  foreground: AppColors.textMuted,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Semantics(
            header: true,
            child: Text(point.title, style: textTheme.headlineMedium),
          ),
          if (detail.authorName != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'Автор: ${detail.authorName}',
              style: textTheme.bodySmall,
            ),
          ],
          if (point.description != null &&
              point.description!.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.sm),
            Text(
              point.description!,
              style: textTheme.bodyLarge?.copyWith(height: 1.5),
            ),
          ],
          const SizedBox(height: AppSpacing.md),

          // Coordinates copy chip
          Builder(
            builder: (context) {
              final isLargeText =
                  MediaQuery.textScalerOf(context).scale(14) > 18;
              final formattedCoords =
                  '${point.lat.toStringAsFixed(5)}, ${point.lng.toStringAsFixed(5)}';
              return Semantics(
                container: true,
                button: true,
                label: 'Скопировать координаты $formattedCoords',
                child: Material(
                  color: AppColors.surfacePrimary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    side: const BorderSide(color: AppColors.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _copyCoords(point),
                    child: ExcludeSemantics(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.sm,
                          ),
                          child: isLargeText
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Row(
                                      children: <Widget>[
                                        const Icon(
                                          Icons.pin_drop_outlined,
                                          size: 20,
                                          color: AppColors.textSecondary,
                                        ),
                                        const SizedBox(width: AppSpacing.xs),
                                        Expanded(
                                          child: Text(
                                            formattedCoords,
                                            style: AppTypography.tabularLabel(
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: AppSpacing.xxs),
                                    Text(
                                      'Скопировать',
                                      style: textTheme.labelMedium
                                          ?.copyWith(color: accent),
                                    ),
                                  ],
                                )
                              : Row(
                                  children: <Widget>[
                                    const Icon(
                                      Icons.pin_drop_outlined,
                                      size: 20,
                                      color: AppColors.textSecondary,
                                    ),
                                    const SizedBox(width: AppSpacing.xs),
                                    Expanded(
                                      child: Text(
                                        formattedCoords,
                                        style: AppTypography.tabularLabel(
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: AppSpacing.xs),
                                    Text(
                                      'Скопировать',
                                      style: textTheme.labelMedium
                                          ?.copyWith(color: accent),
                                    ),
                                  ],
                                ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: AppSpacing.sm),

          // Action buttons: Route (S07 chooser) + Offline toggle
          Builder(
            builder: (context) {
              final isLargeText =
                  MediaQuery.textScalerOf(context).scale(14) > 18;
              final routeBtn = FilledButton.icon(
                onPressed: () => NavigatorChooserSheet.show(
                  context,
                  title: point.title,
                  lat: point.lat,
                  lng: point.lng,
                ),
                style: FilledButton.styleFrom(backgroundColor: accent),
                icon: const Icon(Icons.directions_rounded, size: 20),
                label: const Text('Маршрут'),
              );
              final offlineBtn = Semantics(
                toggled: isSavedOffline,
                child: OutlinedButton.icon(
                  onPressed: () {
                    final res = widget.mapViewModel.toggleOfflineSave(
                      point,
                      pointRepository: widget.pointRepository,
                    );
                    if (res == true) {
                      _showSnack(
                        'Сохраняем карточку и микро-карту 2×2\u00A0км в «Офлайн»...',
                      );
                    } else if (res == false) {
                      _showSnack('Карточка убрана из «Офлайн».');
                    } else {
                      _showSnack(
                        'Достигнут лимит офлайн-карточек (${widget.mapViewModel.offlineLimit}).',
                      );
                    }
                  },
                  icon: Icon(
                    isSavedOffline
                        ? Icons.offline_pin_rounded
                        : Icons.download_for_offline_outlined,
                    size: 20,
                    color: isSavedOffline
                        ? AppColors.success
                        : AppColors.textPrimary,
                  ),
                  label: Text(isSavedOffline ? 'В офлайне' : 'Офлайн'),
                ),
              );

              if (isLargeText) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    routeBtn,
                    const SizedBox(height: AppSpacing.xs),
                    offlineBtn,
                    if (isSavedOffline) ...<Widget>[
                      const SizedBox(height: AppSpacing.xs),
                      OutlinedButton.icon(
                        onPressed: () => context.push('/compass', extra: point),
                        icon: const Icon(Icons.explore_rounded, size: 20),
                        label: const Text('GPS\u2011компас 2×2\u00A0км'),
                      ),
                    ],
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Expanded(child: routeBtn),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(child: offlineBtn),
                    ],
                  ),
                  if (isSavedOffline) ...<Widget>[
                    const SizedBox(height: AppSpacing.xs),
                    OutlinedButton.icon(
                      onPressed: () => context.push('/compass', extra: point),
                      icon: const Icon(Icons.explore_rounded, size: 20),
                      label: const Text('Открыть офлайн GPS\u2011компас 2×2\u00A0км'),
                    ),
                  ],
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.md),

          // Admin-only exclusive «Одобрено Восьмой чашей» editorial toggle
          if (isAdmin && !point.isDemo && !point.isPrivate) ...<Widget>[
            Card(
              color: AppColors.eighthCupSoft.withValues(alpha: 0.7),
              child: SwitchListTile(
                value: point.isVerifiedBy8Cha,
                onChanged: _viewModel.isMutating
                    ? null
                    : _handleToggle8ChaVerified,
                activeThumbColor: AppColors.surfacePrimary,
                activeTrackColor: AppColors.eighthCupText,
                secondary: const Icon(
                  Icons.verified_rounded,
                  color: AppColors.eighthCupText,
                ),
                title: Text(
                  'Одобрено Восьмой\u00A0чашей',
                  style: textTheme.titleSmall?.copyWith(
                    color: AppColors.eighthCupText,
                  ),
                ),
                subtitle: Text(
                  'Выделяет точку золотой рамкой и значком «8» на карте.',
                  style: textTheme.bodySmall,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],

          // Community confirmation, trust promotion & report bar (public live points)
          if (!point.isDemo && !point.isPrivate) ...<Widget>[
            Card(
              child: Padding(
                padding: AppSpacing.cardPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.how_to_reg_outlined,
                          size: 20,
                          color: AppColors.springPrimary,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              detail.confirmationsCount > 0
                                  ? 'Подтверждено сообществом: ${detail.confirmationsCount}'
                                  : 'Точка ждёт подтверждений',
                              style: textTheme.titleSmall,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (!detail.isMine) ...<Widget>[
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: <Widget>[
                          Semantics(
                            toggled: detail.isConfirmedByMe,
                            child: OutlinedButton.icon(
                              onPressed: _viewModel.isMutating
                                  ? null
                                  : () => _handleToggleConfirm(detail),
                              style: detail.isConfirmedByMe
                                  ? OutlinedButton.styleFrom(
                                      foregroundColor: AppColors.springDark,
                                      backgroundColor: AppColors.springSoft,
                                      side: const BorderSide(
                                        color: AppColors.springPrimary,
                                      ),
                                    )
                                  : null,
                              icon: Icon(
                                detail.isConfirmedByMe
                                    ? Icons.check_circle_rounded
                                    : Icons.check_circle_outline_rounded,
                                size: 18,
                              ),
                              label: Text(
                                detail.isConfirmedByMe
                                    ? 'Вы подтвердили'
                                    : 'Был здесь, актуально',
                              ),
                            ),
                          ),
                          if (isModerator &&
                              detail.authorId != null &&
                              detail.authorTrust == TrustLevel.newcomer)
                            OutlinedButton.icon(
                              onPressed: _viewModel.isMutating
                                  ? null
                                  : () => _handlePromoteAuthor(
                                        detail,
                                        TrustLevel.trusted,
                                      ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.cacheDark,
                                side: const BorderSide(
                                  color: AppColors.cachePrimary,
                                ),
                              ),
                              icon: const Icon(
                                Icons.verified_outlined,
                                size: 18,
                              ),
                              label: const Text('Сделать автора проверенным'),
                            ),
                          if (isAdmin &&
                              detail.authorId != null &&
                              detail.authorTrust == TrustLevel.trusted)
                            OutlinedButton.icon(
                              onPressed: _viewModel.isMutating
                                  ? null
                                  : () => _handlePromoteAuthor(
                                        detail,
                                        TrustLevel.keeper,
                                      ),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.eighthCupText,
                                side: const BorderSide(
                                  color: AppColors.eighthCupText,
                                ),
                              ),
                              icon: const Icon(
                                Icons.shield_outlined,
                                size: 18,
                              ),
                              label: const Text('Назначить Хранителем'),
                            ),
                          TextButton.icon(
                            onPressed: _viewModel.isMutating
                                ? null
                                : () => _handleReportPoint(detail),
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.textSecondary,
                            ),
                            icon: const Icon(Icons.flag_outlined, size: 18),
                            label: const Text('Пожаловаться'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
          ],

          // Category-specific main section
          if (point.category == PointCategory.spot ||
              point.category == PointCategory.teahouse)
            SpotCheckinsSection(
              spotDetails: detail.spotDetails,
              checkins: detail.checkins,
              isDemoPoint: point.isDemo,
              isMutating: _viewModel.isMutating,
              onAddCheckin: _handleAddCheckin,
              onDeleteCheckin: (checkin) => _handleDeleteSubRecord(
                table: 'spot_checkins',
                id: checkin.id,
                label: 'отметку чаепития',
              ),
            ),

          if (point.category == PointCategory.spring)
            SpringWaterPassportSection(
              springDetails: detail.springDetails,
              measurements: detail.measurements,
              teaReviews: detail.teaReviews,
              isDemoPoint: point.isDemo,
              isMutating: _viewModel.isMutating,
              onAddMeasurement: _handleAddMeasurement,
              onAddTeaReview: _handleAddTeaReview,
              onDeleteMeasurement: (m) => _handleDeleteSubRecord(
                table: 'spring_measurements',
                id: m.id,
                label: 'замер воды',
              ),
              onDeleteTeaReview: (r) => _handleDeleteSubRecord(
                table: 'spring_tea_reviews',
                id: r.id,
                label: 'отзыв о чае',
              ),
            ),

          if (point.category == PointCategory.cache)
            CacheDetailSection(
              point: point,
              cache: detail.teaCache,
              finds: detail.cacheFinds,
              isDemoPoint: point.isDemo,
              isMutating: _viewModel.isMutating,
              onLogFind: () => _handleLogCacheFind(detail),
              onDeleteFind: (find) => _handleDeleteSubRecord(
                table: 'cache_finds',
                id: find.id,
                label: 'отметку о поиске',
              ),
              onEmergencyReport: () async {
                final delivered = await EmergencyCacheAlertDialog.show(
                  context,
                  cachePoint: point,
                  onConfirmHide: (details) => widget.mapViewModel
                      .reportSuspiciousCache(point, details: details),
                );
                if (delivered != null && context.mounted) {
                  _showSnack(
                    delivered
                        ? 'Тайник скрыт с карты и передан модераторам.'
                        : 'Тайник скрыт на этом устройстве.',
                  );
                  context.pop();
                }
              },
            ),

          const SizedBox(height: AppSpacing.sm),

          // Comments section
          CommentsSection(
            comments: detail.comments,
            isDemoPoint: point.isDemo,
            isMutating: _viewModel.isMutating,
            onSubmitComment: _handleAddComment,
            onDeleteComment: (c) => _handleDeleteSubRecord(
              table: 'comments',
              id: c.id,
              label: 'комментарий',
            ),
          ),
          if (showBottomDelete) ...<Widget>[
            const SizedBox(height: AppSpacing.md),
            OutlinedButton.icon(
              onPressed: _viewModel.isMutating
                  ? null
                  : () => _handleDeleteOwnPoint(detail.point),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.dangerDark,
                side: const BorderSide(color: AppColors.dangerDark),
              ),
              icon: const Icon(Icons.delete_outline_rounded, size: 20),
              label: Text(
                detail.isMine ? 'Удалить свою точку' : 'Удалить точку',
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
        ],
      ),
    );
  }
}

class _DetailBadge extends StatelessWidget {
  const _DetailBadge({
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 15, color: foreground),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
