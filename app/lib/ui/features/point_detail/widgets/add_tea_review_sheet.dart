import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:material_ui/material_ui.dart';

/// Input result returned by [AddTeaReviewSheet].
final class TeaReviewDraft {
  const TeaReviewDraft({
    required this.teaCategory,
    required this.rating,
    this.teaName,
    this.notes,
  });

  final TeaCategory teaCategory;
  final TeaRating rating;
  final String? teaName;
  final String? notes;
}

/// Modal sheet for adding a tea pairing review on a spring's water across the
/// 9 Chinese tea categories.
class AddTeaReviewSheet extends StatefulWidget {
  const AddTeaReviewSheet({super.key});

  static Future<TeaReviewDraft?> show(BuildContext context) {
    return showModalBottomSheet<TeaReviewDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => const AddTeaReviewSheet(),
    );
  }

  @override
  State<AddTeaReviewSheet> createState() => _AddTeaReviewSheetState();
}

class _AddTeaReviewSheetState extends State<AddTeaReviewSheet> {
  TeaCategory _category = TeaCategory.lightOolong;
  TeaRating _rating = TeaRating.excellent;
  final TextEditingController _teaNameController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();

  @override
  void dispose() {
    _teaNameController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _submit() {
    Navigator.of(context).pop(
      TeaReviewDraft(
        teaCategory: _category,
        rating: _rating,
        teaName: _teaNameController.text.trim().isEmpty
            ? null
            : _teaNameController.text.trim(),
        notes: _notesController.text.trim().isEmpty
            ? null
            : _notesController.text.trim(),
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
                    child: Text(
                      'Отзыв о заваривании чая',
                      style: textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    tooltip: 'Закрыть',
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              Text('Категория чая', style: textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: <Widget>[
                  for (final cat in TeaCategory.nineCoreCategories)
                    ChoiceChip(
                      label: Text(cat.label),
                      selected: _category == cat,
                      onSelected: (_) => setState(() => _category = cat),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Text('Как раскрылся на воде', style: textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.xs,
                runSpacing: AppSpacing.xs,
                children: <Widget>[
                  for (final rating in TeaRating.values)
                    ChoiceChip(
                      label: Text(rating.label),
                      selected: _rating == rating,
                      onSelected: (_) => setState(() => _rating = rating),
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _teaNameController,
                maxLength: 120,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Сорт чая (необязательно)',
                  hintText: 'Например: Дяньхун или Лунцзин',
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
                  labelText: 'Комментарий о вкусе (необязательно)',
                  hintText: 'Сладость, аромат, стойкость к проливам...',
                  filled: true,
                  fillColor: AppColors.bgCanvas,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              FilledButton.icon(
                onPressed: _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.springPrimary,
                ),
                icon: const Icon(Icons.local_cafe_rounded, size: 20),
                label: const Text('Сохранить отзыв'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
