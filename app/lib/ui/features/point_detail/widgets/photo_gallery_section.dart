import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Swipeable photo gallery with counter badge (`1 / N`), full-screen zoomable
/// viewer, and one-tap «Добавить фото» action.
class PhotoGallerySection extends StatefulWidget {
  const PhotoGallerySection({
    required this.photos,
    required this.isUploading,
    required this.isDemoPoint,
    required this.onPickSource,
    required this.onDeleteOwnPhoto,
    this.uploadProgressText,
    this.isModerator = false,
    super.key,
  });

  final List<PointPhoto> photos;
  final bool isUploading;
  final bool isDemoPoint;
  final Future<void> Function(ImageSource source) onPickSource;
  final Future<void> Function(PointPhoto photo) onDeleteOwnPhoto;
  final String? uploadProgressText;
  final bool isModerator;

  @override
  State<PhotoGallerySection> createState() => _PhotoGallerySectionState();
}

class _PhotoGallerySectionState extends State<PhotoGallerySection> {
  final PageController _pageController = PageController();
  int _currentIndex = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _chooseSource() async {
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
                  'Добавить фото к точке',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'В галерее можно выбрать сразу до 5 снимков. EXIF и GPS-метки удаляются автоматически.',
                style: Theme.of(sheetContext).textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                onPressed: () =>
                    Navigator.of(sheetContext).pop(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_rounded, size: 20),
                label: const Text('Выбрать из галереи (до 5 фото)'),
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

    if (source != null) {
      await widget.onPickSource(source);
    }
  }

  void _openFullScreenViewer(PointPhoto photo) {
    final fullUrl = AppEnv.publicPhotoUrl(photo.fullPath);
    if (fullUrl == null) {
      return;
    }

    showDialog<void>(
      context: context,
      barrierColor: Colors.black.withValues(alpha: 0.92),
      builder: (dialogContext) => Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: SafeArea(
          child: Stack(
            children: <Widget>[
              Center(
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4.0,
                  child: Image.network(
                    fullUrl,
                    fit: BoxFit.contain,
                    semanticLabel: photo.authorName != null
                        ? 'Фотография точки, автор ${photo.authorName}'
                        : 'Фотография точки',
                    errorBuilder: (context, _, _) => Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(
                          Icons.broken_image_outlined,
                          size: 48,
                          color: AppColors.surfacePrimary,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Text(
                          'Не удалось загрузить фотографию',
                          style: Theme.of(dialogContext)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(color: AppColors.surfacePrimary),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: AppSpacing.xs,
                right: AppSpacing.xs,
                child: IconButton(
                  autofocus: true,
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  tooltip: 'Закрыть просмотр фото',
                  icon: Container(
                    padding: const EdgeInsets.all(AppSpacing.xs),
                    decoration: BoxDecoration(
                      color: AppColors.offlineBarBg.withValues(alpha: 0.85),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.close_rounded,
                      color: AppColors.surfacePrimary,
                      size: 24,
                    ),
                  ),
                ),
              ),
              if (photo.authorName != null)
                Positioned(
                  left: AppSpacing.md,
                  right: AppSpacing.md,
                  bottom: AppSpacing.md,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                      vertical: AppSpacing.xs,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.offlineBarBg.withValues(alpha: 0.85),
                      borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                    ),
                    child: Text(
                      'Автор фото: ${photo.authorName}',
                      style: Theme.of(dialogContext).textTheme.bodyMedium?.copyWith(
                            color: AppColors.surfacePrimary,
                          ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final photos = widget.photos;

    if (photos.isEmpty) {
      final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 18;
      final addBtn = OutlinedButton(
        onPressed: widget.isUploading ? null : _chooseSource,
        child: widget.isUploading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  semanticsLabel: 'Загрузка фотографии',
                ),
              )
            : const Text('Добавить'),
      );

      return Card(
        child: Padding(
          padding: AppSpacing.cardPadding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSecondary,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                    ),
                    child: const Icon(
                      Icons.photo_camera_outlined,
                      color: AppColors.textSecondary,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('Фотографий пока нет', style: textTheme.titleSmall),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          widget.isDemoPoint
                              ? 'Живые фото доступны для точек в облачной базе.'
                              : 'Добавьте первый снимок этого места или источника.',
                          style: textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (!widget.isDemoPoint && !isLargeText) ...<Widget>[
                    const SizedBox(width: AppSpacing.xs),
                    addBtn,
                  ],
                ],
              ),
              if (!widget.isDemoPoint && isLargeText) ...<Widget>[
                const SizedBox(height: AppSpacing.sm),
                addBtn,
              ],
            ],
          ),
        ),
      );
    }

    final safeIndex = _currentIndex.clamp(0, photos.length - 1);
    final currentPhoto = photos[safeIndex];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
          child: SizedBox(
            height: 224,
            child: Stack(
              children: <Widget>[
                PageView.builder(
                  controller: _pageController,
                  itemCount: photos.length,
                  onPageChanged: (idx) => setState(() => _currentIndex = idx),
                  itemBuilder: (context, index) {
                    final photo = photos[index];
                    final url = AppEnv.publicPhotoUrl(photo.fullPath) ??
                        AppEnv.publicPhotoUrl(photo.thumbPath);
                    return Semantics(
                      container: true,
                      button: true,
                      image: true,
                      label:
                          'Фотография ${index + 1} из ${photos.length}'
                          '${photo.authorName != null ? ', автор ${photo.authorName}' : ''}',
                      onTapHint: 'открыть на весь экран',
                      child: Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: () => _openFullScreenViewer(photo),
                          child: ExcludeSemantics(
                            child: url != null
                                ? Image.network(
                                    url,
                                    fit: BoxFit.cover,
                                    width: double.infinity,
                                    height: 224,
                                    errorBuilder: (context, _, _) => Container(
                                      color: AppColors.surfaceSecondary,
                                      alignment: Alignment.center,
                                      child: const Icon(
                                        Icons.image_not_supported_outlined,
                                        size: 36,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                  )
                                : Container(
                                    color: AppColors.surfaceSecondary,
                                    alignment: Alignment.center,
                                    child: const Icon(
                                      Icons.image_outlined,
                                      size: 36,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                if (photos.length > 1 && safeIndex > 0)
                  Positioned(
                    left: AppSpacing.xxs,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IconButton(
                        onPressed: () => _pageController.previousPage(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                        ),
                        tooltip: 'Предыдущее фото',
                        icon: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(
                            color: AppColors.offlineBarBg,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.chevron_left_rounded,
                            size: 20,
                            color: AppColors.surfacePrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                if (photos.length > 1 && safeIndex < photos.length - 1)
                  Positioned(
                    right: AppSpacing.xxs,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IconButton(
                        onPressed: () => _pageController.nextPage(
                          duration: const Duration(milliseconds: 220),
                          curve: Curves.easeOutCubic,
                        ),
                        tooltip: 'Следующее фото',
                        icon: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: const BoxDecoration(
                            color: AppColors.offlineBarBg,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.chevron_right_rounded,
                            size: 20,
                            color: AppColors.surfacePrimary,
                          ),
                        ),
                      ),
                    ),
                  ),
                Positioned(
                  right: AppSpacing.sm,
                  bottom: AppSpacing.sm,
                  child: ExcludeSemantics(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.sm,
                        vertical: AppSpacing.xxs,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.offlineBarBg.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Text(
                        '${safeIndex + 1} / ${photos.length}',
                        style: AppTypography.tabularLabel(
                          fontSize: 12,
                          color: AppColors.surfacePrimary,
                        ),
                      ),
                    ),
                  ),
                ),
                if ((currentPhoto.isMine || widget.isModerator) &&
                    !widget.isDemoPoint)
                  Positioned(
                    top: AppSpacing.xs,
                    right: AppSpacing.xs,
                    child: IconButton(
                      onPressed: () => widget.onDeleteOwnPhoto(currentPhoto),
                      tooltip: currentPhoto.isMine
                          ? 'Удалить своё фото'
                          : 'Удалить фото',
                      icon: Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: AppColors.offlineBarBg.withValues(alpha: 0.82),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.delete_outline_rounded,
                          size: 18,
                          color: AppColors.surfacePrimary,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (!widget.isDemoPoint) ...<Widget>[
          const SizedBox(height: AppSpacing.xs),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: widget.isUploading ? null : _chooseSource,
              icon: widget.isUploading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: ExcludeSemantics(
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  : const Icon(Icons.add_a_photo_outlined, size: 18),
              label: Text(
                widget.isUploading
                    ? (widget.uploadProgressText ?? 'Загрузка...')
                    : 'Добавить фото',
              ),
            ),
          ),
        ],
      ],
    );
  }
}
