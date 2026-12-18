import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/core/utils/russian_date_format.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/widgets/nav_icon.dart';
import 'package:bananada/ui/core/widgets/point_category_icon.dart';
import 'package:material_ui/material_ui.dart';

/// Spot details (heating + OPR/CO safety, silence, amenities, seasonality)
/// and date-only check-ins feed («Я пил здесь чай»).
class SpotCheckinsSection extends StatelessWidget {
  const SpotCheckinsSection({
    required this.spotDetails,
    required this.checkins,
    required this.isDemoPoint,
    required this.isMutating,
    required this.onAddCheckin,
    required this.onDeleteCheckin,
    super.key,
  });

  final SpotDetails? spotDetails;
  final List<SpotCheckin> checkins;
  final bool isDemoPoint;
  final bool isMutating;
  final VoidCallback onAddCheckin;
  final ValueChanged<SpotCheckin> onDeleteCheckin;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final details = spotDetails;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (details != null) ...<Widget>[
          // Heating banner + mandatory OPR/CO safety note
          Container(
            padding: AppSpacing.cardPadding,
            decoration: BoxDecoration(
              color: details.heatLevel.requiresFireReminder
                  ? AppColors.warningSoft
                  : AppColors.spotSoft,
              borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
              border: Border.all(
                color: details.heatLevel.requiresFireReminder
                    ? AppColors.warning.withValues(alpha: 0.35)
                    : AppColors.spotPrimary.withValues(alpha: 0.25),
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  details.heatLevel.requiresFireReminder
                      ? Icons.local_fire_department_rounded
                      : Icons.coffee_rounded,
                  size: 22,
                  color: details.heatLevel.requiresFireReminder
                      ? AppColors.warning
                      : AppColors.spotPrimary,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        details.heatLevel.label,
                        style: textTheme.titleSmall,
                      ),
                      if (details.heatLevel.requiresFireReminder) ...<Widget>[
                        const SizedBox(height: AppSpacing.xxs),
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
          const SizedBox(height: AppSpacing.sm),

          // Atmosphere, landscape, seasonality, amenities chips
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            children: <Widget>[
              _InfoTag(
                icon: Icons.volume_off_rounded,
                label: details.silenceLevel.label,
              ),
              _InfoTag(
                icon: Icons.terrain_rounded,
                label: details.locationKind.label,
              ),
              _InfoTag(
                icon: Icons.calendar_today_outlined,
                label: details.seasonality.label,
              ),
              for (final amenity in details.amenityLabels)
                _InfoTag(
                  icon: Icons.check_circle_outline_rounded,
                  label: amenity,
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
        ],

        // Check-ins section
        Card(
          child: Padding(
            padding: AppSpacing.cardPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const NavSvgIcon(
                      assetPath: PointCategoryIcon.teaSpotSvgAsset,
                      size: 22,
                      color: AppColors.spotPrimary,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'Чаепития здесь (${checkins.length})',
                        style: textTheme.titleMedium,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  'В ленте видна только дата без минут, чтобы беречь приватность участников.',
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                FilledButton.icon(
                  onPressed: (isDemoPoint || isMutating) ? null : onAddCheckin,
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 20),
                  label: Text(
                    isDemoPoint
                        ? 'Я пил здесь чай (в облачных точках)'
                        : 'Я пил здесь чай',
                  ),
                ),
                if (checkins.isEmpty) ...<Widget>[
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    'Отметок пока нет. Станьте первым, кто заварит здесь чай.',
                    style: textTheme.bodySmall,
                  ),
                ] else ...<Widget>[
                  const SizedBox(height: AppSpacing.md),
                  for (var i = 0; i < checkins.length; i++) ...<Widget>[
                    if (i > 0) const Divider(),
                    _CheckinRow(
                      checkin: checkins[i],
                      onDelete: () => onDeleteCheckin(checkins[i]),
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

class _CheckinRow extends StatelessWidget {
  const _CheckinRow({
    required this.checkin,
    required this.onDelete,
  });

  final SpotCheckin checkin;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final formattedDate = RussianDateFormat.fromIsoDateString(
      checkin.checkedDate,
    );
    final thumbUrl = AppEnv.publicPhotoUrl(checkin.photoThumbPath);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              NavSvgIcon(
                assetPath: checkin.authorTrust.svgAssetPath,
                size: 18,
                color: AppColors.spotPrimary,
              ),
              const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      checkin.authorName ?? 'Участник',
                      style: textTheme.titleSmall,
                    ),
                    Text(
                      formattedDate,
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (checkin.isMine)
                IconButton(
                  onPressed: onDelete,
                  tooltip: 'Удалить свою отметку от $formattedDate',
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    size: 18,
                    color: AppColors.textMuted,
                  ),
                ),
            ],
          ),
          if (checkin.teaName != null && checkin.teaName!.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              'Чай: ${checkin.teaName}',
              style: textTheme.labelMedium?.copyWith(
                color: AppColors.spotDark,
              ),
            ),
          ],
          if (checkin.notes != null && checkin.notes!.isNotEmpty) ...<Widget>[
            const SizedBox(height: AppSpacing.xxs),
            Text(
              checkin.notes!,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ],
          if (thumbUrl != null) ...<Widget>[
            const SizedBox(height: AppSpacing.xs),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              child: Image.network(
                thumbUrl,
                width: 112,
                height: 84,
                fit: BoxFit.cover,
                semanticLabel: 'Фото чаепития от $formattedDate',
                errorBuilder: (context, _, _) => const SizedBox.shrink(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _InfoTag extends StatelessWidget {
  const _InfoTag({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: 6,
      ),
      decoration: BoxDecoration(
        color: AppColors.surfaceSecondary,
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: AppColors.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 15, color: AppColors.textSecondary),
          const SizedBox(width: 6),
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w500,
                ),
          ),
        ],
      ),
    );
  }
}
