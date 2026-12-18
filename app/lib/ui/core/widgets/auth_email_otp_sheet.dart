import 'dart:async';

import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Fast 2-step passwordless sign-in modal sheet using 6-digit Email OTP.
class AuthEmailOtpSheet extends StatefulWidget {
  const AuthEmailOtpSheet({
    required this.authViewModel,
    this.reasonText,
    super.key,
  });

  final AuthViewModel authViewModel;
  final String? reasonText;

  /// Shows the Email OTP modal sheet and returns `true` when sign-in succeeds.
  static Future<bool> show(
    BuildContext context, {
    required AuthViewModel authViewModel,
    String? reasonText,
  }) async {
    authViewModel.clearError();
    final result = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => AuthEmailOtpSheet(
        authViewModel: authViewModel,
        reasonText: reasonText,
      ),
    );
    return result == true || authViewModel.isSignedIn;
  }

  /// Ensures the caller is authenticated, prompting Email OTP only if needed.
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
  final TextEditingController _codeController = TextEditingController();

  bool _codeSent = false;
  String? _localValidationError;
  int _resendSeconds = 0;
  Timer? _resendTimer;

  static final RegExp _emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  @override
  void dispose() {
    _resendTimer?.cancel();
    _emailController.dispose();
    _codeController.dispose();
    super.dispose();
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

  Future<void> _sendOtp() async {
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
      setState(() => _codeSent = true);
      _startCooldown();
    }
  }

  Future<void> _verifyOtp() async {
    final email = _emailController.text.trim();
    final code = _codeController.text.trim();
    if (code.length != 6) {
      setState(() {
        _localValidationError = 'Введите 6-значный код из письма.';
      });
      return;
    }
    setState(() => _localValidationError = null);

    final ok = await widget.authViewModel.verifyEmailOtp(
      email: email,
      code: code,
    );
    if (ok && mounted) {
      Navigator.of(context).pop(true);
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
                            _codeSent
                                ? 'Введите код из письма'
                                : 'Вход по Email',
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
                  if (widget.reasonText != null && !_codeSent) ...<Widget>[
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      widget.reasonText!,
                      style: textTheme.bodyMedium,
                    ),
                  ],
                  if (!_codeSent) ...<Widget>[
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: _emailController,
                      enabled: !isLoading,
                      keyboardType: TextInputType.emailAddress,
                      autofillHints: const <String>[AutofillHints.email],
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _sendOtp(),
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
                      'Пароль не нужен: отправим одноразовый 6-значный код на почту.',
                      style: textTheme.bodySmall,
                    ),
                  ] else ...<Widget>[
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Код отправлен на ${_emailController.text.trim()}. Проверьте также папку «Спам».',
                      style: textTheme.bodyMedium,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    TextField(
                      controller: _codeController,
                      enabled: !isLoading,
                      keyboardType: TextInputType.number,
                      autofillHints: const <String>[AutofillHints.oneTimeCode],
                      maxLength: 6,
                      inputFormatters: <TextInputFormatter>[
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      style: AppTypography.metricCard(
                        color: AppColors.textPrimary,
                      ),
                      textAlign: TextAlign.center,
                      onSubmitted: (_) => _verifyOtp(),
                      decoration: InputDecoration(
                        labelText: '6-значный код',
                        hintText: '000000',
                        counterText: '',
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
                      spacing: AppSpacing.xs,
                      runSpacing: AppSpacing.xxs,
                      children: <Widget>[
                        TextButton(
                          onPressed: isLoading
                              ? null
                              : () {
                                  widget.authViewModel.clearError();
                                  setState(() {
                                    _codeSent = false;
                                    _codeController.clear();
                                    _localValidationError = null;
                                  });
                                },
                          child: const Text('Изменить почту'),
                        ),
                        TextButton(
                          onPressed: (isLoading || _resendSeconds > 0)
                              ? null
                              : _sendOtp,
                          child: Text(
                            _resendSeconds > 0
                                ? 'Повторить ($_resendSeconds с)'
                                : 'Отправить снова',
                          ),
                        ),
                      ],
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
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusMd),
                          border: Border.all(
                            color: AppColors.dangerDark.withValues(alpha: 0.4),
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
                  FilledButton(
                    onPressed: isLoading
                        ? null
                        : (_codeSent ? _verifyOtp : _sendOtp),
                    child: isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppColors.surfacePrimary,
                            ),
                          )
                        : Text(_codeSent ? 'Войти' : 'Получить код'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
