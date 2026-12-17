import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/widgets/welcome_legend_dialog.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// Tab 4 («Профиль»): guest overview, trust levels guide, Stage 6 sign-in
/// actions (Telegram / Email OTP), and outdoor map settings.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    required this.mapViewModel,
    super.key,
  });

  final MapViewModel mapViewModel;

  void _showStage6AuthInfo(BuildContext context, String methodLabel) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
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
            const SizedBox(height: 14),
            Text(
              methodLabel,
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              'Быстрый вход без пароля (Telegram-бот и 6-значный Email OTP) '
              'подключается на Этапе 6. В гостевом режиме уже доступны карта, '
              'поиск, фильтры, маршруты и экстренная кнопка безопасности.',
              style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                    height: 1.45,
                  ),
            ),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: () => Navigator.of(sheetContext).pop(),
              child: const Text('Понятно'),
            ),
          ],
        ),
      ),
    );
  }

  String _connectionLabel(MapConnectionStatus status) {
    return switch (status) {
      MapConnectionStatus.live => 'Подключено к облаку Supabase',
      MapConnectionStatus.demoEmptyDb => 'Облако подключено • Демо-точки',
      MapConnectionStatus.offlineFallback => 'Локальный демо-режим',
    };
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Профиль'),
      ),
      body: ListenableBuilder(
        listenable: mapViewModel,
        builder: (context, _) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: <Widget>[
              // Guest header & Stage 6 quick sign-in buttons
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 52,
                            height: 52,
                            decoration: const BoxDecoration(
                              color: AppColors.spotSoft,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.person_rounded,
                              size: 28,
                              color: AppColors.spotPrimary,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text('Гость Бананады', style: textTheme.titleLarge),
                                const SizedBox(height: 2),
                                Text(
                                  'Войдите, чтобы добавлять точки, замеры воды и '
                                  'отмечать находки тайников.',
                                  style: textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => _showStage6AuthInfo(
                          context,
                          'Вход через Telegram',
                        ),
                        icon: const Icon(Icons.send_rounded, size: 19),
                        label: const Text('Войти через Telegram'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () => _showStage6AuthInfo(
                          context,
                          'Вход по Email (код OTP)',
                        ),
                        icon: const Icon(Icons.mail_outline_rounded, size: 19),
                        label: const Text('Войти по Email (код)'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Trust levels guide
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(
                            Icons.workspace_premium_outlined,
                            color: AppColors.eighthCupText,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Уровни доверия сообщества',
                              style: textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const _TrustLevelRow(
                        icon: Icons.eco_outlined,
                        color: AppColors.springPrimary,
                        title: 'Новичок',
                        subtitle:
                            'Добавляет места и родники, делится замерами PPM/pH '
                            'и чайными отзывами. Действует мягкий антиспам-лимит.',
                      ),
                      const SizedBox(height: 10),
                      const _TrustLevelRow(
                        icon: Icons.verified_user_outlined,
                        color: AppColors.cachePrimary,
                        title: 'Проверенный',
                        subtitle:
                            'Открывается после подтверждённых вкладов. Доступно '
                            'создание чайных тайников с премодерацией.',
                      ),
                      const SizedBox(height: 10),
                      const _TrustLevelRow(
                        icon: Icons.shield_rounded,
                        color: AppColors.eighthCupText,
                        title: 'Хранитель',
                        subtitle:
                            'Помогает проверять новые тайники, следит за чистотой '
                            'данных по родникам и бережёт атмосферу карты.',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Settings & app status
              Card(
                child: Column(
                  children: <Widget>[
                    SwitchListTile(
                      value: mapViewModel.showOsmSprings,
                      onChanged: (_) => mapViewModel.toggleOsmSprings(),
                      activeThumbColor: AppColors.springPrimary,
                      secondary: const Icon(
                        Icons.layers_rounded,
                        color: AppColors.springPrimary,
                      ),
                      title: Text(
                        'Показывать родники из OSM',
                        style: textTheme.titleSmall,
                      ),
                      subtitle: Text(
                        'Источники без замеров сообщества отображаются тихой каплей.',
                        style: textTheme.bodySmall,
                      ),
                    ),
                    const Divider(),
                    ListTile(
                      minVerticalPadding: 12,
                      leading: const Icon(
                        Icons.auto_stories_outlined,
                        color: AppColors.eighthCupText,
                      ),
                      title: Text(
                        'Открытка приветствия «Басё-ан»',
                        style: textTheme.titleSmall,
                      ),
                      trailing: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.textMuted,
                      ),
                      onTap: () => WelcomeLegendDialog.show(context),
                    ),
                    const Divider(),
                    ListTile(
                      minVerticalPadding: 12,
                      leading: const Icon(
                        Icons.cloud_outlined,
                        color: AppColors.textSecondary,
                      ),
                      title: Text(
                        'Статус данных',
                        style: textTheme.titleSmall,
                      ),
                      subtitle: Text(
                        '${_connectionLabel(mapViewModel.connectionStatus)} • '
                        '${AppLinks.appName} v${mapViewModel.remoteConfig.latestAppVersion}',
                        style: textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _TrustLevelRow extends StatelessWidget {
  const _TrustLevelRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: textTheme.titleSmall),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
