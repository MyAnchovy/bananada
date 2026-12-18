import 'package:bananada/core/utils/russian_date_format.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:bananada/ui/core/widgets/nav_icon.dart';
import 'package:material_ui/material_ui.dart';

/// Spring water passport (`S03` / `S03B`): PPM & pH hero tiles, permanent
/// sanitary disclaimer, contamination alert banner, measurement history,
/// and 9-category Chinese tea pairing breakdown.
class SpringWaterPassportSection extends StatelessWidget {
  const SpringWaterPassportSection({
    required this.springDetails,
    required this.measurements,
    required this.teaReviews,
    required this.isDemoPoint,
    required this.isMutating,
    required this.onAddMeasurement,
    required this.onAddTeaReview,
    required this.onDeleteMeasurement,
    required this.onDeleteTeaReview,
    super.key,
  });

  final SpringDetails? springDetails;
  final List<SpringMeasurement> measurements;
  final List<SpringTeaReview> teaReviews;
  final bool isDemoPoint;
  final bool isMutating;
  final VoidCallback onAddMeasurement;
  final VoidCallback onAddTeaReview;
  final ValueChanged<SpringMeasurement> onDeleteMeasurement;
  final ValueChanged<SpringTeaReview> onDeleteTeaReview;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final details = springDetails;
    final ppmText = details?.latestPpm != null ? '${details!.latestPpm}' : 'Нет';
    final phText = details?.latestPh != null
        ? details!.latestPh!.toStringAsFixed(1)
        : 'Нет';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // Contamination alert banner when active
        if (details?.hasContaminationAlert == true) ...<Widget>[
          Semantics(
            container: true,
            liveRegion: true,
            child: Container(
              padding: AppSpacing.cardPadding,
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
                border: Border.all(
                  color: AppColors.dangerDark.withValues(alpha: 0.45),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(
                    Icons.warning_amber_rounded,
                    color: AppColors.dangerDark,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Есть предупреждение по качеству воды',
                          style: textTheme.titleSmall?.copyWith(
                            color: AppColors.dangerDark,
                          ),
                        ),
                        if (details?.alertNote != null &&
                            details!.alertNote!.isNotEmpty) ...<Widget>[
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            details.alertNote!,
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],

        // PPM / pH Hero Tiles
        Row(
          children: <Widget>[
            Expanded(
              child: _WaterMetricCard(
                label: 'Минерализация (PPM)',
                value: ppmText,
                unit: details?.latestPpm != null ? 'мг/л' : 'замеров',
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: _WaterMetricCard(
                label: 'Кислотность (pH)',
                value: phText,
                unit: details?.latestPh != null ? 'нейтрал. 7.0' : 'замеров',
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),

        // Permanent sanitary disclaimer strictly below PPM/pH tiles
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
        if (details != null) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Статус СЭС: ${details.sesStatus.label}',
            style: textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
          ),
        ],
        const SizedBox(height: AppSpacing.md),

        // Measurement history card
        Card(
          child: Padding(
            padding: AppSpacing.cardPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.science_outlined,
                      color: AppColors.springPrimary,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'История замеров (${measurements.length})',
                        style: textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                FilledButton.icon(
                  onPressed: (isDemoPoint || isMutating) ? null : onAddMeasurement,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.springPrimary,
                  ),
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: Text(
                    isDemoPoint
                        ? 'Добавить замер воды (в облачных точках)'
                        : 'Добавить замер воды',
                  ),
                ),
                if (measurements.isEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Замеров ещё нет. Вы можете добавить первый замер или отметить вкус воды.',
                    style: textTheme.bodySmall,
                  ),
                ] else ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  for (var i = 0; i < measurements.length; i++) ...<Widget>[
                    if (i > 0) const Divider(),
                    _MeasurementRow(
                      measurement: measurements[i],
                      onDelete: () => onDeleteMeasurement(measurements[i]),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),

        // 9-category tea reviews card
        Card(
          child: Padding(
            padding: AppSpacing.cardPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.local_cafe_outlined,
                      color: AppColors.eighthCupText,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'Какой чай заваривали (${teaReviews.length})',
                        style: textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.sm),
                _TeaCategorySummaryWrap(reviews: teaReviews),
                const SizedBox(height: AppSpacing.sm),
                OutlinedButton.icon(
                  onPressed: (isDemoPoint || isMutating) ? null : onAddTeaReview,
                  icon: const Icon(Icons.add_rounded, size: 20),
                  label: Text(
                    isDemoPoint
                        ? 'Добавить отзыв о чае (в облачных точках)'
                        : 'Добавить отзыв о чае',
                  ),
                ),
                if (teaReviews.isNotEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  for (var i = 0; i < teaReviews.length; i++) ...<Widget>[
                    if (i > 0) const Divider(),
                    _TeaReviewRow(
                      review: teaReviews[i],
                      onDelete: () => onDeleteTeaReview(teaReviews[i]),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _WaterMetricCard extends StatelessWidget {
  const _WaterMetricCard({
    required this.label,
    required this.value,
    required this.unit,
  });

  final String label;
  final String value;
  final String unit;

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
              children: <Widget>[
                Text(
                  value,
                  style: AppTypography.metricCard(color: AppColors.springDark),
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

class _MeasurementRow extends StatelessWidget {
  const _MeasurementRow({
    required this.measurement,
    required this.onDelete,
  });

  final SpringMeasurement measurement;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              NavSvgIcon(
                assetPath: measurement.authorTrust.svgAssetPath,
                size: 18,
                color: AppColors.springPrimary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      measurement.authorName ?? 'Участник',
                      style: textTheme.titleSmall,
                    ),
                    Text(
                      RussianDateFormat.dateOnly(measurement.createdAt),
                      style: textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (measurement.isMine)
                IconButton(
                  onPressed: onDelete,
                  tooltip:
                      'Удалить свой замер от ${RussianDateFormat.dateOnly(measurement.createdAt)}',
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xxs,
            children: <Widget>[
              if (measurement.ppm != null)
                _CompactBadge(
                  text: 'PPM ${measurement.ppm}',
                  background: AppColors.springSoft,
                  foreground: AppColors.springDark,
                  tabular: true,
                ),
              if (measurement.ph != null)
                _CompactBadge(
                  text: 'pH ${measurement.ph!.toStringAsFixed(1)}',
                  background: AppColors.springSoft,
                  foreground: AppColors.springDark,
                  tabular: true,
                ),
              if (measurement.isOutlier)
                const _CompactBadge(
                  text: 'Отмечен как аномальный',
                  background: AppColors.warningSoft,
                  foreground: AppColors.eighthCupText,
                ),
              for (final tag in measurement.tasteTags)
                _CompactBadge(
                  text: tag,
                  background: AppColors.surfaceSecondary,
                  foreground: AppColors.textSecondary,
                ),
            ],
          ),
          if (measurement.notes != null &&
              measurement.notes!.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            Text(
              measurement.notes!,
              style: textTheme.bodyMedium?.copyWith(color: AppColors.textPrimary),
            ),
          ],
        ],
      ),
    );
  }
}

class _TeaCategorySummaryWrap extends StatelessWidget {
  const _TeaCategorySummaryWrap({required this.reviews});

  final List<SpringTeaReview> reviews;

  @override
  Widget build(BuildContext context) {
    final counts = <TeaCategory, int>{};
    for (final review in reviews) {
      counts[review.teaCategory] = (counts[review.teaCategory] ?? 0) + 1;
    }

    return Wrap(
      spacing: AppSpacing.xs,
      runSpacing: AppSpacing.xs,
      children: <Widget>[
        for (final cat in TeaCategory.nineCoreCategories)
          _CompactBadge(
            text: counts[cat] != null ? '${cat.label} • ${counts[cat]}' : cat.label,
            background: counts[cat] != null
                ? AppColors.eighthCupSoft
                : AppColors.bgCanvas,
            foreground: counts[cat] != null
                ? AppColors.eighthCupText
                : AppColors.textMuted,
            tabular: true,
          ),
      ],
    );
  }
}

class _TeaReviewRow extends StatelessWidget {
  const _TeaReviewRow({
    required this.review,
    required this.onDelete,
  });

  final SpringTeaReview review;
  final VoidCallback onDelete;

  Color get _ratingBg => switch (review.rating) {
        TeaRating.excellent => AppColors.successSoft,
        TeaRating.good => AppColors.eighthCupSoft,
        TeaRating.poor => AppColors.dangerSoft,
      };

  Color get _ratingFg => switch (review.rating) {
        TeaRating.excellent => AppColors.success,
        TeaRating.good => AppColors.eighthCupText,
        TeaRating.poor => AppColors.dangerDark,
      };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xxs,
                  children: <Widget>[
                    _CompactBadge(
                      text: review.teaCategory.label,
                      background: AppColors.surfaceSecondary,
                      foreground: AppColors.textPrimary,
                    ),
                    _CompactBadge(
                      text: review.rating.label,
                      background: _ratingBg,
                      foreground: _ratingFg,
                    ),
                  ],
                ),
              ),
              if (review.isMine)
                IconButton(
                  onPressed: onDelete,
                  tooltip: 'Удалить свой отзыв о чае',
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
          if (review.teaName != null && review.teaName!.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.xxs),
            Text(review.teaName!, style: textTheme.titleSmall),
          ],
          if (review.notes != null && review.notes!.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              review.notes!,
              style: textTheme.bodyMedium?.copyWith(color: AppColors.textPrimary),
            ),
          ],
          const SizedBox(height: AppSpacing.xxs),
          Text(
            '${review.authorName ?? 'Участник'} • ${RussianDateFormat.dateOnly(review.createdAt)}',
            style: textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _CompactBadge extends StatelessWidget {
  const _CompactBadge({
    required this.text,
    required this.background,
    required this.foreground,
    this.tabular = false,
  });

  final String text;
  final Color background;
  final Color foreground;
  final bool tabular;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).textTheme.bodySmall?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w600,
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: tabular
            ? base?.copyWith(fontFeatures: AppTypography.tabularFeatures)
            : base,
      ),
    );
  }
}
