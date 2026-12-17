import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/widgets/nav_icon.dart';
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
              Text(
                methodLabel,
                style: Theme.of(sheetContext).textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'Быстрый вход без пароля (Telegram-бот и 6-значный Email OTP) '
                'подключается на Этапе 6. В гостевом режиме уже доступны карта, '
                'поиск, фильтры, маршруты и экстренная кнопка безопасности.',
                style: Theme.of(sheetContext).textTheme.bodyMedium?.copyWith(
                      height: 1.45,
                    ),
              ),
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                onPressed: () => Navigator.of(sheetContext).pop(),
                child: const Text('Понятно'),
              ),
            ],
          ),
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
            padding: AppSpacing.screenListPadding,
            children: <Widget>[
              // Guest header & Stage 6 quick sign-in buttons
              Card(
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
                            decoration: const BoxDecoration(
                              color: AppColors.spotSoft,
                              shape: BoxShape.circle,
                            ),
                            alignment: Alignment.center,
                            child: const NavSvgIcon(
                              assetPath: 'assets/icons/nav_profile_outline.svg',
                              size: 26,
                              color: AppColors.spotPrimary,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text('Гость Бананады', style: textTheme.titleLarge),
                                const SizedBox(height: AppSpacing.xxs),
                                Text(
                                  'Войдите, чтобы добавлять точки, замеры воды '
                                  'и\u00A0отмечать находки тайников.',
                                  style: textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      FilledButton.icon(
                        onPressed: () => _showStage6AuthInfo(
                          context,
                          'Вход через Telegram',
                        ),
                        icon: const Icon(Icons.send_rounded, size: 20),
                        label: const Text('Войти через Telegram'),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      OutlinedButton.icon(
                        onPressed: () => _showStage6AuthInfo(
                          context,
                          'Вход по Email (код OTP)',
                        ),
                        icon: const Icon(Icons.mail_outline_rounded, size: 20),
                        label: const Text('Войти по Email (код)'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),

              // Trust levels guide (unified 24dp + 12dp = 36dp text rail)
              Card(
                child: Padding(
                  padding: AppSpacing.cardPadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(
                            Icons.workspace_premium_outlined,
                            size: 24,
                            color: AppColors.eighthCupText,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'Уровни доверия сообщества',
                              style: textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      const _TrustLevelRow(
                        svgAssetPath: 'assets/icons/trust_newcomer.svg',
                        color: AppColors.springPrimary,
                        title: 'Новичок',
                        subtitle:
                            'Добавляет места и\u00A0родники, делится замерами '
                            'PPM/pH и\u00A0чайными отзывами. Действует мягкий антиспам-лимит.',
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      const _TrustLevelRow(
                        svgAssetPath: 'assets/icons/trust_verified.svg',
                        color: AppColors.cachePrimary,
                        title: 'Проверенный',
                        subtitle:
                            'Открывается после подтверждённых вкладов. Доступно '
                            'создание чайных тайников с\u00A0премодерацией.',
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      const _TrustLevelRow(
                        svgAssetPath: 'assets/icons/trust_keeper.svg',
                        color: AppColors.eighthCupText,
                        title: 'Хранитель',
                        subtitle:
                            'Помогает проверять новые тайники, следит за чистотой '
                            'данных по родникам и\u00A0бережёт атмосферу карты.',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),

              // Settings & app status (uniform 16dp horizontal inset & aligned trailing edge)
              Card(
                child: Column(
                  children: <Widget>[
                    SwitchListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xs,
                      ),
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
                        'Источники без замеров сообщества отображаются тихой\u00A0каплей.',
                        style: textTheme.bodySmall,
                      ),
                    ),
                    const Divider(),
                    ListTile(
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xxs,
                      ),
                      minVerticalPadding: AppSpacing.xs,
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
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.xxs,
                      ),
                      minVerticalPadding: AppSpacing.xs,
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
    required this.svgAssetPath,
    required this.color,
    required this.title,
    required this.subtitle,
  });

  final String svgAssetPath;
  final Color color;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 24,
          child: Padding(
            padding: const EdgeInsets.only(top: 1),
            child: NavSvgIcon(
              assetPath: svgAssetPath,
              size: 22,
              color: color,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xxs),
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
