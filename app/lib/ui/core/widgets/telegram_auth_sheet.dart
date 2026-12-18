import 'dart:async';

import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/data/services/auth_service.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Modal bottom sheet for passwordless Telegram Bot sign-in (`@bananada_bot`):
/// 1. Starts a device-bound challenge (`auth_<hex>` + `poll_secret`).
/// 2. Opens `@bananada_bot` where the user explicitly taps «Подтвердить вход».
/// 3. Polls automatically every 2.5s when returning to the app, with a 6-digit
///    backup code fallback in case automatic return is interrupted.
class TelegramAuthSheet extends StatefulWidget {
  const TelegramAuthSheet({
    required this.authViewModel,
    this.reasonText,
    super.key,
  });

  final AuthViewModel authViewModel;
  final String? reasonText;

  static Future<bool> show(
    BuildContext context, {
    required AuthViewModel authViewModel,
    String? reasonText,
  }) async {
    authViewModel.clearError();
    final res = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => TelegramAuthSheet(
        authViewModel: authViewModel,
        reasonText: reasonText,
      ),
    );
    return res == true || authViewModel.isSignedIn;
  }

  @override
  State<TelegramAuthSheet> createState() => _TelegramAuthSheetState();
}

class _TelegramAuthSheetState extends State<TelegramAuthSheet>
    with WidgetsBindingObserver {
  final TextEditingController _codeController = TextEditingController();
  TelegramAuthChallenge? _challenge;
  Timer? _pollTimer;
  bool _isPolling = false;
  bool _isLaunching = false;
  String? _localMessage;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_challenge == null || _closed) {
      return;
    }
    if (state == AppLifecycleState.resumed) {
      _startAutoPoll();
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        if (mounted && !_closed) {
          unawaited(_pollOnce());
        }
      });
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _pollTimer?.cancel();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _startAndOpenBot() async {
    _pollTimer?.cancel();
    setState(() {
      _isLaunching = true;
      _localMessage = null;
    });

    final challenge = await widget.authViewModel.startTelegramAuth();
    if (!mounted) return;
    if (challenge == null) {
      setState(() => _isLaunching = false);
      return;
    }

    setState(() {
      _challenge = challenge;
      _isLaunching = false;
    });

    final uri = Uri.tryParse(challenge.deepLink);
    if (uri != null &&
        uri.scheme == 'https' &&
        (uri.host == 't.me' || uri.host == 'telegram.me')) {
      var opened = false;
      try {
        opened = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
      } catch (_) {
        opened = false;
      }
      if (!opened && mounted) {
        setState(() {
          _localMessage =
              'Не удалось открыть Telegram автоматически. Откройте @${AppLinks.telegramBotUsername} вручную и попробуйте снова.';
        });
      }
    }

    _startAutoPoll();
  }

  void _startAutoPoll() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(
      const Duration(milliseconds: 2500),
      (_) => _pollOnce(),
    );
  }

  Future<void> _pollOnce() async {
    final challenge = _challenge;
    if (challenge == null || _isPolling || _closed || !mounted) {
      return;
    }
    if (DateTime.now().toUtc().isAfter(challenge.expiresAt)) {
      _pollTimer?.cancel();
      setState(() {
        _localMessage = 'Время ожидания истекло. Нажмите кнопку ниже, чтобы запросить новую ссылку.';
      });
      return;
    }

    _isPolling = true;
    try {
      final result = await widget.authViewModel.pollTelegramAuth(challenge);
      if (!mounted || _closed) return;
      if (result.status == TelegramAuthPollStatus.verified) {
        _pollTimer?.cancel();
        _closed = true;
        Navigator.of(context).pop(true);
      } else if (result.status == TelegramAuthPollStatus.expired ||
          result.status == TelegramAuthPollStatus.banned ||
          result.status == TelegramAuthPollStatus.invalid) {
        _pollTimer?.cancel();
      }
    } finally {
      _isPolling = false;
    }
  }

  Future<void> _submitBackupCode() async {
    final challenge = _challenge;
    if (challenge == null) return;
    final code = _codeController.text.replaceAll(RegExp(r'\D'), '');
    if (code.length != 6) {
      setState(() {
        _localMessage = 'Введите 6 цифр резервного кода из @${AppLinks.telegramBotUsername}.';
      });
      return;
    }

    setState(() => _localMessage = null);
    final result = await widget.authViewModel.verifyTelegramBackupCode(
      challenge: challenge,
      backupCode: code,
    );
    if (!mounted || _closed) return;
    if (result.status == TelegramAuthPollStatus.verified) {
      _pollTimer?.cancel();
      _closed = true;
      Navigator.of(context).pop(true);
    } else if (result.status == TelegramAuthPollStatus.tooManyAttempts ||
        result.status == TelegramAuthPollStatus.expired) {
      _pollTimer?.cancel();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final viewInsets = MediaQuery.viewInsetsOf(context);

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: viewInsets.bottom),
        child: ListenableBuilder(
          listenable: widget.authViewModel,
          builder: (context, _) {
            final isBusy = widget.authViewModel.isLoading || _isLaunching;
            final errorText =
                _localMessage ?? widget.authViewModel.errorMessage;
            final hasChallenge = _challenge != null;

            return SingleChildScrollView(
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
                        child: Semantics(
                          header: true,
                          child: Text(
                            'Вход через Telegram',
                            style: textTheme.titleLarge,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: isBusy
                            ? null
                            : () => Navigator.of(context).pop(false),
                        tooltip: 'Закрыть окно входа',
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  if (widget.reasonText != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(widget.reasonText!, style: textTheme.bodyMedium),
                  ],
                  const SizedBox(height: AppSpacing.sm),

                  Semantics(
                    container: true,
                    liveRegion: hasChallenge,
                    child: Container(
                      padding: const EdgeInsets.all(AppSpacing.sm),
                      decoration: BoxDecoration(
                        color: AppColors.springSoft.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                        border: Border.all(color: AppColors.springPrimary),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            hasChallenge
                                ? 'Ожидаем подтверждение в @${AppLinks.telegramBotUsername}'
                                : 'Быстрый вход без пароля через @${AppLinks.telegramBotUsername}',
                            style: textTheme.titleSmall?.copyWith(
                              color: AppColors.springDark,
                            ),
                          ),
                          const SizedBox(height: AppSpacing.xxs),
                          Text(
                            hasChallenge
                                ? 'В Telegram нажмите Start и кнопку «Подтвердить вход». Ссылка действует 5 минут; как только вернётесь сюда, профиль откроется сам.'
                                : 'Если ваш Telegram уже привязан к аккаунту по почте, откроется тот же самый профиль без дублей.',
                            style: textTheme.bodySmall?.copyWith(
                              color: AppColors.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),

                  FilledButton.icon(
                    onPressed: isBusy ? null : _startAndOpenBot,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.springPrimary,
                    ),
                    icon: isBusy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: ExcludeSemantics(
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: AppColors.surfacePrimary,
                              ),
                            ),
                          )
                        : const Icon(Icons.send_rounded, size: 20),
                    label: Text(
                      isBusy
                          ? (_isLaunching
                              ? 'Открываем Telegram...'
                              : 'Проверяем вход...')
                          : (hasChallenge
                              ? 'Открыть @${AppLinks.telegramBotUsername} ещё раз'
                              : 'Открыть @${AppLinks.telegramBotUsername}'),
                    ),
                  ),

                  if (hasChallenge) ...<Widget>[
                    const SizedBox(height: AppSpacing.md),
                    const Divider(),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      'Если вход не сработал автоматически, введите 6-значный резервный код из сообщения бота:',
                      style: textTheme.bodySmall,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    TextField(
                      controller: _codeController,
                      keyboardType: TextInputType.number,
                      textInputAction: TextInputAction.done,
                      autofillHints: const <String>[AutofillHints.oneTimeCode],
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      onSubmitted: (_) => _submitBackupCode(),
                      maxLength: 6,
                      decoration: InputDecoration(
                        labelText: 'Резервный код (6 цифр)',
                        hintText: '123456',
                        filled: true,
                        fillColor: AppColors.surfacePrimary,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    OutlinedButton.icon(
                      onPressed: isBusy ? null : _submitBackupCode,
                      icon: const Icon(Icons.verified_user_outlined, size: 18),
                      label: Text(
                        isBusy ? 'Проверяем код...' : 'Войти по резервному коду',
                      ),
                    ),
                  ],

                  if (errorText != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.sm),
                    Semantics(
                      container: true,
                      liveRegion: true,
                      child: Container(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        decoration: BoxDecoration(
                          color: AppColors.dangerSoft,
                          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                          border: Border.all(color: AppColors.dangerDark),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(
                                Icons.error_outline_rounded,
                                size: 18,
                                color: AppColors.dangerDark,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.xs),
                            Expanded(
                              child: Text(
                                errorText,
                                style: textTheme.bodySmall?.copyWith(
                                  color: AppColors.dangerDark,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
