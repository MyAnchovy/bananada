import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:material_ui/material_ui.dart';

/// Emergency safety screen (`S04B`) for suspicious or unsafe objects near a
/// tea cache. Accessible to guests without login.
class EmergencyCacheAlertDialog extends StatefulWidget {
  const EmergencyCacheAlertDialog({
    required this.cachePoint,
    required this.onConfirmHide,
    super.key,
  });

  final MapPoint cachePoint;
  final Future<bool> Function(String? details) onConfirmHide;

  static Future<bool?> show(
    BuildContext context, {
    required MapPoint cachePoint,
    required Future<bool> Function(String? details) onConfirmHide,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (context) => EmergencyCacheAlertDialog(
        cachePoint: cachePoint,
        onConfirmHide: onConfirmHide,
      ),
    );
  }

  @override
  State<EmergencyCacheAlertDialog> createState() =>
      _EmergencyCacheAlertDialogState();
}

class _EmergencyCacheAlertDialogState extends State<EmergencyCacheAlertDialog> {
  final TextEditingController _detailsController = TextEditingController();
  bool _isSubmitting = false;

  @override
  void dispose() {
    _detailsController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _isSubmitting = true);
    final trimmed = _detailsController.text.trim();
    final delivered = await widget.onConfirmHide(
      trimmed.isEmpty ? null : trimmed,
    );
    if (mounted) {
      Navigator.of(context).pop(delivered);
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Dialog(
      insetPadding: AppSpacing.dialogInset,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: AppSpacing.dialogPadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Container(
                    width: 48,
                    height: 48,
                    decoration: const BoxDecoration(
                      color: AppColors.dangerSoft,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.warning_amber_rounded,
                      color: AppColors.dangerDark,
                      size: 26,
                    ),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Не прикасайтесь, отойдите',
                        style: textTheme.titleLarge?.copyWith(
                          color: AppColors.dangerDark,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: AppSpacing.cardPadding,
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                  border: Border.all(
                    color: AppColors.danger.withValues(alpha: 0.35),
                  ),
                ),
                child: Text(
                  'Если рядом с точкой «${widget.cachePoint.title}» вы увидели '
                  'свёрток из изоленты, незнакомый пакет без жёсткого контейнера '
                  'и записки или любой подозрительный предмет: не берите его в руки '
                  'и отойдите на безопасное расстояние. При угрозе звоните 112.',
                  style: textTheme.bodyMedium?.copyWith(
                    color: AppColors.textPrimary,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              TextField(
                controller: _detailsController,
                maxLines: 2,
                maxLength: 240,
                decoration: InputDecoration(
                  labelText: 'Описание для модератора (необязательно)',
                  hintText: 'Например: нарушена упаковка или посторонний предмет',
                  filled: true,
                  fillColor: AppColors.bgCanvas,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: AppColors.borderInteractive,
                    ),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                      color: AppColors.borderInteractive,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: _isSubmitting ? null : _submit,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.dangerDark,
                  foregroundColor: AppColors.surfacePrimary,
                ),
                icon: _isSubmitting
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          semanticsLabel: 'Отправка',
                          color: AppColors.surfacePrimary,
                        ),
                      )
                    : const Icon(Icons.shield_rounded, size: 20),
                label: const Text('Скрыть тайник и сообщить'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _isSubmitting
                    ? null
                    : () => Navigator.of(context).pop<bool?>(null),
                child: const Text('Отмена'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
