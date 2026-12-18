import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/data/repositories/map_repository.dart';
import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/widgets/auth_email_otp_sheet.dart';
import 'package:bananada/ui/core/widgets/nav_icon.dart';
import 'package:bananada/ui/core/widgets/telegram_auth_sheet.dart';
import 'package:bananada/ui/core/widgets/welcome_legend_dialog.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:bananada/ui/features/profile/widgets/telegram_moderation_panel.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Tab 4 («Профиль»): Email OTP sign-in, authenticated profile with editable
/// display name & bespoke trust badge, Stage 6 Telegram sign-in notice,
/// trust levels guide, and outdoor map settings.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    required this.mapViewModel,
    required this.authViewModel,
    required this.pointRepository,
    super.key,
  });

  final MapViewModel mapViewModel;
  final AuthViewModel authViewModel;
  final PointRepository pointRepository;

  Future<void> _openTelegramSignIn(BuildContext context) async {
    final signedIn = await TelegramAuthSheet.show(
      context,
      authViewModel: authViewModel,
      reasonText:
          'Войдите через @${AppLinks.telegramBotUsername}, чтобы добавлять точки, замеры воды и отмечать тайники.',
    );
    if (signedIn && context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('Добро пожаловать в «Бананаду»!'),
          ),
        );
    }
  }

  Future<void> _confirmAndDeleteAccount(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Удалить аккаунт?'),
        content: const SingleChildScrollView(
          child: Text(
            'Ваш профиль, привязка Telegram и все личные («Только мне») точки будут '
            'удалены без возможности восстановления. Публичные родники и замеры '
            'останутся на карте анонимно.',
          ),
        ),
        actions: <Widget>[
          TextButton(
            style: TextButton.styleFrom(
              foregroundColor: AppColors.textSecondary,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.dangerDark,
            ),
            child: const Text('Удалить навсегда'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    final err = await authViewModel.deleteAccount();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(err ?? 'Аккаунт и личные данные удалены.'),
        ),
      );
  }

  Future<void> _openUpdateUrl(BuildContext context, String? rawUrl) async {
    final target = (rawUrl != null && rawUrl.startsWith('https://'))
        ? rawUrl
        : AppLinks.telegramChannelUrl;
    final uri = Uri.tryParse(target);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  Future<void> _openEmailSignIn(BuildContext context) async {
    final signedIn = await AuthEmailOtpSheet.show(
      context,
      authViewModel: authViewModel,
      reasonText:
          'Войдите по Email, чтобы добавлять точки, фотографии, замеры воды и чекины.',
    );
    if (signedIn && context.mounted) {
      mapViewModel.loadMyPrivatePoints(pointRepository);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Добро пожаловать в Бананаду!')),
        );
    }
  }

  Future<void> _openEditNameDialog(
    BuildContext context,
    String currentName,
  ) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => _EditDisplayNameDialog(
        initialName: currentName,
        onSave: authViewModel.updateDisplayName,
      ),
    );
  }

  Future<void> _handleSignOut(BuildContext context) async {
    await authViewModel.signOut();
    mapViewModel.clearMyPrivatePoints();
    if (context.mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Вы вышли из аккаунта.')),
        );
    }
  }

  String _connectionLabel(MapConnectionStatus status) {
    return switch (status) {
      MapConnectionStatus.live => 'Подключено к облаку Supabase',
      MapConnectionStatus.demoEmptyDb => 'Облако подключено • Демо-точки',
      MapConnectionStatus.offlineFallback => 'Локальный демо-режим',
    };
  }

  Color _trustAccent(TrustLevel level) => switch (level) {
        TrustLevel.newcomer => AppColors.springPrimary,
        TrustLevel.trusted => AppColors.cachePrimary,
        TrustLevel.keeper || TrustLevel.admin => AppColors.eighthCupText,
      };

  Color _trustSoftBg(TrustLevel level) => switch (level) {
        TrustLevel.newcomer => AppColors.springSoft,
        TrustLevel.trusted => AppColors.cacheSoft,
        TrustLevel.keeper || TrustLevel.admin => AppColors.eighthCupSoft,
      };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Профиль'),
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[mapViewModel, authViewModel]),
        builder: (context, _) {
          final isSignedIn = authViewModel.isSignedIn;
          final profile = authViewModel.profile;

          return RefreshIndicator(
            onRefresh: authViewModel.refreshProfile,
            child: ListView(
              padding: AppSpacing.screenListPadding,
              children: <Widget>[
                if (!isSignedIn)
                  _buildGuestCard(context, textTheme)
                else ...<Widget>[
                  _buildSignedInCard(context, textTheme, profile),
                  const SizedBox(height: AppSpacing.sm),
                  TelegramModerationPanel(
                    profile: profile,
                    pointRepository: pointRepository,
                  ),
                ],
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
                            child: Semantics(
                              header: true,
                              child: Text(
                                'Уровни доверия сообщества',
                                style: textTheme.titleMedium,
                              ),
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
              if (mapViewModel.updateStatus?.hasUpdate == true) ...<Widget>[
                Card(
                  color: AppColors.eighthCupSoft.withValues(alpha: 0.78),
                  child: Padding(
                    padding: AppSpacing.cardPadding,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            const Icon(
                              Icons.system_update_rounded,
                              color: AppColors.eighthCupText,
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Semantics(
                                header: true,
                                child: Text(
                                  mapViewModel.updateStatus!.isRequired
                                      ? 'Требуется обновление до v${mapViewModel.updateStatus!.latestVersion}'
                                      : 'Доступна версия v${mapViewModel.updateStatus!.latestVersion}',
                                  style: textTheme.titleSmall?.copyWith(
                                    color: AppColors.eighthCupText,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.xxs),
                        Text(
                          'У вас установлена v${mapViewModel.installedVersion}. Скачайте свежий APK из канала Восьмой\u00A0чаши.',
                          style: textTheme.bodySmall,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        FilledButton.icon(
                          onPressed: () => _openUpdateUrl(
                            context,
                            mapViewModel.updateStatus?.updateUrl,
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.eighthCupText,
                          ),
                          icon: const Icon(Icons.download_rounded, size: 18),
                          label: const Text('Скачать обновление'),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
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
                      activeThumbColor: AppColors.surfacePrimary,
                      activeTrackColor: AppColors.springPrimary,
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
                        '${AppLinks.appName} v${mapViewModel.installedVersion}',
                        style: textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildGuestCard(BuildContext context, TextTheme textTheme) {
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
                      Semantics(
                        header: true,
                        child: Text('Гость Бананады', style: textTheme.titleLarge),
                      ),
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
              onPressed: () => _openEmailSignIn(context),
              icon: const Icon(Icons.mail_outline_rounded, size: 20),
              label: const Text('Войти по Email'),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              onPressed: () => _openTelegramSignIn(context),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.springDark,
                side: const BorderSide(color: AppColors.springPrimary),
              ),
              icon: const Icon(Icons.send_rounded, size: 20),
              label: const Text('Войти через Telegram'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSignedInCard(
    BuildContext context,
    TextTheme textTheme,
    UserProfile? profile,
  ) {
    final displayName = profile?.displayName ?? 'Чайный путник';
    final trust = profile?.trustLevel ?? TrustLevel.newcomer;
    final email = authViewModel.userEmail;
    final trustColor = _trustAccent(trust);

    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: _trustSoftBg(trust),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: NavSvgIcon(
                    assetPath: trust.svgAssetPath,
                    size: 26,
                    color: trustColor,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Semantics(
                        header: true,
                        child: Text(displayName, style: textTheme.titleLarge),
                      ),
                      if (email != null && email.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          email.endsWith('@telegram.bananada.app')
                              ? 'Вход через Telegram'
                              : email,
                          style: textTheme.bodySmall,
                        ),
                      ],
                      const SizedBox(height: AppSpacing.xxs),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _trustSoftBg(trust),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          'Уровень: ${trust.label}',
                          style: textTheme.labelSmall?.copyWith(
                            color: trust == TrustLevel.newcomer
                                ? AppColors.springDark
                                : trustColor,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => _openEditNameDialog(context, displayName),
                  tooltip: 'Изменить публичное имя',
                  icon: const Icon(
                    Icons.edit_outlined,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            OutlinedButton.icon(
              onPressed: authViewModel.isLoading
                  ? null
                  : () => _handleSignOut(context),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.dangerDark,
                side: const BorderSide(color: AppColors.dangerDark),
              ),
              icon: const Icon(Icons.logout_rounded, size: 20),
              label: const Text('Выйти из аккаунта'),
            ),
            if (trust != TrustLevel.admin) ...<Widget>[
              const SizedBox(height: AppSpacing.xs),
              Align(
                alignment: Alignment.centerLeft,
                child: Semantics(
                  hint:
                      'Откроет подтверждение безвозвратного удаления аккаунта',
                  child: TextButton.icon(
                    onPressed: authViewModel.isLoading
                        ? null
                        : () => _confirmAndDeleteAccount(context),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.dangerDark,
                    ),
                    icon: const Icon(Icons.delete_forever_outlined, size: 18),
                    label: Text(
                      authViewModel.isLoading
                          ? 'Выполняем запрос...'
                          : 'Удалить аккаунт и личные данные',
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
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

class _EditDisplayNameDialog extends StatefulWidget {
  const _EditDisplayNameDialog({
    required this.initialName,
    required this.onSave,
  });

  final String initialName;
  final Future<String?> Function(String name) onSave;

  @override
  State<_EditDisplayNameDialog> createState() => _EditDisplayNameDialogState();
}

class _EditDisplayNameDialogState extends State<_EditDisplayNameDialog> {
  late final TextEditingController _controller;
  bool _isSaving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() {
      _isSaving = true;
      _error = null;
    });
    final err = await widget.onSave(_controller.text);
    if (!mounted) {
      return;
    }
    if (err != null) {
      setState(() {
        _isSaving = false;
        _error = err;
      });
    } else {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Изменить имя'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            TextField(
              controller: _controller,
              enabled: !_isSaving,
              maxLength: 50,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Публичное имя',
                filled: true,
                fillColor: AppColors.bgCanvas,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
              ),
            ),
            if (_error != null)
              Semantics(
                container: true,
                liveRegion: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Padding(
                      padding: EdgeInsets.only(top: 2),
                      child: Icon(
                        Icons.error_outline_rounded,
                        size: 16,
                        color: AppColors.dangerDark,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.xxs),
                    Expanded(
                      child: Text(
                        _error!,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: AppColors.dangerDark,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: AppColors.textSecondary,
          ),
          onPressed: _isSaving ? null : () => Navigator.of(context).pop(),
          child: const Text('Отмена'),
        ),
        FilledButton(
          onPressed: _isSaving ? null : _submit,
          child: const Text('Сохранить'),
        ),
      ],
    );
  }
}
