import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:bananada/ui/core/widgets/navigator_chooser_sheet.dart';
import 'package:bananada/ui/core/widgets/point_category_icon.dart';
import 'package:bananada/ui/features/map/widgets/emergency_cache_alert_dialog.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Contextual preview card rendered at the bottom of the map when a marker is
/// selected, adapting its layout for spots, springs, and tea caches.
class PointPreviewSheet extends StatelessWidget {
  const PointPreviewSheet({
    required this.point,
    required this.isSavedOffline,
    required this.onClose,
    required this.onToggleOffline,
    required this.onOpenDetail,
    required this.onReportSuspiciousCache,
    super.key,
  });

  final MapPoint point;
  final bool isSavedOffline;
  final VoidCallback onClose;
  final VoidCallback onToggleOffline;
  final VoidCallback onOpenDetail;
  final Future<bool> Function(MapPoint cachePoint, String? details)
      onReportSuspiciousCache;

  Color get _accentColor => switch (point.category) {
        PointCategory.spot => AppColors.spotPrimary,
        PointCategory.spring => AppColors.springPrimary,
        PointCategory.cache => AppColors.cachePrimary,
        PointCategory.teahouse => AppColors.eighthCupText,
      };

  Color get _softAccentColor => switch (point.category) {
        PointCategory.spot => AppColors.spotSoft,
        PointCategory.spring => AppColors.springSoft,
        PointCategory.cache => AppColors.cacheSoft,
        PointCategory.teahouse => AppColors.eighthCupSoft,
      };

  Future<void> _copyCoordinates(BuildContext context) async {
    final formatted =
        '${point.lat.toStringAsFixed(5)}, ${point.lng.toStringAsFixed(5)}';
    await Clipboard.setData(ClipboardData(text: formatted));
    if (context.mounted) {
      _showSnack(context, 'Координаты скопированы: $formatted');
    }
  }

  void _showSnack(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final coverThumbUrl = AppEnv.publicPhotoUrl(point.coverThumbPath);
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    final maxHeight =
        MediaQuery.sizeOf(context).height * (isLargeText ? 0.68 : 0.56);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Material(
        color: AppColors.surfacePrimary,
        elevation: 8,
        shadowColor: AppColors.textPrimary.withValues(alpha: 0.16),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          side: BorderSide(color: AppColors.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            // Pinned drag handle so scrolled content never clips against the top edge
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderStrong,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(bottom: AppSpacing.md),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    // Badges & optically aligned close button (48dp tap target, 16dp edge rail)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        0,
                        AppSpacing.xxs,
                        0,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 10),
                              child: Wrap(
                                spacing: AppSpacing.xs,
                                runSpacing: AppSpacing.xs,
                                children: <Widget>[
                                  _PillBadge(
                                    leading: PointCategoryIcon(
                                      category: point.category,
                                      cacheFormat: point.cacheFormat,
                                      size: 15,
                                      color: point.category == PointCategory.spot
                                          ? AppColors.spotDark
                                          : _accentColor,
                                    ),
                                    label: point.category.label,
                                    background: _softAccentColor,
                                    foreground: point.category == PointCategory.spot
                                        ? AppColors.spotDark
                                        : _accentColor,
                                  ),
                                  if (point.isVerifiedBy8Cha)
                                    const _PillBadge(
                                      icon: Icons.verified_rounded,
                                      label: 'Одобрено Восьмой\u00A0чашей',
                                      background: AppColors.eighthCupSoft,
                                      foreground: AppColors.eighthCupText,
                                    ),
                                  if (point.isPrivate)
                                    const _PillBadge(
                                      icon: Icons.lock_outline_rounded,
                                      label: 'Личная',
                                      background: AppColors.privateSoft,
                                      foreground: AppColors.privatePrimary,
                                    ),
                                  if (point.isOsmRaw)
                                    const _PillBadge(
                                      icon: Icons.public_rounded,
                                      label: 'OSM без замеров',
                                      background: AppColors.surfaceSecondary,
                                      foreground: AppColors.textSecondary,
                                    ),
                                  if (point.isDemo)
                                    const _PillBadge(
                                      icon: Icons.visibility_outlined,
                                      label: 'Демо',
                                      background: AppColors.surfaceSecondary,
                                      foreground: AppColors.textMuted,
                                    ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            onPressed: onClose,
                            tooltip: 'Закрыть карточку',
                            icon: const Icon(
                              Icons.close_rounded,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          const SizedBox(height: AppSpacing.xs),
                          // Tappable header with >= 48dp touch target & optional cover thumbnail
                          Semantics(
                            button: true,
                            hint: 'Открыть подробную карточку точки',
                            child: InkWell(
                              onTap: onOpenDetail,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusMd,
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 48,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    vertical: AppSpacing.xxs,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: <Widget>[
                                      if (coverThumbUrl != null) ...<Widget>[
                                        ClipRRect(
                                          borderRadius: BorderRadius.circular(
                                            AppSpacing.radiusMd,
                                          ),
                                          child: Image.network(
                                            coverThumbUrl,
                                            width: 64,
                                            height: 64,
                                            fit: BoxFit.cover,
                                            excludeFromSemantics: true,
                                            errorBuilder: (context, _, _) =>
                                                const SizedBox.shrink(),
                                          ),
                                        ),
                                        const SizedBox(width: AppSpacing.sm),
                                      ],
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          children: <Widget>[
                                            Semantics(
                                              header: true,
                                              child: Text(
                                                point.title,
                                                style: textTheme.titleLarge,
                                              ),
                                            ),
                                            if (point.subtitle != null &&
                                                point
                                                    .subtitle!
                                                    .isNotEmpty) ...<Widget>[
                                              const SizedBox(
                                                height: AppSpacing.xxs,
                                              ),
                                              Text(
                                                point.subtitle!,
                                                style: textTheme.bodyMedium
                                                    ?.copyWith(
                                                  color: AppColors.textSecondary,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const Icon(
                                        Icons.chevron_right_rounded,
                                        color: AppColors.textMuted,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 12),

                          // Category-specific content
                          if (point.category == PointCategory.spot)
                            _buildSpotSection(context),
                          if (point.category == PointCategory.spring)
                            _buildSpringSection(context),
                          if (point.category == PointCategory.cache)
                            _buildCacheSection(context),

                          if (point.description != null &&
                              point.description!.isNotEmpty) ...<Widget>[
                            const SizedBox(height: 12),
                            Text(
                              point.description!,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: textTheme.bodyLarge?.copyWith(
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ],

                          const SizedBox(height: 12),
                          // Coordinates one-tap copy chip (>= 48dp, explicit Semantics & ripple)
                          Semantics(
                            button: true,
                            excludeSemantics: true,
                            label:
                                'Скопировать координаты ${point.lat.toStringAsFixed(5)}, '
                                '${point.lng.toStringAsFixed(5)}',
                            child: Material(
                              color: AppColors.bgCanvas,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: const BorderSide(
                                  color: AppColors.borderSubtle,
                                ),
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => _copyCoordinates(context),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 48,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: <Widget>[
                                        const Icon(
                                          Icons.pin_drop_outlined,
                                          size: 18,
                                          color: AppColors.textSecondary,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            '${point.lat.toStringAsFixed(5)}, '
                                            '${point.lng.toStringAsFixed(5)}',
                                            style: AppTypography.tabularLabel(
                                              color: AppColors.textPrimary,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Text(
                                          'Скопировать',
                                          style:
                                              textTheme.labelMedium?.copyWith(
                                            color: _accentColor,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Emergency safety action strictly for Tea Caches (exact 16dp separation)
                          if (point.category == PointCategory.cache) ...<Widget>[
                            const SizedBox(height: AppSpacing.md),
                            OutlinedButton.icon(
                              onPressed: () async {
                                final delivered =
                                    await EmergencyCacheAlertDialog.show(
                                  context,
                                  cachePoint: point,
                                  onConfirmHide: (details) =>
                                      onReportSuspiciousCache(point, details),
                                );
                                if (delivered != null && context.mounted) {
                                  _showSnack(
                                    context,
                                    delivered
                                        ? 'Тайник скрыт с карты и передан модераторам. Спасибо за внимательность.'
                                        : 'Тайник скрыт на этом устройстве. При появлении сети отправьте сигнал повторно.',
                                  );
                                }
                              },
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.dangerDark,
                                backgroundColor: AppColors.dangerSoft,
                                side: BorderSide(
                                  color: AppColors.dangerDark
                                      .withValues(alpha: 0.55),
                                ),
                              ),
                              icon: const Icon(
                                Icons.report_problem_rounded,
                                size: 20,
                                color: AppColors.dangerDark,
                              ),
                              label:
                                  const Text('Подозрительный предмет / Опасно'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Sticky primary CTA footer always reachable in 1 tap without scrolling
            const Divider(),
            Padding(
              padding: AppSpacing.sheetFooterPadding,
              child: isLargeText
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        FilledButton.icon(
                          onPressed: onOpenDetail,
                          style: FilledButton.styleFrom(
                            backgroundColor: _accentColor,
                            foregroundColor: AppColors.surfacePrimary,
                          ),
                          icon: const Icon(Icons.open_in_full_rounded, size: 20),
                          label: const Text('Подробнее'),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Row(
                          children: <Widget>[
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () => NavigatorChooserSheet.show(
                                  context,
                                  title: point.title,
                                  lat: point.lat,
                                  lng: point.lng,
                                ),
                                icon: const Icon(
                                  Icons.directions_rounded,
                                  size: 20,
                                ),
                                label: const Text('Маршрут'),
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Semantics(
                              button: true,
                              toggled: isSavedOffline,
                              label: isSavedOffline
                                  ? 'Убрать из «Офлайн»'
                                  : 'Сохранить в «Офлайн»',
                              excludeSemantics: true,
                              child: Tooltip(
                                message: isSavedOffline
                                    ? 'Убрать из «Офлайн»'
                                    : 'Сохранить в «Офлайн»',
                                child: OutlinedButton(
                                  onPressed: onToggleOffline,
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size(48, 48),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: AppSpacing.sm,
                                    ),
                                  ),
                                  child: Icon(
                                    isSavedOffline
                                        ? Icons.offline_pin_rounded
                                        : Icons.download_for_offline_outlined,
                                    size: 22,
                                    color: isSavedOffline
                                        ? AppColors.success
                                        : AppColors.textPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    )
                  : Row(
                      children: <Widget>[
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: onOpenDetail,
                            style: FilledButton.styleFrom(
                              backgroundColor: _accentColor,
                              foregroundColor: AppColors.surfacePrimary,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                            ),
                            icon: const Icon(
                              Icons.open_in_full_rounded,
                              size: 18,
                            ),
                            label: const Text('Подробнее'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => NavigatorChooserSheet.show(
                              context,
                              title: point.title,
                              lat: point.lat,
                              lng: point.lng,
                            ),
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 12,
                              ),
                            ),
                            icon: const Icon(
                              Icons.directions_rounded,
                              size: 20,
                            ),
                            label: const Text('Маршрут'),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                        Semantics(
                          button: true,
                          toggled: isSavedOffline,
                          label: isSavedOffline
                              ? 'Убрать из «Офлайн»'
                              : 'Сохранить в «Офлайн»',
                          excludeSemantics: true,
                          child: Tooltip(
                            message: isSavedOffline
                                ? 'Убрать из «Офлайн»'
                                : 'Сохранить в «Офлайн»',
                            child: OutlinedButton(
                              onPressed: onToggleOffline,
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(48, 48),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.sm,
                                ),
                              ),
                              child: Icon(
                                isSavedOffline
                                    ? Icons.offline_pin_rounded
                                    : Icons.download_for_offline_outlined,
                                size: 22,
                                color: isSavedOffline
                                    ? AppColors.success
                                    : AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSpotSection(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final heat = point.heatLevel;
    final silence = point.silenceLevel;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (heat != null)
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: heat.requiresFireReminder
                  ? AppColors.warningSoft
                  : AppColors.spotSoft,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: heat.requiresFireReminder
                    ? AppColors.warning.withValues(alpha: 0.35)
                    : AppColors.spotPrimary.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  heat.requiresFireReminder
                      ? Icons.local_fire_department_rounded
                      : Icons.coffee_rounded,
                  size: 20,
                  color: heat.requiresFireReminder
                      ? AppColors.warning
                      : AppColors.spotPrimary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        heat.label,
                        style: textTheme.labelLarge?.copyWith(
                          color: AppColors.textPrimary,
                        ),
                      ),
                      if (heat.requiresFireReminder) ...<Widget>[
                        const SizedBox(height: 4),
                        Text(
                          'Памятка безопасности: в особый противопожарный режим '
                          'открытый огонь запрещён. Не используйте горелку и уголь '
                          'в палатках и закрытых помещениях из-за риска угарного газа.',
                          style: textTheme.bodySmall?.copyWith(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (silence != null) ...<Widget>[
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              const Icon(
                Icons.volume_off_rounded,
                size: 16,
                color: AppColors.textSecondary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Атмосфера: ${silence.label}',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildSpringSection(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final ppmText = point.latestPpm != null ? '${point.latestPpm}' : 'Нет';
    final phText = point.latestPh != null
        ? point.latestPh!.toStringAsFixed(1)
        : 'Нет';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: _MetricTile(
                label: 'Минерализация (PPM)',
                value: ppmText,
                unit: point.latestPpm != null ? 'мг/л' : 'замеров',
                accent: AppColors.springDark,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _MetricTile(
                label: 'Кислотность (pH)',
                value: phText,
                unit: point.latestPh != null ? 'нейтрал. 7.0' : 'замеров',
                accent: AppColors.springDark,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        // Permanent visible sanitary disclaimer right under PPM/pH tiles
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: AppColors.surfaceSecondary,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.health_and_safety_outlined,
                  size: 18,
                  color: AppColors.springDark,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Санитарная памятка: замеры PPM и pH сделаны участниками и '
                  'не заменяют лабораторный анализ СЭС. Для чаепития используйте '
                  'кипячение и оценивайте чистоту источника на месте.',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (point.waterTasteNotes != null) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.spa_outlined,
                  size: 18,
                  color: AppColors.springPrimary,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  'Вкус воды: ${point.waterTasteNotes}',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ],
        if (point.teaHint != null) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.local_cafe_outlined,
                  size: 18,
                  color: AppColors.eighthCupText,
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Text(
                  point.teaHint!,
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildCacheSection(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final radius = point.cacheRadiusMeters;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            if (point.cacheMode != null)
              _PillBadge(
                icon: Icons.swap_horiz_rounded,
                label: point.cacheMode!.label,
                background: AppColors.cacheSoft,
                foreground: AppColors.cacheDark,
              ),
            if (point.cacheStatus != null)
              _PillBadge(
                icon: point.cacheStatus!.needsAttention
                    ? Icons.schedule_rounded
                    : Icons.check_circle_outline_rounded,
                label: point.cacheStatus!.label,
                background: point.cacheStatus!.needsAttention
                    ? AppColors.warningSoft
                    : AppColors.successSoft,
                foreground: point.cacheStatus!.needsAttention
                    ? AppColors.eighthCupText
                    : AppColors.success,
              ),
            if (radius != null)
              _PillBadge(
                icon: Icons.radar_rounded,
                label: 'Радиус $radius м',
                background: AppColors.surfaceSecondary,
                foreground: AppColors.textPrimary,
                useTabular: true,
              ),
          ],
        ),
        if (point.cacheFormat != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            'Формат поиска: ${point.cacheFormat!.label}',
            style: textTheme.labelLarge?.copyWith(color: AppColors.cacheDark),
          ),
        ],
        if (point.cacheContentsSummary != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            'Внутри: ${point.cacheContentsSummary}',
            style: textTheme.bodyMedium?.copyWith(color: AppColors.textPrimary),
          ),
        ],
        if (point.cacheHint != null) ...<Widget>[
          const SizedBox(height: 8),
          Text(
            'Ориентир: ${point.cacheHint}',
            style: textTheme.bodyMedium?.copyWith(color: AppColors.textSecondary),
          ),
        ],
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.cacheSoft,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: AppColors.cachePrimary.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Icon(
                Icons.verified_user_outlined,
                size: 18,
                color: AppColors.cacheDark,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Стандарт тайника: только жёсткий прозрачный контейнер с '
                  'наружной запиской и герметичным сухим чаем. Не вскрывайте '
                  'повреждённую или неизвестную упаковку.',
                  style: textTheme.bodySmall?.copyWith(
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({
    required this.label,
    required this.value,
    required this.unit,
    required this.accent,
  });

  final String label;
  final String value;
  final String unit;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.sm),
        decoration: BoxDecoration(
          color: AppColors.surfaceSecondary,
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          border: Border.all(color: AppColors.borderSubtle),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              label,
              style: textTheme.bodySmall?.copyWith(
                color: AppColors.textSecondary,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: AppSpacing.xxs,
              runSpacing: 2,
              children: <Widget>[
                Text(
                  value,
                  style: AppTypography.metricCard(color: accent),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    unit,
                    style: textTheme.bodySmall?.copyWith(
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PillBadge extends StatelessWidget {
  const _PillBadge({
    this.icon,
    this.leading,
    required this.label,
    required this.background,
    required this.foreground,
    this.useTabular = false,
  });

  final IconData? icon;
  final Widget? leading;
  final String label;
  final Color background;
  final Color foreground;
  final bool useTabular;

  @override
  Widget build(BuildContext context) {
    final baseStyle = Theme.of(context).textTheme.labelSmall?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (leading != null)
            leading!
          else if (icon != null)
            Icon(icon, size: 14, color: foreground),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              style: useTabular
                  ? baseStyle?.copyWith(
                      fontFeatures: AppTypography.tabularFeatures,
                    )
                  : baseStyle,
            ),
          ),
        ],
      ),
    );
  }
}
