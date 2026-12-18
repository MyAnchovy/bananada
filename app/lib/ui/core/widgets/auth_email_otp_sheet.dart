import 'dart:async';

import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/widgets/telegram_auth_sheet.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:material_ui/material_ui.dart';

enum _EmailAuthTab {
  password,
  magicLink,
}

/// Modal sign-in sheet supporting instant Email + Password sign-in/sign-up
/// and 1-tap Magic Link via Android deep link (`ru.eightcup.bananada://login-callback`).
class AuthEmailOtpSheet extends StatefulWidget {
  const AuthEmailOtpSheet({
    required this.authViewModel,
    this.reasonText,
    super.key,
  });

  final AuthViewModel authViewModel;
  final String? reasonText;

  /// Shows the Email sign-in modal sheet and returns `true` when sign-in succeeds.
  static Future<bool> show(
    BuildContext context, {
    required AuthViewModel authViewModel,
    String? reasonText,
  }) async {
    authViewModel.clearError();
    final result = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => AuthEmailOtpSheet(
        authViewModel: authViewModel,
        reasonText: reasonText,
      ),
    );
    return result == true || authViewModel.isSignedIn;
  }

  /// Ensures the caller is authenticated, prompting sign-in only if needed.
  static Future<bool> ensureAuthenticated(
    BuildContext context, {
    required AuthViewModel authViewModel,
    String? reasonText,
  }) async {
    if (authViewModel.isSignedIn) {
      return true;
    }
    return show(
      context,
      authViewModel: authViewModel,
      reasonText: reasonText,
    );
  }

  @override
  State<AuthEmailOtpSheet> createState() => _AuthEmailOtpSheetState();
}

class _AuthEmailOtpSheetState extends State<AuthEmailOtpSheet> {
  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _nameController = TextEditingController();

  _EmailAuthTab _activeTab = _EmailAuthTab.password;
  bool _isSignUpMode = false;
  bool _obscurePassword = true;
  bool _linkSent = false;
  String? _localValidationError;
  int _resendSeconds = 0;
  Timer? _resendTimer;
  bool _autoClosed = false;

  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void initState() {
    super.initState();
    widget.authViewModel.addListener(_onAuthStateChanged);
  }

  @override
  void dispose() {
    widget.authViewModel.removeListener(_onAuthStateChanged);
    _resendTimer?.cancel();
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  void _onAuthStateChanged() {
    // Auto-close sheet immediately when a Magic Link deep link completes sign-in.
    if (widget.authViewModel.isSignedIn && mounted && !_autoClosed) {
      _autoClosed = true;
      Navigator.of(context).pop(true);
    }
  }

  void _startCooldown() {
    _resendTimer?.cancel();
    setState(() => _resendSeconds = 60);
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      if (_resendSeconds <= 1) {
        timer.cancel();
        setState(() => _resendSeconds = 0);
      } else {
        setState(() => _resendSeconds -= 1);
      }
    });
  }

  void _switchTab(_EmailAuthTab next) {
    if (_activeTab == next) {
      return;
    }
    widget.authViewModel.clearError();
    setState(() {
      _activeTab = next;
      _localValidationError = null;
    });
  }

  Future<void> _submitPassword() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    final name = _nameController.text.trim();

    if (!_emailRegex.hasMatch(email)) {
      setState(() {
        _localValidationError = 'Введите корректный адрес электронной почты.';
      });
      return;
    }
    if (password.length < 6) {
      setState(() {
        _localValidationError = 'Пароль должен содержать минимум 6 символов.';
      });
      return;
    }
    if (_isSignUpMode && name.isNotEmpty && (name.length < 2 || name.length > 50)) {
      setState(() {
        _localValidationError = 'Публичное имя должно быть от 2 до 50 символов.';
      });
      return;
    }
    setState(() => _localValidationError = null);

    final ok = _isSignUpMode
        ? await widget.authViewModel.signUpWithPassword(
            email: email,
            password: password,
            displayName: name.isEmpty ? null : name,
          )
        : await widget.authViewModel.signInWithPassword(
            email: email,
            password: password,
          );
    if (ok && mounted && !_autoClosed) {
      _autoClosed = true;
      Navigator.of(context).pop(true);
    }
  }

  Future<void> _sendMagicLink() async {
    final email = _emailController.text.trim();
    if (!_emailRegex.hasMatch(email)) {
      setState(() {
        _localValidationError = 'Введите корректный адрес электронной почты.';
      });
      return;
    }
    setState(() => _localValidationError = null);

    final ok = await widget.authViewModel.sendEmailOtp(email);
    if (ok && mounted) {
      setState(() => _linkSent = true);
      _startCooldown();
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final viewInsets = MediaQuery.viewInsetsOf(context);
    final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 16 ||
        MediaQuery.sizeOf(context).width < 380;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: viewInsets.bottom),
        child: ListenableBuilder(
          listenable: widget.authViewModel,
          builder: (context, _) {
            final isLoading = widget.authViewModel.isLoading;
            final errorText =
                _localValidationError ?? widget.authViewModel.errorMessage;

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
                            _activeTab == _EmailAuthTab.magicLink
                                ? (_linkSent
                                    ? 'Откройте письмо'
                                    : 'Вход по ссылке')
                                : (_isSignUpMode
                                    ? 'Новый аккаунт'
                                    : 'Вход по Email'),
                            style: textTheme.titleLarge,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: isLoading
                            ? null
                            : () => Navigator.of(context).pop(false),
                        tooltip: 'Закрыть окно входа',
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
                  if (widget.reasonText != null && !_linkSent) ...<Widget>[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      widget.reasonText!,
                      style: textTheme.bodyMedium,
                    ),
                  ],
                  const SizedBox(height: AppSpacing.sm),

                  if (!_linkSent) ...<Widget>[
                    OutlinedButton.icon(
                      onPressed: isLoading
                          ? null
                          : () async {
                              final ok = await TelegramAuthSheet.show(
                                context,
                                authViewModel: widget.authViewModel,
                                reasonText: widget.reasonText,
                              );
                              if (ok && context.mounted && !_autoClosed) {
                                _autoClosed = true;
                                Navigator.of(context).pop(true);
                              }
                            },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.springDark,
                        side: const BorderSide(color: AppColors.springPrimary),
                      ),
                      icon: const Icon(Icons.send_rounded, size: 18),
                      label: const Text('Войти через Telegram'),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],

                  // Mode switcher: instant Password vs 1-tap Magic Link
                  if (isLargeText)
                    Wrap(
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xs,
                      children: <Widget>[
                        ChoiceChip(
                          label: const Text('По паролю'),
                          selected: _activeTab == _EmailAuthTab.password,
                          onSelected: (_) => _switchTab(_EmailAuthTab.password),
                        ),
                        ChoiceChip(
                          label: const Text('Ссылка на почту'),
                          selected: _activeTab == _EmailAuthTab.magicLink,
                          onSelected: (_) =>
                              _switchTab(_EmailAuthTab.magicLink),
                        ),
                      ],
                    )
                  else
                    SegmentedButton<_EmailAuthTab>(
                      showSelectedIcon: false,
                      segments: const <ButtonSegment<_EmailAuthTab>>[
                        ButtonSegment<_EmailAuthTab>(
                          value: _EmailAuthTab.password,
                          icon: Icon(Icons.lock_outline_rounded, size: 18),
                          label: Text('По паролю'),
                        ),
                        ButtonSegment<_EmailAuthTab>(
                          value: _EmailAuthTab.magicLink,
                          icon: Icon(Icons.mark_email_read_outlined, size: 18),
                          label: Text('Ссылка на почту'),
                        ),
                      ],
                      selected: <_EmailAuthTab>{_activeTab},
                      onSelectionChanged: (sel) => _switchTab(sel.first),
                    ),
                  const SizedBox(height: AppSpacing.md),

                  if (_activeTab == _EmailAuthTab.password)
                    _buildPasswordFields(context, isLoading, textTheme)
                  else
                    _buildMagicLinkFields(context, isLoading, textTheme),

                  if (errorText != null) ...<Widget>[
                    const SizedBox(height: AppSpacing.sm),
                    Semantics(
                      container: true,
                      liveRegion: true,
                      child: Container(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        decoration: BoxDecoration(
                          color: AppColors.dangerSoft,
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          border: Border.all(
                            color: AppColors.dangerDark,
                          ),
                        ),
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
                  const SizedBox(height: AppSpacing.md),
                  if (_activeTab == _EmailAuthTab.password)
                    FilledButton.icon(
                      onPressed: isLoading ? null : _submitPassword,
                      icon: isLoading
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
                          : const Icon(Icons.login_rounded, size: 18),
                      label: Text(
                        isLoading
                            ? (_isSignUpMode
                                ? 'Создаём аккаунт...'
                                : 'Входим...')
                            : (_isSignUpMode ? 'Создать аккаунт' : 'Войти'),
                      ),
                    )
                  else if (!_linkSent)
                    FilledButton.icon(
                      onPressed: isLoading ? null : _sendMagicLink,
                      icon: isLoading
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
                          : const Icon(Icons.mark_email_read_outlined, size: 18),
                      label: Text(
                        isLoading
                            ? 'Отправляем ссылку...'
                            : 'Отправить ссылку для входа',
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildPasswordFields(
    BuildContext context,
    bool isLoading,
    TextTheme textTheme,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (_isSignUpMode) ...<Widget>[
          TextField(
            controller: _nameController,
            enabled: !isLoading,
            maxLength: 50,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: 'Публичное имя (необязательно)',
              hintText: 'Например: Александр',
              prefixIcon: const Icon(Icons.person_outline_rounded),
              counterText: '',
              filled: true,
              fillColor: AppColors.bgCanvas,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
        TextField(
          controller: _emailController,
          enabled: !isLoading,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const <String>[AutofillHints.email],
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: 'Электронная почта',
            hintText: 'name@example.com',
            prefixIcon: const Icon(Icons.mail_outline_rounded),
            filled: true,
            fillColor: AppColors.bgCanvas,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        TextField(
          controller: _passwordController,
          enabled: !isLoading,
          obscureText: _obscurePassword,
          autofillHints: _isSignUpMode
              ? const <String>[AutofillHints.newPassword]
              : const <String>[AutofillHints.password],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submitPassword(),
          decoration: InputDecoration(
            labelText: 'Пароль (от 6 символов)',
            prefixIcon: const Icon(Icons.lock_outline_rounded),
            suffixIcon: IconButton(
              isSelected: !_obscurePassword,
              onPressed: () =>
                  setState(() => _obscurePassword = !_obscurePassword),
              tooltip: _obscurePassword ? 'Показать пароль' : 'Скрыть пароль',
              icon: Icon(
                _obscurePassword
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
            ),
            filled: true,
            fillColor: AppColors.bgCanvas,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.xs,
          children: <Widget>[
            Text(
              _isSignUpMode ? 'Уже есть аккаунт?' : 'Первый раз в Бананаде?',
              style: textTheme.bodySmall,
            ),
            TextButton(
              onPressed: isLoading
                  ? null
                  : () {
                      widget.authViewModel.clearError();
                      setState(() {
                        _isSignUpMode = !_isSignUpMode;
                        _localValidationError = null;
                      });
                    },
              child: Text(_isSignUpMode ? 'Войти' : 'Создать аккаунт'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildMagicLinkFields(
    BuildContext context,
    bool isLoading,
    TextTheme textTheme,
  ) {
    if (!_linkSent) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          TextField(
            controller: _emailController,
            enabled: !isLoading,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const <String>[AutofillHints.email],
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _sendMagicLink(),
            decoration: InputDecoration(
              labelText: 'Электронная почта',
              hintText: 'name@example.com',
              prefixIcon: const Icon(Icons.mail_outline_rounded),
              filled: true,
              fillColor: AppColors.bgCanvas,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Отправим письмо со ссылкой для быстрого входа. Нажмите на ссылку прямо с этого телефона, и приложение откроется само.',
            style: textTheme.bodySmall,
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Semantics(
          container: true,
          liveRegion: true,
          child: Container(
            padding: AppSpacing.cardPadding,
            decoration: BoxDecoration(
              color: AppColors.successSoft,
              borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              border: Border.all(
                color: AppColors.success,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Icon(
                  Icons.mark_email_read_rounded,
                  color: AppColors.success,
                  size: 24,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Text(
                    'Ссылка отправлена на ${_emailController.text.trim()}. '
                    'Откройте письмо на этом телефоне и нажмите «Sign in»: '
                    '«Бананада» откроется и войдёт автоматически.',
                    style: textTheme.bodyMedium?.copyWith(
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: AppSpacing.xs,
          runSpacing: AppSpacing.xxs,
          children: <Widget>[
            TextButton(
              onPressed: isLoading
                  ? null
                  : () {
                      widget.authViewModel.clearError();
                      setState(() {
                        _linkSent = false;
                        _localValidationError = null;
                      });
                    },
              child: const Text('Изменить почту'),
            ),
            TextButton(
              onPressed: (isLoading || _resendSeconds > 0)
                  ? null
                  : _sendMagicLink,
              child: Text(
                _resendSeconds > 0
                    ? 'Повторить ($_resendSeconds с)'
                    : 'Отправить снова',
              ),
            ),
          ],
        ),
      ],
    );
  }
}
