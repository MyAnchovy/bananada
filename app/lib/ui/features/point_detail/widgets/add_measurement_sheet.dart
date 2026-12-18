import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/features/point_create/view_models/create_point_view_model.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Draft data returned by [AddMeasurementSheet] (`S03A`).
final class MeasurementDraft {
  const MeasurementDraft({
    this.ppm,
    this.ph,
    this.tasteTags = const <String>[],
    this.notes,
  });

  final int? ppm;
  final double? ph;
  final List<String> tasteTags;
  final String? notes;
}

/// Modal sheet (`S03A`) for submitting a spring water measurement (PPM/pH optional).
class AddMeasurementSheet extends StatefulWidget {
  const AddMeasurementSheet({super.key});

  static Future<MeasurementDraft?> show(BuildContext context) {
    return showModalBottomSheet<MeasurementDraft>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => const AddMeasurementSheet(),
    );
  }

  @override
  State<AddMeasurementSheet> createState() => _AddMeasurementSheetState();
}

class _AddMeasurementSheetState extends State<AddMeasurementSheet> {
  final TextEditingController _ppmController = TextEditingController();
  final TextEditingController _phController = TextEditingController();
  final TextEditingController _notesController = TextEditingController();
  final Set<String> _tasteTags = <String>{};
  String? _error;

  @override
  void dispose() {
    _ppmController.dispose();
    _phController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _submit() {
    int? ppm;
    double? ph;

    final rawPpm = _ppmController.text.trim();
    if (rawPpm.isNotEmpty) {
      ppm = int.tryParse(rawPpm);
      if (ppm == null || ppm < 0 || ppm > 2000) {
        setState(() => _error = 'PPM должен быть целым числом от 0 до 2000.');
        return;
      }
    }

    final rawPh = _phController.text.trim().replaceAll(',', '.');
    if (rawPh.isNotEmpty) {
      ph = double.tryParse(rawPh);
      if (ph == null || ph < 4.0 || ph > 10.0) {
        setState(() => _error = 'pH должен быть числом от 4.0 до 10.0.');
        return;
      }
    }

    final notes = _notesController.text.trim();
    if (ppm == null && ph == null && _tasteTags.isEmpty && notes.isEmpty) {
      setState(
        () => _error = 'Заполните хотя бы одно поле: PPM, pH, вкус или заметку.',
      );
      return;
    }

    Navigator.of(context).pop(
      MeasurementDraft(
        ppm: ppm,
        ph: ph,
        tasteTags: _tasteTags.toList(growable: false),
        notes: notes.isEmpty ? null : notes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 18;
    final ppmField = TextField(
      controller: _ppmController,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.next,
      inputFormatters: <TextInputFormatter>[
        FilteringTextInputFormatter.digitsOnly,
      ],
      decoration: InputDecoration(
        labelText: 'PPM (0..2000)',
        hintText: '64',
        filled: true,
        fillColor: AppColors.bgCanvas,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
      ),
    );
    final phField = TextField(
      controller: _phController,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
        labelText: 'pH (4.0..10.0)',
        hintText: '7.1',
        filled: true,
        fillColor: AppColors.bgCanvas,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
        ),
      ),
    );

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
                      'Добавить замер воды',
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
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Прибор не обязателен: можно отметить только вкус воды и наблюдения.',
                style: textTheme.bodySmall,
              ),
              const SizedBox(height: AppSpacing.md),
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
                      selected: _tasteTags.contains(tag),
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _tasteTags.add(tag);
                          } else {
                            _tasteTags.remove(tag);
                          }
                        });
                      },
                    ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              TextField(
                controller: _notesController,
                maxLines: 3,
                maxLength: 500,
                decoration: InputDecoration(
                  labelText: 'Заметка (необязательно)',
                  hintText: 'Прозрачность, напор, температура, осадок...',
                  filled: true,
                  fillColor: AppColors.bgCanvas,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  ),
                ),
              ),
              if (_error != null) ...<Widget>[
                const SizedBox(height: AppSpacing.xs),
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
                onPressed: _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.springPrimary,
                ),
                icon: const Icon(Icons.water_drop_rounded, size: 20),
                label: const Text('Сохранить замер'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
