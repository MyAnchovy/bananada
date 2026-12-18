import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/widgets/photo_picker_strip.dart';
import 'package:bananada/ui/features/point_create/view_models/create_point_view_model.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Step 2 of point creation: title, description, EXIF-free photo attachments,
/// and category-specific attributes (spot heating/amenities or spring water/tea).
class CreateStepDetails extends StatelessWidget {
  const CreateStepDetails({
    required this.viewModel,
    required this.titleController,
    required this.descriptionController,
    required this.ppmController,
    required this.phController,
    required this.measurementNotesController,
    required this.teaNameController,
    required this.teaReviewNotesController,
    required this.onPickPhoto,
    super.key,
  });

  final CreatePointViewModel viewModel;
  final TextEditingController titleController;
  final TextEditingController descriptionController;
  final TextEditingController ppmController;
  final TextEditingController phController;
  final TextEditingController measurementNotesController;
  final TextEditingController teaNameController;
  final TextEditingController teaReviewNotesController;
  final Future<void> Function(ImageSource source) onPickPhoto;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isSpot = viewModel.category == PointCategory.spot;

    return ListView(
      padding: AppSpacing.screenListPadding,
      children: <Widget>[
        Text(
          isSpot ? 'Место для чаепития' : 'Родник и паспорт воды',
          style: textTheme.titleLarge,
        ),
        const SizedBox(height: AppSpacing.sm),

        // Title
        TextField(
          controller: titleController,
          onChanged: viewModel.setTitle,
          maxLength: 120,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: 'Название точки (обязательно)',
            hintText: isSpot
                ? 'Например: Сосновый берег у тихой бухты'
                : 'Например: Родник у старого дуба',
            filled: true,
            fillColor: AppColors.surfacePrimary,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),

        // Description
        TextField(
          controller: descriptionController,
          onChanged: viewModel.setDescription,
          maxLines: 3,
          maxLength: 2000,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Описание и как подойти (необязательно)',
            hintText: 'Ориентир, состояние тропы, вид, особенности подхода...',
            filled: true,
            fillColor: AppColors.surfacePrimary,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        // Photo strip (EXIF-stripped WebP via upload-photo Edge Function)
        PhotoPickerStrip(
          photos: viewModel.photos,
          maxPhotos: CreatePointViewModel.maxPhotos,
          isUploading: viewModel.isUploadingPhoto,
          uploadProgressText: viewModel.uploadProgressText,
          helperText: 'Первое фото станет обложкой карточки на карте.',
          onPickSource: onPickPhoto,
          onRemoveAt: viewModel.removePhotoAt,
        ),
        const SizedBox(height: AppSpacing.md),

        if (isSpot) _buildSpotFields(context) else _buildSpringFields(context),

        if (viewModel.errorMessage != null) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          Semantics(
            container: true,
            liveRegion: true,
            child: Container(
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border: Border.all(
                  color: AppColors.dangerDark.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(
                    Icons.error_outline_rounded,
                    size: 18,
                    color: AppColors.dangerDark,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      viewModel.errorMessage!,
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.dangerDark,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.xl),
      ],
    );
  }

  Widget _buildSpotFields(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('Приготовление кипятка', style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        for (final level in HeatLevel.values) ...<Widget>[
          _HeatOptionCard(
            level: level,
            isSelected: viewModel.heatLevel == level,
            onTap: () => viewModel.setHeatLevel(level),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        if (viewModel.heatLevel.requiresFireReminder)
          Semantics(
            container: true,
            liveRegion: true,
            child: Container(
              margin: const EdgeInsets.only(bottom: AppSpacing.sm),
              padding: const EdgeInsets.all(AppSpacing.sm),
              decoration: BoxDecoration(
                color: AppColors.warningSoft,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                border: Border.all(
                  color: AppColors.warning.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Icon(
                    Icons.warning_amber_rounded,
                    size: 20,
                    color: AppColors.eighthCupText,
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: Text(
                      'Памятка безопасности: в особый противопожарный режим открытый '
                      'огонь запрещён. Не используйте горелку и уголь в палатках и '
                      'закрытых помещениях из-за риска угарного газа.',
                      style: textTheme.bodySmall?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: AppSpacing.xs),

        Text('Атмосфера и тишина', style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: <Widget>[
            for (final level in SilenceLevel.values)
              ChoiceChip(
                label: Text(level.label),
                selected: viewModel.silenceLevel == level,
                onSelected: (_) => viewModel.setSilenceLevel(level),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        Text('Ландшафт', style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: <Widget>[
            for (final kind in SpotLocationKind.values)
              ChoiceChip(
                label: Text(kind.label),
                selected: viewModel.locationKind == kind,
                onSelected: (_) => viewModel.setLocationKind(kind),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        Text('Удобства на месте', style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: <Widget>[
            FilterChip(
              label: const Text('Стол'),
              selected: viewModel.hasTable,
              onSelected: (_) => viewModel.toggleTable(),
            ),
            FilterChip(
              label: const Text('Лавочки'),
              selected: viewModel.hasBench,
              onSelected: (_) => viewModel.toggleBench(),
            ),
            FilterChip(
              label: const Text('Навес'),
              selected: viewModel.hasShelter,
              onSelected: (_) => viewModel.toggleShelter(),
            ),
            FilterChip(
              label: const Text('Защита от ветра'),
              selected: viewModel.hasWindProtection,
              onSelected: (_) => viewModel.toggleWindProtection(),
            ),
            FilterChip(
              label: const Text('Родник рядом'),
              selected: viewModel.hasWaterNearby,
              onSelected: (_) => viewModel.toggleWaterNearby(),
            ),
            FilterChip(
              label: const Text('Магазин рядом'),
              selected: viewModel.hasShopNearby,
              onSelected: (_) => viewModel.toggleShopNearby(),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        Text('Сезонность', style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: <Widget>[
            for (final season in SeasonalityKind.values)
              ChoiceChip(
                label: Text(season.label),
                selected: viewModel.seasonality == season,
                onSelected: (_) => viewModel.setSeasonality(season),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildSpringFields(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 18;

    final ppmField = TextField(
      controller: ppmController,
      onChanged: viewModel.setPpmText,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.next,
      inputFormatters: <TextInputFormatter>[
        FilteringTextInputFormatter.digitsOnly,
      ],
      decoration: InputDecoration(
        labelText: 'PPM (0..2000)',
        hintText: 'Например: 64',
        filled: true,
        fillColor: AppColors.surfacePrimary,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
      ),
    );
    final phField = TextField(
      controller: phController,
      onChanged: viewModel.setPhText,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
      ),
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
        labelText: 'pH (4.0..10.0)',
        hintText: 'Например: 7.1',
        filled: true,
        fillColor: AppColors.surfacePrimary,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text('Первый замер воды (необязательно)', style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        if (isLargeText) ...<Widget>[
          ppmField,
          const SizedBox(height: AppSpacing.sm),
          phField,
        ] else
          Row(
            children: <Widget>[
              Expanded(child: ppmField),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: phField),
            ],
          ),
        const SizedBox(height: AppSpacing.xs),
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: AppColors.surfaceSecondary,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Text(
            'Санитарная памятка: замеры PPM и pH отражают опыт сообщества и не '
            'заменяют лабораторный анализ СЭС. Для чая используйте кипячение.',
            style: textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
        ),
        const SizedBox(height: AppSpacing.md),

        Text('Вкус воды', style: textTheme.titleSmall),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: <Widget>[
            for (final tag in CreatePointViewModel.waterTasteOptions)
              FilterChip(
                label: Text(tag),
                selected: viewModel.tasteTags.contains(tag),
                onSelected: (_) => viewModel.toggleTasteTag(tag),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.sm),
        TextField(
          controller: measurementNotesController,
          onChanged: viewModel.setMeasurementNotes,
          maxLines: 2,
          maxLength: 500,
          decoration: InputDecoration(
            labelText: 'Заметка о воде (необязательно)',
            hintText: 'Напор, чистота, температура, осадок при кипячении...',
            filled: true,
            fillColor: AppColors.surfacePrimary,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),

        // Optional first tea review card
        Card(
          child: Column(
            children: <Widget>[
              SwitchListTile(
                value: viewModel.includeTeaReview,
                onChanged: viewModel.setIncludeTeaReview,
                activeThumbColor: AppColors.springPrimary,
                title: Text(
                  'Добавить первый отзыв о чае',
                  style: textTheme.titleSmall,
                ),
                subtitle: Text(
                  'Как раскрылся чай на воде из этого родника',
                  style: textTheme.bodySmall,
                ),
              ),
              if (viewModel.includeTeaReview) ...<Widget>[
                const Divider(),
                Padding(
                  padding: AppSpacing.cardPadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Text('Категория чая', style: textTheme.labelLarge),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: <Widget>[
                          for (final cat in TeaCategory.nineCoreCategories)
                            ChoiceChip(
                              label: Text(cat.label),
                              selected: viewModel.teaCategory == cat,
                              onSelected: (_) => viewModel.setTeaCategory(cat),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Text('Как раскрылся на воде', style: textTheme.labelLarge),
                      const SizedBox(height: AppSpacing.xs),
                      Wrap(
                        spacing: AppSpacing.xs,
                        runSpacing: AppSpacing.xs,
                        children: <Widget>[
                          for (final rating in TeaRating.values)
                            ChoiceChip(
                              label: Text(rating.label),
                              selected: viewModel.teaRating == rating,
                              onSelected: (_) => viewModel.setTeaRating(rating),
                            ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      TextField(
                        controller: teaNameController,
                        onChanged: viewModel.setTeaName,
                        maxLength: 120,
                        decoration: InputDecoration(
                          labelText: 'Сорт чая (необязательно)',
                          hintText: 'Например: Те Гуань Инь или Шу пуэр',
                          filled: true,
                          fillColor: AppColors.bgCanvas,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              AppSpacing.radiusMd,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      TextField(
                        controller: teaReviewNotesController,
                        onChanged: viewModel.setTeaReviewNotes,
                        maxLines: 2,
                        maxLength: 500,
                        decoration: InputDecoration(
                          labelText: 'Впечатления (необязательно)',
                          filled: true,
                          fillColor: AppColors.bgCanvas,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              AppSpacing.radiusMd,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _HeatOptionCard extends StatelessWidget {
  const _HeatOptionCard({
    required this.level,
    required this.isSelected,
    required this.onTap,
  });

  final HeatLevel level;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent =
        level.requiresFireReminder ? AppColors.warning : AppColors.spotPrimary;

    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: isSelected,
        child: Material(
          color: isSelected
              ? (level.requiresFireReminder
                  ? AppColors.warningSoft
                  : AppColors.spotSoft)
              : AppColors.surfacePrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            side: BorderSide(
              color: isSelected ? accent : AppColors.borderSubtle,
              width: isSelected ? 1.6 : 1,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  children: <Widget>[
                    Icon(
                      isSelected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: isSelected ? accent : AppColors.textMuted,
                      size: 20,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    Expanded(
                      child: Text(
                        level.label,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight:
                                  isSelected ? FontWeight.w600 : FontWeight.w400,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
