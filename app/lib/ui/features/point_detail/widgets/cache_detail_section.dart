import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/core/utils/russian_date_format.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Complete Stage 5 Tea Cache card on [PointDetailScreen]: status pill, format
/// & radius info, tea shelf venue block, contents or surprise card, find/search
/// action button, find history log, and the red emergency safety alert button.
class CacheDetailSection extends StatelessWidget {
  const CacheDetailSection({
    required this.point,
    required this.cache,
    required this.finds,
    required this.isDemoPoint,
    required this.isMutating,
    required this.onLogFind,
    required this.onDeleteFind,
    required this.onEmergencyReport,
    super.key,
  });

  final MapPoint point;
  final TeaCacheDetails? cache;
  final List<CacheFind> finds;
  final bool isDemoPoint;
  final bool isMutating;
  final VoidCallback onLogFind;
  final ValueChanged<CacheFind> onDeleteFind;
  final VoidCallback onEmergencyReport;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final status = cache?.cacheStatus ?? point.cacheStatus;
    final mode = cache?.cacheMode ?? point.cacheMode;
    final format = cache?.cacheFormat ?? point.cacheFormat;
    final radius = cache?.radiusMeters ?? point.cacheRadiusMeters ?? 0;
    final canLogFind = !isDemoPoint && (cache?.isFindable ?? false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Card(
          child: Padding(
            padding: AppSpacing.cardPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: <Widget>[
                    Semantics(
                      header: true,
                      child: Text('Чайный тайник', style: textTheme.titleMedium),
                    ),
                    if (status != null) _CacheStatusPill(status: status),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),

                // Format, mode & radius chips
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: <Widget>[
                    if (mode != null)
                      _MetaPill(
                        icon: Icons.autorenew_rounded,
                        label: mode.label,
                      ),
                    if (format != null)
                      _MetaPill(
                        icon: format == CacheFormat.teaShelf
                            ? Icons.shelves
                            : Icons.explore_outlined,
                        label: format.label,
                      ),
                    if (radius > 0)
                      _MetaPill(
                        icon: Icons.radar_rounded,
                        label: 'Радиус $radius м',
                      ),
                  ],
                ),

                if (status == CacheStatus.pendingModeration) ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.warningSoft,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      border: Border.all(
                        color: AppColors.warning.withValues(alpha: 0.4),
                      ),
                    ),
                    child: Text(
                      'Тайник отправлен на проверку модератору. Сейчас его видите только вы и модераторы; после одобрения он появится на карте.',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],

                if (radius > 0) ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Точные координаты скрыты внутри круга $radius м для азарта ориентирования. Используйте ориентир и фото места.',
                    style: textTheme.bodySmall,
                  ),
                ],

                // Tea shelf venue info
                if (cache?.shelfVenueName != null &&
                    cache!.shelfVenueName!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.bgCanvas,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          cache!.shelfVenueName!,
                          style: textTheme.titleSmall,
                        ),
                        if (cache!.shelfVenueAddress != null &&
                            cache!.shelfVenueAddress!.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            cache!.shelfVenueAddress!,
                            style: textTheme.bodySmall,
                          ),
                        ],
                        if (cache!.shelfHours != null &&
                            cache!.shelfHours!.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 2),
                          Text(
                            'Часы работы: ${cache!.shelfHours!}',
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                // Contents or Surprise
                const SizedBox(height: AppSpacing.sm),
                if (cache?.isSurprise == true)
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.cacheSoft,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    ),
                    child: Row(
                      children: <Widget>[
                        const Icon(
                          Icons.card_giftcard_rounded,
                          size: 20,
                          color: AppColors.cacheDark,
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: Text(
                            'Содержимое-сюрприз: модератор проверил контейнер, но что за чай внутри, вы узнаете на месте!',
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.cacheDark,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else if (cache?.publicContentDesc != null &&
                    cache!.publicContentDesc!.isNotEmpty)
                  Text(
                    'Внутри: ${cache!.publicContentDesc}',
                    style: textTheme.bodyMedium?.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),

                if (cache?.hintText != null &&
                    cache!.hintText!.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.bgCanvas,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          format == CacheFormat.radiusRiddle
                              ? 'Загадка для поиска'
                              : 'Ориентир',
                          style: textTheme.labelMedium?.copyWith(
                            color: AppColors.cacheDark,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          cache!.hintText!,
                          style: textTheme.bodyMedium?.copyWith(
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: AppSpacing.sm),
                Container(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSecondary,
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                  child: Text(
                    'Стандарт тайника: только жёсткий прозрачный контейнер с '
                    'наружной запиской и герметичным сухим чаем.',
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),

                if (canLogFind) ...<Widget>[
                  const SizedBox(height: AppSpacing.md),
                  FilledButton.icon(
                    onPressed: isMutating ? null : onLogFind,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.cachePrimary,
                    ),
                    icon: const Icon(Icons.flag_outlined, size: 20),
                    label: const Text('Отметить находку / поиск'),
                  ),
                ],

                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  onPressed: isMutating ? null : onEmergencyReport,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.dangerDark,
                    backgroundColor: AppColors.dangerSoft,
                    side: const BorderSide(color: AppColors.dangerDark),
                  ),
                  icon: const Icon(
                    Icons.report_problem_rounded,
                    size: 20,
                  ),
                  label: const Text('Подозрительный предмет / Опасно'),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),

        // Find history log card
        Card(
          child: Padding(
            padding: AppSpacing.cardPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Semantics(
                  header: true,
                  child: Text(
                    'Журнал находок (${finds.length})',
                    style: textTheme.titleMedium,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                if (finds.isEmpty)
                  Text(
                    'Пока никто не отмечался у этого тайника. Станьте первым!',
                    style: textTheme.bodySmall,
                  )
                else
                  for (var i = 0; i < finds.length; i++) ...<Widget>[
                    if (i > 0) const Divider(height: AppSpacing.md),
                    _CacheFindTile(
                      find: finds[i],
                      isDemoPoint: isDemoPoint,
                      onDelete: () => onDeleteFind(finds[i]),
                    ),
                  ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CacheFindTile extends StatelessWidget {
  const _CacheFindTile({
    required this.find,
    required this.isDemoPoint,
    required this.onDelete,
  });

  final CacheFind find;
  final bool isDemoPoint;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final photoUrl = AppEnv.publicPhotoUrl(find.photoThumbPath) ??
        AppEnv.publicPhotoUrl(find.photoFullPath);
    final isPositive =
        find.actionType == CacheFindAction.foundAndReplenished ||
            find.actionType == CacheFindAction.foundAndKept;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Expanded(
              child: Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xxs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: <Widget>[
                  Text(
                    find.finderName ?? 'Чайный путник',
                    style: textTheme.titleSmall,
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: isPositive
                          ? AppColors.cacheSoft
                          : AppColors.warningSoft,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      find.actionType.label,
                      style: textTheme.labelSmall?.copyWith(
                        color: isPositive
                            ? AppColors.cacheDark
                            : AppColors.eighthCupText,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Text(
                    RussianDateFormat.dateOnly(find.createdAt),
                    style: AppTypography.tabularLabel(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            if (find.isMine && !isDemoPoint)
              IconButton(
                onPressed: onDelete,
                tooltip: 'Удалить свою отметку',
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 20,
                  color: AppColors.dangerDark,
                ),
              ),
          ],
        ),
        if (find.note != null && find.note!.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.xxs),
          Text(find.note!, style: textTheme.bodyMedium),
        ],
        if (photoUrl != null) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            child: Image.network(
              photoUrl,
              width: 120,
              height: 90,
              fit: BoxFit.cover,
              semanticLabel: 'Фотография находки',
              errorBuilder: (context, _, _) => const SizedBox.shrink(),
            ),
          ),
        ],
      ],
    );
  }
}

class _CacheStatusPill extends StatelessWidget {
  const _CacheStatusPill({required this.status});

  final CacheStatus status;

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (status) {
      CacheStatus.active => (AppColors.spotSoft, AppColors.spotDark),
      CacheStatus.pendingModeration ||
      CacheStatus.stale ||
      CacheStatus.needsCheck =>
        (AppColors.warningSoft, AppColors.eighthCupText),
      CacheStatus.emergencyHidden || CacheStatus.rejected => (
          AppColors.dangerSoft,
          AppColors.dangerDark,
        ),
      CacheStatus.archived => (
          AppColors.surfaceSecondary,
          AppColors.textSecondary,
        ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        status.label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: AppColors.bgCanvas,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 15, color: AppColors.cacheDark),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}
