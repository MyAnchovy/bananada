import 'dart:math' as math;

import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:bananada/ui/features/point_edit/view_models/edit_point_view_model.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Full-screen editor (`/point/:id/edit`) for updating title, description,
/// public/private visibility, photos (batch add, cover selection, delete),
/// and category-specific attributes of a tea spot or spring.
class EditPointScreen extends StatefulWidget {
  const EditPointScreen({
    required this.initialDetail,
    required this.mapViewModel,
    required this.authViewModel,
    required this.pointRepository,
    required this.photoUploadService,
    super.key,
  });

  final PointDetail initialDetail;
  final MapViewModel mapViewModel;
  final AuthViewModel authViewModel;
  final PointRepository pointRepository;
  final PhotoUploadService photoUploadService;

  @override
  State<EditPointScreen> createState() => _EditPointScreenState();
}

class _EditPointScreenState extends State<EditPointScreen> {
  late final EditPointViewModel _viewModel;
  late final TextEditingController _titleController;
  late final TextEditingController _descriptionController;

  @override
  void initState() {
    super.initState();
    final trust = widget.authViewModel.profile?.trustLevel;
    final isModerator =
        trust == TrustLevel.keeper || trust == TrustLevel.admin;
    _viewModel = EditPointViewModel(
      initialDetail: widget.initialDetail,
      isModerator: isModerator,
      pointRepository: widget.pointRepository,
      photoUploadService: widget.photoUploadService,
    );
    _titleController = TextEditingController(text: _viewModel.title);
    _descriptionController =
        TextEditingController(text: _viewModel.description);
  }

  @override
  void dispose() {
    _viewModel.dispose();
    _titleController.dispose();
    _descriptionController.dispose();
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

  Future<void> _openPhotoSourceSheet() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm,
            AppSpacing.md,
            AppSpacing.xl,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.borderStrong,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Semantics(
                header: true,
                child: Text(
                  'Добавить фотографии',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'В галерее можно выбрать сразу до ${EditPointViewModel.maxGalleryBatch} снимков. EXIF и GPS-метки удаляются автоматически.',
                style: Theme.of(sheetContext).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                onPressed: () =>
                    Navigator.of(sheetContext).pop(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_rounded, size: 20),
                label: const Text(
                  'Выбрать из галереи (до ${EditPointViewModel.maxGalleryBatch} фото)',
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: () =>
                    Navigator.of(sheetContext).pop(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined, size: 20),
                label: const Text('Снять на камеру'),
              ),
            ],
          ),
        ),
      ),
    );

    if (source == null || !mounted) {
      return;
    }

    final outcome = await _viewModel.uploadPhotos(
      source: source,
      accessToken: widget.authViewModel.accessToken,
    );
    if (!mounted) {
      return;
    }
    if (outcome.error != null) {
      _showSnack(outcome.error!);
    } else if (outcome.addedCount == 1) {
      _showSnack('Фотография добавлена.');
    } else if (outcome.addedCount > 1) {
      _showSnack('Добавлено фотографий: ${outcome.addedCount}.');
    }
  }

  Future<void> _confirmAndDeletePhoto(PointPhoto photo) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Удалить фотографию?'),
        content: const Text('Снимок будет скрыт из галереи точки.'),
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
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }

    final err = await _viewModel.deletePhoto(photo);
    if (err != null) {
      _showSnack(err);
    } else {
      _showSnack('Фотография удалена.');
    }
  }

  Future<void> _handleSetCover(PointPhoto photo) async {
    final err = await _viewModel.setCoverPhoto(photo);
    if (err != null) {
      _showSnack(err);
    } else {
      _showSnack('Обложка карточки обновлена.');
    }
  }

  Future<void> _handleSave() async {
    final updatedPoint = await _viewModel.save();
    if (!mounted) {
      return;
    }
    if (updatedPoint == null) {
      final err = _viewModel.errorMessage;
      if (err != null) {
        _showSnack(err);
      }
      return;
    }

    widget.mapViewModel.insertOrUpdateLocalPoint(updatedPoint);
    widget.mapViewModel.loadMyPrivatePoints(widget.pointRepository);
    widget.mapViewModel.loadPoints(
      minLng: (updatedPoint.lng - 0.5).clamp(-180.0, 180.0),
      minLat: (updatedPoint.lat - 0.5).clamp(-85.0, 85.0),
      maxLng: (updatedPoint.lng + 0.5).clamp(-180.0, 180.0),
      maxLat: (updatedPoint.lat + 0.5).clamp(-85.0, 85.0),
    );

    _showSnack('Изменения сохранены.');
    context.pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final isSpring = _viewModel.category == PointCategory.spring;
    final accent = isSpring ? AppColors.springPrimary : AppColors.spotPrimary;

    return ListenableBuilder(
      listenable: _viewModel,
      builder: (context, _) {
        final textTheme = Theme.of(context).textTheme;
        final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 18;
        final busy = _viewModel.isSaving ||
            _viewModel.isUploadingPhoto ||
            _viewModel.isMutatingPhoto;

        return PopScope<bool>(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) {
              context.pop(_viewModel.photosMutated);
            }
          },
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Редактировать точку'),
              leading: IconButton(
                onPressed: () => context.pop(_viewModel.photosMutated),
                tooltip: 'Назад',
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            ),
            body: ListView(
              padding: AppSpacing.screenListPadding,
              children: <Widget>[
                // Title
                TextField(
                  controller: _titleController,
                  onChanged: _viewModel.setTitle,
                  maxLength: 120,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Название точки',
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
                  controller: _descriptionController,
                  onChanged: _viewModel.setDescription,
                  maxLines: 4,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: 'Описание и как подойти',
                    hintText:
                        'Ориентир, состояние тропы, вид, особенности подхода...',
                    filled: true,
                    fillColor: AppColors.surfacePrimary,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.md),

                // Visibility switch
                Semantics(
                  header: true,
                  child: Text('Кто увидит точку', style: textTheme.titleSmall),
                ),
                const SizedBox(height: AppSpacing.xs),
                if (_viewModel.canToggleVisibility) ...<Widget>[
                  if (isLargeText)
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: <Widget>[
                        ChoiceChip(
                          label: const Text('Публичная'),
                          selected: !_viewModel.isPrivate,
                          onSelected: (_) => _viewModel.setPrivate(false),
                        ),
                        ChoiceChip(
                          label: const Text('Только мне'),
                          selected: _viewModel.isPrivate,
                          onSelected: (_) => _viewModel.setPrivate(true),
                        ),
                      ],
                    )
                  else
                    SegmentedButton<bool>(
                      showSelectedIcon: false,
                      segments: const <ButtonSegment<bool>>[
                        ButtonSegment<bool>(
                          value: false,
                          icon: Icon(Icons.public_rounded, size: 18),
                          label: Text('Публичная'),
                        ),
                        ButtonSegment<bool>(
                          value: true,
                          icon: Icon(Icons.lock_outline_rounded, size: 18),
                          label: Text('Только мне'),
                        ),
                      ],
                      selected: <bool>{_viewModel.isPrivate},
                      onSelectionChanged: (sel) =>
                          _viewModel.setPrivate(sel.first),
                    ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    _viewModel.isPrivate
                        ? 'Личная точка видна только вам в разделе «Офлайн» и на вашей карте.'
                        : 'Публичная точка видна всем участникам на общей карте.',
                    style: textTheme.bodySmall,
                  ),
                ] else
                  Container(
                    padding: const EdgeInsets.all(AppSpacing.sm),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSecondary,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: Text(
                      widget.initialDetail.point.isVerifiedBy8Cha
                          ? 'Точки, одобренные Восьмой\u00A0чашей, остаются публичными для сообщества.'
                          : 'Переводить точку между публичной и личной может только её автор.',
                      style: textTheme.bodySmall,
                    ),
                  ),
                const SizedBox(height: AppSpacing.md),

                // Photos management section
                _buildPhotoManager(context),
                const SizedBox(height: AppSpacing.md),

                // Category-specific attributes
                if (_viewModel.category == PointCategory.spot)
                  _buildSpotFields(context)
                else if (_viewModel.category == PointCategory.spring)
                  _buildSpringFields(context),

                if (_viewModel.errorMessage != null) ...<Widget>[
                  const SizedBox(height: AppSpacing.md),
                  Semantics(
                    container: true,
                    liveRegion: true,
                    child: Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.dangerSoft,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusMd),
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
                              _viewModel.errorMessage!,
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
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              child: DecoratedBox(
                decoration: const BoxDecoration(
                  color: AppColors.surfacePrimary,
                  border: Border(
                    top: BorderSide(color: AppColors.borderSubtle),
                  ),
                ),
                child: Padding(
                  padding: AppSpacing.sheetFooterPadding,
                  child: FilledButton.icon(
                    onPressed: busy ? null : _handleSave,
                    style: FilledButton.styleFrom(backgroundColor: accent),
                    icon: _viewModel.isSaving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: ExcludeSemantics(
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          )
                        : const Icon(Icons.check_rounded, size: 20),
                    label: Text(
                      _viewModel.isSaving
                          ? 'Сохранение...'
                          : 'Сохранить изменения',
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPhotoManager(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final photos = _viewModel.photos;
    final scaledLabel = MediaQuery.textScalerOf(context).scale(12);
    final tileHeight = math.max(124.0, 82.0 + scaledLabel * 3.0);
    final addWidth = math.max(114.0, 66.0 + scaledLabel * 3.4);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xxs,
          children: <Widget>[
            Semantics(
              header: true,
              child: Text(
                'Фотографии (${photos.length})',
                style: textTheme.titleSmall,
              ),
            ),
            Text(
              'Нажмите звёздочку для смены обложки',
              style: textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        SizedBox(
          height: tileHeight,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: <Widget>[
              for (var i = 0; i < photos.length; i++) ...<Widget>[
                _EditablePhotoTile(
                  photo: photos[i],
                  index: i,
                  isCover: i == 0,
                  canEdit: _viewModel.canEditPhoto(photos[i]) &&
                      !_viewModel.isMutatingPhoto,
                  onSetCover: () => _handleSetCover(photos[i]),
                  onDelete: () => _confirmAndDeletePhoto(photos[i]),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              if (_viewModel.isUploadingPhoto) ...<Widget>[
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Container(
                    width: addWidth,
                    height: tileHeight - 4,
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSecondary,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: <Widget>[
                        const SizedBox(
                          width: 24,
                          height: 24,
                          child: ExcludeSemantics(
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: AppColors.spotPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Flexible(
                          child: Text(
                            _viewModel.uploadProgressText ?? 'Загрузка...',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
              ] else
                Semantics(
                  container: true,
                  button: true,
                  label: 'Добавить фотографии к точке',
                  child: Material(
                    color: AppColors.bgCanvas,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                      side: const BorderSide(
                        color: AppColors.borderInteractive,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _viewModel.isMutatingPhoto
                          ? null
                          : _openPhotoSourceSheet,
                      child: ExcludeSemantics(
                        child: SizedBox(
                          width: addWidth,
                          height: tileHeight - 4,
                          child: Padding(
                            padding: const EdgeInsets.all(AppSpacing.xs),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: <Widget>[
                                const Icon(
                                  Icons.add_photo_alternate_outlined,
                                  color: AppColors.spotPrimary,
                                  size: 24,
                                ),
                                const SizedBox(height: AppSpacing.xxs),
                                Text(
                                  'Добавить фото',
                                  textAlign: TextAlign.center,
                                  style: textTheme.labelSmall?.copyWith(
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSpotFields(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text('Приготовление кипятка', style: textTheme.titleSmall),
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final level in HeatLevel.values) ...<Widget>[
          _EditRadioCard(
            label: level.label,
            isSelected: _viewModel.heatLevel == level,
            accent: level.requiresFireReminder
                ? AppColors.warning
                : AppColors.spotPrimary,
            softBg: level.requiresFireReminder
                ? AppColors.warningSoft
                : AppColors.spotSoft,
            onTap: () => _viewModel.setHeatLevel(level),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        if (_viewModel.heatLevel.requiresFireReminder)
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

        Semantics(
          header: true,
          child: Text('Атмосфера и тишина', style: textTheme.titleSmall),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: <Widget>[
            for (final level in SilenceLevel.values)
              ChoiceChip(
                label: Text(level.label),
                selected: _viewModel.silenceLevel == level,
                onSelected: (_) => _viewModel.setSilenceLevel(level),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        Semantics(
          header: true,
          child: Text('Ландшафт', style: textTheme.titleSmall),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: <Widget>[
            for (final kind in SpotLocationKind.values)
              ChoiceChip(
                label: Text(kind.label),
                selected: _viewModel.locationKind == kind,
                onSelected: (_) => _viewModel.setLocationKind(kind),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        Semantics(
          header: true,
          child: Text('Удобства на месте', style: textTheme.titleSmall),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: <Widget>[
            FilterChip(
              label: const Text('Стол'),
              selected: _viewModel.hasTable,
              onSelected: (_) => _viewModel.toggleTable(),
            ),
            FilterChip(
              label: const Text('Лавочки'),
              selected: _viewModel.hasBench,
              onSelected: (_) => _viewModel.toggleBench(),
            ),
            FilterChip(
              label: const Text('Навес'),
              selected: _viewModel.hasShelter,
              onSelected: (_) => _viewModel.toggleShelter(),
            ),
            FilterChip(
              label: const Text('Защита от ветра'),
              selected: _viewModel.hasWindProtection,
              onSelected: (_) => _viewModel.toggleWindProtection(),
            ),
            FilterChip(
              label: const Text('Родник рядом'),
              selected: _viewModel.hasWaterNearby,
              onSelected: (_) => _viewModel.toggleWaterNearby(),
            ),
            FilterChip(
              label: const Text('Магазин рядом'),
              selected: _viewModel.hasShopNearby,
              onSelected: (_) => _viewModel.toggleShopNearby(),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),

        Semantics(
          header: true,
          child: Text('Сезонность', style: textTheme.titleSmall),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xs,
          children: <Widget>[
            for (final season in SeasonalityKind.values)
              ChoiceChip(
                label: Text(season.label),
                selected: _viewModel.seasonality == season,
                onSelected: (_) => _viewModel.setSeasonality(season),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildSpringFields(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          header: true,
          child: Text(
            'Статус лабораторной проверки (СЭС)',
            style: textTheme.titleSmall,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        for (final status in SesStatus.values) ...<Widget>[
          _EditRadioCard(
            label: status.label,
            isSelected: _viewModel.sesStatus == status,
            accent: status == SesStatus.prohibitedSign
                ? AppColors.dangerDark
                : AppColors.springPrimary,
            softBg: status == SesStatus.prohibitedSign
                ? AppColors.dangerSoft
                : AppColors.springSoft,
            onTap: () => _viewModel.setSesStatus(status),
          ),
          const SizedBox(height: AppSpacing.xs),
        ],
        const SizedBox(height: AppSpacing.xs),
        Container(
          padding: const EdgeInsets.all(AppSpacing.sm),
          decoration: BoxDecoration(
            color: AppColors.surfaceSecondary,
            borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            border: Border.all(color: AppColors.borderSubtle),
          ),
          child: Text(
            'Замеры PPM/pH и отзывы о чае добавляются и удаляются прямо в паспорте воды на карточке родника.',
            style: textTheme.bodySmall?.copyWith(color: AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

class _EditablePhotoTile extends StatelessWidget {
  const _EditablePhotoTile({
    required this.photo,
    required this.index,
    required this.isCover,
    required this.canEdit,
    required this.onSetCover,
    required this.onDelete,
  });

  final PointPhoto photo;
  final int index;
  final bool isCover;
  final bool canEdit;
  final VoidCallback onSetCover;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final url = AppEnv.publicPhotoUrl(photo.thumbPath) ??
        AppEnv.publicPhotoUrl(photo.fullPath);
    final scaledBadge = MediaQuery.textScalerOf(context).scale(11);
    final thumbWidth = math.max(104.0, 52.0 + scaledBadge * 4.8);

    return Align(
      alignment: Alignment.bottomLeft,
      child: SizedBox(
        width: thumbWidth + 8,
        height: 118,
        child: Stack(
          children: <Widget>[
            Positioned(
              left: 0,
              bottom: 0,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: isCover
                          ? AppColors.eighthCupGold
                          : AppColors.borderSubtle,
                      width: isCover ? 2 : 1,
                    ),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                  child: url != null
                      ? Image.network(
                          url,
                          width: thumbWidth,
                          height: 108,
                          fit: BoxFit.cover,
                          semanticLabel: isCover
                              ? 'Обложка точки, фото ${index + 1}'
                              : 'Фотография точки ${index + 1}',
                          errorBuilder: (context, _, _) => Semantics(
                            image: true,
                            label: 'Фотография ${index + 1}, превью недоступно',
                            child: Container(
                              width: thumbWidth,
                              height: 108,
                              color: AppColors.surfaceSecondary,
                              child: const Icon(
                                Icons.image_outlined,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        )
                      : Semantics(
                          image: true,
                          label: 'Фотография ${index + 1}, превью недоступно',
                          child: Container(
                            width: thumbWidth,
                            height: 108,
                            color: AppColors.surfaceSecondary,
                            child: const Icon(
                              Icons.image_outlined,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                ),
              ),
            ),
            if (isCover)
              Positioned(
                left: 4,
                bottom: 4,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: thumbWidth - 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.eighthCupText,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      'Обложка',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: AppColors.surfacePrimary,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                ),
              )
            else if (canEdit)
              Positioned(
                left: 0,
                bottom: 0,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: IconButton(
                    onPressed: onSetCover,
                    tooltip: 'Сделать фото ${index + 1} обложкой',
                    alignment: Alignment.bottomLeft,
                    padding: const EdgeInsets.all(4),
                    icon: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: AppColors.offlineBarBg,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.surfacePrimary,
                          width: 1.5,
                        ),
                      ),
                      child: const Icon(
                        Icons.star_outline_rounded,
                        size: 16,
                        color: AppColors.eighthCupSoft,
                      ),
                    ),
                  ),
                ),
              ),
            if (canEdit)
              Positioned(
                top: 0,
                right: 0,
                child: SizedBox(
                  width: 48,
                  height: 48,
                  child: IconButton(
                    onPressed: onDelete,
                    tooltip: 'Удалить фото ${index + 1}',
                    alignment: Alignment.topRight,
                    padding: EdgeInsets.zero,
                    icon: Container(
                      width: 26,
                      height: 26,
                      decoration: BoxDecoration(
                        color: AppColors.dangerDark,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.surfacePrimary,
                          width: 1.5,
                        ),
                      ),
                      child: const Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: AppColors.surfacePrimary,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EditRadioCard extends StatelessWidget {
  const _EditRadioCard({
    required this.label,
    required this.isSelected,
    required this.accent,
    required this.softBg,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final Color accent;
  final Color softBg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: isSelected,
        child: Material(
          color: isSelected ? softBg : AppColors.surfacePrimary,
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
                        label,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                              color: AppColors.textPrimary,
                              fontWeight: isSelected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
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
