import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Welcome postcard introducing «Бананада» and the legend of «Басё-ан».
class WelcomeLegendDialog extends StatelessWidget {
  const WelcomeLegendDialog({super.key});

  static const String _seenPrefKey = 'bananada_welcome_legend_seen_v1';

  /// Shows the welcome postcard on first launch and remembers dismissal.
  static Future<void> showIfFirstLaunch(BuildContext context) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final alreadySeen = prefs.getBool(_seenPrefKey) ?? false;
      if (alreadySeen || !context.mounted) {
        return;
      }
      await prefs.setBool(_seenPrefKey, true);
      if (!context.mounted) {
        return;
      }
      await show(context);
    } catch (_) {
      // Ignore storage errors gracefully (for example in restricted test runs).
    }
  }

  /// Opens the welcome postcard manually (for example from «О проекте»).
  static Future<void> show(BuildContext context) {
    return showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (context) => const WelcomeLegendDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(24),
                      border: Border.all(color: AppColors.borderSubtle),
                    ),
                    child: SvgPicture.asset(
                      AppLinks.logoAssetPath,
                      width: 88,
                      height: 88,
                      semanticsLabel: 'Логотип Бананада',
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Semantics(
                header: true,
                child: Text(
                  AppLinks.appName,
                  textAlign: TextAlign.center,
                  style: AppTypography.brandDisplay(fontSize: 28),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Карта тихих чайных мест, родников и тайников',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.bgCanvas,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.auto_stories_rounded,
                          size: 18,
                          color: AppColors.eighthCupText,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Легенда имени: Басё-ан',
                            style: textTheme.titleSmall?.copyWith(
                              color: AppColors.eighthCupText,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'В старом Китае монах и каллиграф Хуайсу высаживал вокруг кельи '
                      'деревья бацзяо и писал тушью на их широких зелёных листьях. '
                      'Спустя века поэт Мацуо Басё посадил такой же росток у своей '
                      'тихой обители Басё-ан: места для странствий, чая и живой воды.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.textPrimary,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '«Бананада» от проекта «Восьмая чаша» продолжает этот путь: '
                      'здесь собирают проверенные родники с замерами воды, спокойные '
                      'точки для чаепитий и бережные чайные тайники.',
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                        height: 1.45,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.explore_rounded, size: 20),
                label: const Text('Открыть карту'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
