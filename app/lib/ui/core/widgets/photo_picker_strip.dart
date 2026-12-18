import 'dart:math' as math;

import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Reusable multi-photo picker & preview strip (`maxPhotos` default 5).
///
/// Opens a clean Camera / Gallery chooser, renders local or remote WebP
/// thumbnails, shows upload progress, and provides `>= 48dp` remove buttons.
class PhotoPickerStrip extends StatelessWidget {
  const PhotoPickerStrip({
    required this.photos,
    required this.onPickSource,
    required this.onRemoveAt,
    this.maxPhotos = 5,
    this.isUploading = false,
    this.helperText,
    super.key,
  });

  final List<UploadedPhoto> photos;
  final Future<void> Function(ImageSource source) onPickSource;
  final ValueChanged<int> onRemoveAt;
  final int maxPhotos;
  final bool isUploading;
  final String? helperText;

  Future<void> _openSourceSheet(BuildContext context) async {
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
                  'Добавить фотографию',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'EXIF и GPS-метки снимка автоматически удаляются перед сохранением.',
                style: Theme.of(sheetContext).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                onPressed: () => Navigator.of(sheetContext).pop(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_rounded, size: 20),
                label: const Text('Снять на камеру'),
              ),
              const SizedBox(height: AppSpacing.sm),
              OutlinedButton.icon(
                onPressed: () =>
                    Navigator.of(sheetContext).pop(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined, size: 20),
                label: const Text('Выбрать из галереи'),
              ),
            ],
          ),
        ),
      ),
    );

    if (source != null) {
      await onPickSource(source);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final canAddMore = photos.length < maxPhotos && !isUploading;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xxs,
          children: <Widget>[
            Text(
              'Фотографии (${photos.length}/$maxPhotos)',
              style: textTheme.titleSmall,
            ),
            Text(
              'EXIF очищается',
              style: textTheme.bodySmall?.copyWith(color: AppColors.textMuted),
            ),
          ],
        ),
        if (helperText != null) ...<Widget>[
          const SizedBox(height: AppSpacing.xxs),
          Text(helperText!, style: textTheme.bodySmall),
        ],
        const SizedBox(height: AppSpacing.xs),
        Builder(
          builder: (context) {
            final scaledLabel = MediaQuery.textScalerOf(context).scale(12);
            final tileHeight = math.max(108.0, 64.0 + scaledLabel * 3.0);
            final addWidth = math.max(112.0, 64.0 + scaledLabel * 3.4);

            return SizedBox(
              height: tileHeight,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: <Widget>[
                  for (var i = 0; i < photos.length; i++) ...<Widget>[
                    _PhotoThumbTile(
                      photo: photos[i],
                      index: i,
                      onRemove: () => onRemoveAt(i),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  if (isUploading) ...<Widget>[
                    Container(
                      width: addWidth,
                      height: tileHeight - 4,
                      padding: const EdgeInsets.all(AppSpacing.xs),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSecondary,
                        borderRadius:
                            BorderRadius.circular(AppSpacing.radiusMd),
                        border: Border.all(color: AppColors.borderSubtle),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: <Widget>[
                          const SizedBox(
                            width: 24,
                            height: 24,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.2,
                              color: AppColors.spotPrimary,
                              semanticsLabel: 'Загрузка фотографии',
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          Text(
                            'Загрузка...',
                            textAlign: TextAlign.center,
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xs),
                  ],
                  if (canAddMore)
                    Semantics(
                      button: true,
                      label: 'Добавить фото',
                      excludeSemantics: true,
                      child: Material(
                        color: AppColors.bgCanvas,
                        shape: RoundedRectangleBorder(
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          side: const BorderSide(
                            color: AppColors.borderInteractive,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => _openSourceSheet(context),
                          child: SizedBox(
                            width: addWidth,
                            height: tileHeight - 4,
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.xs),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: <Widget>[
                                  const Icon(
                                    Icons.add_a_photo_outlined,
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
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}

class _PhotoThumbTile extends StatelessWidget {
  const _PhotoThumbTile({
    required this.photo,
    required this.index,
    required this.onRemove,
  });

  final UploadedPhoto photo;
  final int index;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final remoteUrl =
        photo.publicThumbUrl ?? AppEnv.publicPhotoUrl(photo.thumbPath);

    Widget image;
    if (photo.localPreviewBytes != null) {
      image = Image.memory(
        photo.localPreviewBytes!,
        width: 96,
        height: 96,
        fit: BoxFit.cover,
        semanticLabel: 'Загруженное фото ${index + 1}',
      );
    } else if (remoteUrl != null) {
      image = Image.network(
        remoteUrl,
        width: 96,
        height: 96,
        fit: BoxFit.cover,
        semanticLabel: 'Загруженное фото ${index + 1}',
        errorBuilder: (context, _, _) => const _PhotoPlaceholder(),
      );
    } else {
      image = const _PhotoPlaceholder();
    }

    return SizedBox(
      width: 104,
      height: 104,
      child: Stack(
        children: <Widget>[
          Positioned(
            left: 0,
            bottom: 0,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.borderSubtle),
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
                child: image,
              ),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: SizedBox(
              width: 48,
              height: 48,
              child: IconButton(
                onPressed: onRemove,
                tooltip: 'Удалить фото ${index + 1}',
                alignment: Alignment.topRight,
                padding: EdgeInsets.zero,
                icon: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: AppColors.offlineBarBg.withValues(alpha: 0.88),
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
    );
  }
}

class _PhotoPlaceholder extends StatelessWidget {
  const _PhotoPlaceholder();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 100,
      height: 100,
      color: AppColors.surfaceSecondary,
      child: const Icon(
        Icons.image_outlined,
        color: AppColors.textMuted,
      ),
    );
  }
}
