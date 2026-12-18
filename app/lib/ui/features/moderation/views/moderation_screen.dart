import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/core/utils/russian_date_format.dart';
import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/telegram_notify_service.dart';
import 'package:bananada/domain/models/moderation_models.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:bananada/ui/core/widgets/navigator_chooser_sheet.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:bananada/ui/features/moderation/view_models/moderation_view_model.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum _ModerationTab { caches, reports }

/// In-app S12 moderation screen (`/moderation`) for Keepers and Admins:
/// review pending tea caches (with private container photo & exact coordinates)
/// and resolve community / emergency safety reports.
class ModerationScreen extends StatefulWidget {
  const ModerationScreen({
    required this.mapViewModel,
    required this.authViewModel,
    required this.pointRepository,
    required this.telegramNotifyService,
    super.key,
  });

  final MapViewModel mapViewModel;
  final AuthViewModel authViewModel;
  final PointRepository pointRepository;
  final TelegramNotifyService telegramNotifyService;

  @override
  State<ModerationScreen> createState() => _ModerationScreenState();
}

class _ModerationScreenState extends State<ModerationScreen> {
  late final ModerationViewModel _viewModel;
  _ModerationTab _tab = _ModerationTab.caches;

  @override
  void initState() {
    super.initState();
    _viewModel = ModerationViewModel(
      pointRepository: widget.pointRepository,
      telegramNotifyService: widget.telegramNotifyService,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _viewModel.loadQueue();
      }
    });
  }

  @override
  void dispose() {
    _viewModel.dispose();
    super.dispose();
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<bool> _confirmDangerousAction(String title, String body) async {
    final res = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.dangerDark,
            ),
            child: const Text('Подтвердить'),
          ),
        ],
      ),
    );
    return res == true;
  }

  Future<void> _handleModerateCache(PendingCacheItem item, bool approve) async {
    final err = await _viewModel.moderateCache(
      cacheId: item.pointId,
      approve: approve,
      accessToken: widget.authViewModel.accessToken,
    );
    if (err != null) {
      _showSnack(err);
    } else {
      widget.mapViewModel.loadPoints();
      _showSnack(
        approve
            ? 'Тайник «${item.title}» одобрен и опубликован на карте!'
            : 'Тайник «${item.title}» отклонён и скрыт.',
      );
    }
  }

  Future<void> _handleBanCacheAuthor(PendingCacheItem item) async {
    if (item.authorId == null) return;
    final ok = await _confirmDangerousAction(
      'Заблокировать автора?',
      'Пользователь «${item.authorName ?? 'Участник'}» потеряет доступ к публикациям, а тайник «${item.title}» будет скрыт.',
    );
    if (!ok || !mounted) return;

    final err = await _viewModel.banAuthorAndRejectCache(
      cacheId: item.pointId,
      authorId: item.authorId!,
    );
    if (err != null) {
      _showSnack(err);
    } else {
      widget.mapViewModel.loadPoints();
      _showSnack('Автор заблокирован, тайник скрыт.');
    }
  }

  Future<void> _handleResolveReport(OpenReportItem rep, String action) async {
    if (action == 'ban_author') {
      final ok = await _confirmDangerousAction(
        'Заблокировать автора и скрыть объект?',
        'Автор объекта будет заблокирован, а объект скрыт с карты.',
      );
      if (!ok || !mounted) return;
    }

    final err = await _viewModel.resolveReport(
      reportId: rep.id,
      action: action,
    );
    if (err != null) {
      _showSnack(err);
    } else {
      widget.mapViewModel.loadPoints();
      _showSnack(
        switch (action) {
          'dismiss' => 'Жалоба отклонена, объект восстановлен.',
          'ban_author' => 'Автор заблокирован, объект скрыт.',
          _ => 'Скрытие подтверждено, жалоба закрыта.',
        },
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final trust = widget.authViewModel.profile?.trustLevel;
    final isModerator = trust == TrustLevel.keeper || trust == TrustLevel.admin;
    final isAdmin = trust == TrustLevel.admin;

    if (!isModerator) {
      return Scaffold(
        appBar: AppBar(title: const Text('Очередь модерации')),
        body: const Center(
          child: Padding(
            padding: AppSpacing.dialogPadding,
            child: Text(
              'Раздел модерации доступен только Хранителям и администраторам.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Очередь модерации'),
        actions: <Widget>[
          IconButton(
            onPressed: _viewModel.isLoading ? null : _viewModel.loadQueue,
            tooltip: 'Обновить очередь',
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: _viewModel,
        builder: (context, _) {
          final queue = _viewModel.queue;
          final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 18;

          if (_viewModel.isLoading && queue.totalCount == 0) {
            return const Center(
              child: CircularProgressIndicator(
                color: AppColors.eighthCupText,
                semanticsLabel: 'Загрузка очереди модерации',
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: _viewModel.loadQueue,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.xl * 3,
              ),
              children: <Widget>[
                if (isLargeText)
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    children: <Widget>[
                      ChoiceChip(
                        label: Text('Тайники (${queue.pendingCaches.length})'),
                        selected: _tab == _ModerationTab.caches,
                        onSelected: (_) =>
                            setState(() => _tab = _ModerationTab.caches),
                      ),
                      ChoiceChip(
                        label: Text('Жалобы (${queue.openReports.length})'),
                        selected: _tab == _ModerationTab.reports,
                        onSelected: (_) =>
                            setState(() => _tab = _ModerationTab.reports),
                      ),
                    ],
                  )
                else
                  SegmentedButton<_ModerationTab>(
                    showSelectedIcon: false,
                    segments: <ButtonSegment<_ModerationTab>>[
                      ButtonSegment<_ModerationTab>(
                        value: _ModerationTab.caches,
                        label: Text('Тайники (${queue.pendingCaches.length})'),
                      ),
                      ButtonSegment<_ModerationTab>(
                        value: _ModerationTab.reports,
                        label: Text('Жалобы (${queue.openReports.length})'),
                      ),
                    ],
                    selected: <_ModerationTab>{_tab},
                    onSelectionChanged: (sel) =>
                        setState(() => _tab = sel.first),
                  ),
                const SizedBox(height: AppSpacing.md),

                if (_viewModel.errorMessage != null) ...<Widget>[
                  Card(
                    color: AppColors.dangerSoft,
                    child: Padding(
                      padding: AppSpacing.cardPadding,
                      child: Text(
                        _viewModel.errorMessage!,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.dangerDark,
                            ),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                ],

                if (_tab == _ModerationTab.caches)
                  if (queue.pendingCaches.isEmpty)
                    _buildEmptyCard(
                      context,
                      'Нет тайников на проверке',
                      'Новые чайные тайники появятся здесь и сразу придут в Telegram-бот @bananada_bot.',
                    )
                  else
                    for (final item in queue.pendingCaches) ...<Widget>[
                      _PendingCacheCard(
                        item: item,
                        isAdmin: isAdmin,
                        isMutating: _viewModel.isMutating,
                        signedSecretUrl:
                            _viewModel.signedSecretUrlFor(item.pointId),
                        isLoadingSecretPhoto:
                            _viewModel.isLoadingSecretPhoto(item.pointId),
                        onLoadSecretPhoto: () async {
                          final err = await _viewModel.loadSecretPhoto(
                            pointId: item.pointId,
                            accessToken: widget.authViewModel.accessToken,
                          );
                          if (err != null) _showSnack(err);
                        },
                        onApprove: () => _handleModerateCache(item, true),
                        onReject: () => _handleModerateCache(item, false),
                        onBanAuthor: () => _handleBanCacheAuthor(item),
                        onInspectMap: () {
                          final lat = item.reviewLat;
                          final lng = item.reviewLng;
                          if (lat != null && lng != null) {
                            NavigatorChooserSheet.show(
                              context,
                              title: item.title,
                              lat: lat,
                              lng: lng,
                            );
                          }
                        },
                      ),
                      const SizedBox(height: AppSpacing.sm),
                    ]
                else if (queue.openReports.isEmpty)
                  _buildEmptyCard(
                    context,
                    'Открытых жалоб нет',
                    'Все жалобы и экстренные сигналы сообщества обработаны.',
                  )
                else
                  for (final rep in queue.openReports) ...<Widget>[
                    _OpenReportCard(
                      report: rep,
                      isAdmin: isAdmin,
                      isMutating: _viewModel.isMutating,
                      onOpenPoint: rep.pointId != null
                          ? () => context.push('/point/${rep.pointId}')
                          : null,
                      onHideTarget: () =>
                          _handleResolveReport(rep, 'hide_target'),
                      onDismiss: () => _handleResolveReport(rep, 'dismiss'),
                      onBanAuthor: () =>
                          _handleResolveReport(rep, 'ban_author'),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                const SizedBox(height: AppSpacing.xl),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildEmptyCard(BuildContext context, String title, String subtitle) {
    final textTheme = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          children: <Widget>[
            const Icon(
              Icons.check_circle_outline_rounded,
              size: 40,
              color: AppColors.spotPrimary,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(title, style: textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _PendingCacheCard extends StatelessWidget {
  const _PendingCacheCard({
    required this.item,
    required this.isAdmin,
    required this.isMutating,
    required this.signedSecretUrl,
    required this.isLoadingSecretPhoto,
    required this.onLoadSecretPhoto,
    required this.onApprove,
    required this.onReject,
    required this.onBanAuthor,
    required this.onInspectMap,
  });

  final PendingCacheItem item;
  final bool isAdmin;
  final bool isMutating;
  final String? signedSecretUrl;
  final bool isLoadingSecretPhoto;
  final VoidCallback onLoadSecretPhoto;
  final VoidCallback onApprove;
  final VoidCallback onReject;
  final VoidCallback onBanAuthor;
  final VoidCallback onInspectMap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: item.isEmergencyHidden
                        ? AppColors.dangerSoft
                        : AppColors.warningSoft,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    item.isEmergencyHidden
                        ? 'Скрыт по тревоге'
                        : 'Ждёт модерации',
                    style: textTheme.labelSmall?.copyWith(
                      color: item.isEmergencyHidden
                          ? AppColors.dangerDark
                          : AppColors.eighthCupText,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  RussianDateFormat.dateOnly(item.createdAt),
                  style: AppTypography.tabularLabel(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Semantics(
              header: true,
              child: Text(item.title, style: textTheme.titleMedium),
            ),
            const SizedBox(height: 2),
            Text(
              'Автор: ${item.authorName ?? 'Участник'} (${item.authorTrust.label})',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${item.cacheMode.label} • ${item.cacheFormat.label}'
              '${item.radiusMeters > 0 ? ' • ${item.radiusMeters} м' : ''}',
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.cacheDark,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              item.isSurprise
                  ? 'Содержимое: сюрприз (проверьте фото контейнера ниже)'
                  : 'Внутри: ${item.publicContentDesc ?? 'не указано'}',
              style: textTheme.bodyMedium,
            ),
            if (item.hintText != null && item.hintText!.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.xxs),
              Text('Ориентир: ${item.hintText}', style: textTheme.bodySmall),
            ],
            if (item.shelfVenueName != null &&
                item.shelfVenueName!.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.xxs),
              Text(
                'Чайная полка: ${item.shelfVenueName}'
                '${item.shelfVenueAddress != null ? ', ${item.shelfVenueAddress}' : ''}',
                style: textTheme.bodySmall,
              ),
            ],
            if (item.reviewLat != null && item.reviewLng != null) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    'Точные коорд.: ${item.reviewLat!.toStringAsFixed(5)}, '
                    '${item.reviewLng!.toStringAsFixed(5)}',
                    style: AppTypography.tabularLabel(
                      fontSize: 12,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: onInspectMap,
                    icon: const Icon(Icons.map_outlined, size: 16),
                    label: const Text('Проверить зону'),
                  ),
                ],
              ),
            ],

            // Private moderator container photo
            if (item.hasSecretPhoto) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              if (signedSecretUrl != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  child: Image.network(
                    signedSecretUrl!,
                    height: 180,
                    width: double.infinity,
                    fit: BoxFit.cover,
                    semanticLabel: 'Секретное фото контейнера для модератора',
                    errorBuilder: (context, _, _) => const Padding(
                      padding: EdgeInsets.all(AppSpacing.sm),
                      child: Text('Не удалось загрузить фото контейнера.'),
                    ),
                  ),
                )
              else
                OutlinedButton.icon(
                  onPressed: isLoadingSecretPhoto ? null : onLoadSecretPhoto,
                  icon: isLoadingSecretPhoto
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: ExcludeSemantics(
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : const Icon(Icons.lock_open_rounded, size: 18),
                  label: const Text('Показать фото контейнера (модератору)'),
                ),
            ],

            // Public landmark photos preview
            if (item.photos.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              SizedBox(
                height: 84,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: item.photos.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: AppSpacing.xs),
                  itemBuilder: (context, idx) {
                    final url = AppEnv.publicPhotoUrl(item.photos[idx].thumbPath);
                    if (url == null) return const SizedBox.shrink();
                    return ClipRRect(
                      borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                      child: Image.network(
                        url,
                        width: 84,
                        height: 84,
                        fit: BoxFit.cover,
                        semanticLabel: 'Публичный ориентир ${idx + 1}',
                        errorBuilder: (context, _, _) => const SizedBox.shrink(),
                      ),
                    );
                  },
                ),
              ),
            ],

            const SizedBox(height: AppSpacing.md),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: isMutating ? null : onApprove,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.spotPrimary,
                  ),
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: const Text('Одобрить'),
                ),
                OutlinedButton.icon(
                  onPressed: isMutating ? null : onReject,
                  icon: const Icon(Icons.close_rounded, size: 18),
                  label: const Text('Отклонить'),
                ),
                if (isAdmin && item.authorId != null)
                  OutlinedButton.icon(
                    onPressed: isMutating ? null : onBanAuthor,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.dangerDark,
                      side: const BorderSide(color: AppColors.dangerDark),
                    ),
                    icon: const Icon(Icons.block_rounded, size: 18),
                    label: const Text('Забанить'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _OpenReportCard extends StatelessWidget {
  const _OpenReportCard({
    required this.report,
    required this.isAdmin,
    required this.isMutating,
    required this.onHideTarget,
    required this.onDismiss,
    required this.onBanAuthor,
    this.onOpenPoint,
  });

  final OpenReportItem report;
  final bool isAdmin;
  final bool isMutating;
  final VoidCallback? onOpenPoint;
  final VoidCallback onHideTarget;
  final VoidCallback onDismiss;
  final VoidCallback onBanAuthor;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xxs,
              children: <Widget>[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: report.isEmergencySuspicious
                        ? AppColors.dangerSoft
                        : AppColors.warningSoft,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    report.isEmergencySuspicious
                        ? 'Экстренный сигнал'
                        : 'Жалоба',
                    style: textTheme.labelSmall?.copyWith(
                      color: report.isEmergencySuspicious
                          ? AppColors.dangerDark
                          : AppColors.eighthCupText,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Text(
                  RussianDateFormat.dateOnly(report.createdAt),
                  style: AppTypography.tabularLabel(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Semantics(
              header: true,
              child: Text(
                report.pointTitle ?? report.reasonLabel,
                style: textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              'Причина: ${report.reasonLabel} • От: ${report.reporterName}',
              style: textTheme.bodySmall,
            ),
            if (report.details != null && report.details!.isNotEmpty) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Text(report.details!, style: textTheme.bodyMedium),
            ],
            if (onOpenPoint != null) ...<Widget>[
              const SizedBox(height: AppSpacing.xxs),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: onOpenPoint,
                  icon: const Icon(Icons.open_in_new_rounded, size: 16),
                  label: const Text('Открыть карточку точки'),
                ),
              ),
            ],
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: <Widget>[
                FilledButton.icon(
                  onPressed: isMutating ? null : onHideTarget,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.dangerDark,
                  ),
                  icon: const Icon(Icons.visibility_off_outlined, size: 18),
                  label: const Text('Подтвердить скрытие'),
                ),
                OutlinedButton.icon(
                  onPressed: isMutating ? null : onDismiss,
                  icon: const Icon(Icons.restore_rounded, size: 18),
                  label: const Text('Отклонить жалобу'),
                ),
                if (isAdmin && report.targetAuthorId != null)
                  OutlinedButton.icon(
                    onPressed: isMutating ? null : onBanAuthor,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.dangerDark,
                      side: const BorderSide(color: AppColors.dangerDark),
                    ),
                    icon: const Icon(Icons.block_rounded, size: 18),
                    label: const Text('Забанить автора'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
