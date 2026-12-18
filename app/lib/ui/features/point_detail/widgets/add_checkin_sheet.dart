import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/widgets/nav_icon.dart';
import 'package:bananada/ui/core/widgets/photo_picker_strip.dart';
import 'package:bananada/ui/core/widgets/point_category_icon.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Input result returned by [AddCheckinSheet].
final class CheckinDraft {
  const CheckinDraft({
    this.teaName,
    this.notes,
    this.photo,
  });

  final String? teaName;
  final String? notes;
  final UploadedPhoto? photo;
}

/// Modal sheet (`S02A`) for logging «Я пил здесь чай» with date-only privacy notice.
class AddCheckinSheet extends StatefulWidget {
  const AddCheckinSheet({
    required this.photoUploadService,
    required this.accessToken,
    super.key,
  });

  final PhotoUploadService photoUploadService;
  final String? accessToken;

  static Future<CheckinDraft?> show(
    BuildContext context, {
    required PhotoUploadService photoUploadService,
    required String? accessToken,
  }) {
    return showModalBottomSheet<CheckinDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => AddCheckinSheet(
        photoUploadService: photoUploadService,
        accessToken: accessToken,
      ),
    );
  }

  @override
  State<AddCheckinSheet> createState() => _AddCheckinSheetState();
}

class _AddCheckinSheetState extends State<AddCheckinSheet> {
  final TextEditingController _teaController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  UploadedPhoto? _photo;
  bool _isUploading = false;
  String? _error;

  @override
  void dispose() {
    _teaController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    setState(() {
      _isUploading = true;
      _error = null;
    });
    try {
      final uploaded = await widget.photoUploadService.pickAndUpload(
        source: source,
        accessToken: widget.accessToken,
      );
      if (mounted && uploaded != null) {
        setState(() => _photo = uploaded);
      }
    } on PhotoUploadException catch (error) {
      if (mounted) {
        setState(() => _error = error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _isUploading = false);
      }
    }
  }

  void _submit() {
    Navigator.of(context).pop(
      CheckinDraft(
        teaName: _teaController.text.trim().isEmpty
            ? null
            : _teaController.text.trim(),
        notes: _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
        photo: _photo,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final viewInsets = MediaQuery.viewInsetsOf(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: viewInsets.bottom),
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
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text('Я пил здесь чай', style: textTheme.titleLarge),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Закрыть',
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: AppColors.bgCanvas,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.privacy_tip_outlined,
                      size: 18,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Text(
                        'Для приватности в ленте показывается только дата без часов и минут.',
                        style: textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _teaController,
                maxLength: 120,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Какой чай заваривали (необязательно)',
                  hintText: 'Например: Шу пуэр или Да Хун Пао',
                  filled: true,
                  fillColor: AppColors.bgCanvas,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              TextField(
                controller: _notesController,
                maxLines: 3,
                maxLength: 600,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Заметка (необязательно)',
                  hintText: 'Атмосфера, погода, состояние места...',
                  filled: true,
                  fillColor: AppColors.bgCanvas,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              PhotoPickerStrip(
                photos: _photo != null ? <UploadedPhoto>[_photo!] : const <UploadedPhoto>[],
                maxPhotos: 1,
                isUploading: _isUploading,
                onPickSource: _pickPhoto,
                onRemoveAt: (_) => setState(() => _photo = null),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: AppSpacing.sm),
                Semantics(
                  container: true,
                  liveRegion: true,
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
                          _error!,
                          style: textTheme.bodySmall
                              ?.copyWith(color: AppColors.dangerDark),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                onPressed: _isUploading ? null : _submit,
                icon: const NavSvgIcon(
                  assetPath: PointCategoryIcon.teaSpotSvgAsset,
                  size: 20,
                  color: AppColors.surfacePrimary,
                ),
                label: const Text('Отметиться'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
