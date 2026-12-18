import 'package:bananada/data/services/photo_upload_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/widgets/photo_picker_strip.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

/// Draft returned by [LogCacheFindSheet] when the user submits a find/search entry.
final class CacheFindDraft {
  const CacheFindDraft({
    required this.actionType,
    this.note,
    this.photo,
  });

  final CacheFindAction actionType;
  final String? note;
  final UploadedPhoto? photo;
}

/// Modal bottom sheet allowing a user to log finding, replenishing, or not
/// finding a tea cache (`public.cache_finds`).
class LogCacheFindSheet extends StatefulWidget {
  const LogCacheFindSheet({
    required this.cacheMode,
    required this.photoUploadService,
    required this.accessToken,
    super.key,
  });

  final CacheMode cacheMode;
  final PhotoUploadService photoUploadService;
  final String? accessToken;

  static Future<CacheFindDraft?> show(
    BuildContext context, {
    required CacheMode cacheMode,
    required PhotoUploadService photoUploadService,
    required String? accessToken,
  }) {
    return showModalBottomSheet<CacheFindDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => LogCacheFindSheet(
        cacheMode: cacheMode,
        photoUploadService: photoUploadService,
        accessToken: accessToken,
      ),
    );
  }

  @override
  State<LogCacheFindSheet> createState() => _LogCacheFindSheetState();
}

class _LogCacheFindSheetState extends State<LogCacheFindSheet> {
  late CacheFindAction _selectedAction;
  final TextEditingController _noteController = TextEditingController();
  UploadedPhoto? _photo;
  bool _isUploading = false;
  String? _errorText;

  List<CacheFindAction> get _availableActions => widget.cacheMode == CacheMode.exchange
      ? const <CacheFindAction>[
          CacheFindAction.foundAndReplenished,
          CacheFindAction.foundAndKept,
          CacheFindAction.foundEmpty,
          CacheFindAction.notFound,
        ]
      : const <CacheFindAction>[
          CacheFindAction.foundAndKept,
          CacheFindAction.foundEmpty,
          CacheFindAction.notFound,
        ];

  @override
  void initState() {
    super.initState();
    _selectedAction = _availableActions.first;
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickPhoto(ImageSource source) async {
    setState(() {
      _isUploading = true;
      _errorText = null;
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
        setState(() => _errorText = error.message);
      }
    } finally {
      if (mounted) {
        setState(() => _isUploading = false);
      }
    }
  }

  void _submit() {
    Navigator.of(context).pop(
      CacheFindDraft(
        actionType: _selectedAction,
        note: _noteController.text.trim().isEmpty
            ? null
            : _noteController.text.trim(),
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
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.sm,
          AppSpacing.md,
          AppSpacing.xl + viewInsets.bottom,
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
                  child: Semantics(
                    header: true,
                    child: Text(
                      'Отметка о поиске тайника',
                      style: textTheme.titleLarge,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: 'Закрыть',
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              'Расскажите сообществу о состоянии тайника (можно оставлять не более 1 отметки в сутки).',
              style: textTheme.bodySmall,
            ),
            const SizedBox(height: AppSpacing.md),

            for (final action in _availableActions) ...<Widget>[
              _ActionRadioRow(
                action: action,
                isSelected: _selectedAction == action,
                onTap: () => setState(() => _selectedAction = action),
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            const SizedBox(height: AppSpacing.sm),

            TextField(
              controller: _noteController,
              maxLines: 3,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Заметка (необязательно)',
                hintText: _selectedAction == CacheFindAction.foundAndReplenished
                    ? 'Что забрали и какой чай положили взамен...'
                    : 'Впечатления от поиска или состояние места...',
                filled: true,
                fillColor: AppColors.surfacePrimary,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),

            PhotoPickerStrip(
              photos: _photo == null
                  ? const <UploadedPhoto>[]
                  : <UploadedPhoto>[_photo!],
              maxPhotos: 1,
              isUploading: _isUploading,
              helperText: 'Необязательное фото находки (EXIF очищается).',
              onPickSource: _pickPhoto,
              onRemoveAt: (_) => setState(() => _photo = null),
            ),

            if (_errorText != null) ...<Widget>[
              const SizedBox(height: AppSpacing.sm),
              Text(
                _errorText!,
                style: textTheme.bodySmall?.copyWith(color: AppColors.dangerDark),
              ),
            ],
            const SizedBox(height: AppSpacing.md),

            FilledButton.icon(
              onPressed: _isUploading ? null : _submit,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.cachePrimary,
              ),
              icon: const Icon(Icons.check_rounded, size: 20),
              label: const Text('Сохранить отметку'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionRadioRow extends StatelessWidget {
  const _ActionRadioRow({
    required this.action,
    required this.isSelected,
    required this.onTap,
  });

  final CacheFindAction action;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = action == CacheFindAction.notFound ||
            action == CacheFindAction.foundEmpty
        ? AppColors.warning
        : AppColors.cachePrimary;
    final softBg = action == CacheFindAction.notFound ||
            action == CacheFindAction.foundEmpty
        ? AppColors.warningSoft
        : AppColors.cacheSoft;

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
                        action.label,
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
