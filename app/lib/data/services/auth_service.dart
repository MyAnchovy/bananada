import 'dart:async';

import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// User-facing exception thrown by [AuthService] operations.
class AuthServiceException implements Exception {
  const AuthServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Contract for passwordless authentication and current user profile management.
abstract interface class AuthService {
  bool get isAvailable;
  String? get currentUserId;
  String? get currentUserEmail;
  String? get currentAccessToken;
  Stream<String?> get onUserIdChanged;

  Future<void> sendEmailOtp(String email);
  Future<UserProfile?> verifyEmailOtp({
    required String email,
    required String code,
  });
  Future<UserProfile?> signInWithPassword({
    required String email,
    required String password,
  });
  Future<UserProfile?> signUpWithPassword({
    required String email,
    required String password,
    String? displayName,
  });
  Future<UserProfile?> fetchCurrentProfile();
  Future<UserProfile> updateDisplayName(String displayName);
  Future<void> signOut();
}

/// Supabase-backed implementation of [AuthService].
///
/// Degrades gracefully when [_client] is `null` (offline preview or tests).
class SupabaseAuthService implements AuthService {
  SupabaseAuthService({
    this._client,
    this.requestTimeout = const Duration(seconds: 10),
  });

  final SupabaseClient? _client;
  final Duration requestTimeout;

  @override
  bool get isAvailable => _client != null;

  @override
  String? get currentUserId => _client?.auth.currentUser?.id;

  @override
  String? get currentUserEmail => _client?.auth.currentUser?.email;

  @override
  String? get currentAccessToken => _client?.auth.currentSession?.accessToken;

  @override
  Stream<String?> get onUserIdChanged {
    final client = _client;
    if (client == null) {
      return const Stream<String?>.empty();
    }
    return client.auth.onAuthStateChange.map(
      (state) => state.session?.user.id,
    );
  }

  @override
  Future<void> sendEmailOtp(String email) async {
    final client = _client;
    if (client == null) {
      throw const AuthServiceException(
        'Облако не подключено. Для входа запустите приложение с ключами Supabase.',
      );
    }

    final normalized = email.trim().toLowerCase();
    try {
      await client.auth
          .signInWithOtp(
            email: normalized,
            emailRedirectTo: AppLinks.authCallbackUrl,
            shouldCreateUser: true,
          )
          .timeout(requestTimeout);
    } on AuthException catch (error) {
      throw AuthServiceException(_mapAuthError(error.message));
    } on TimeoutException {
      throw const AuthServiceException(
        'Сервер не ответил вовремя. Проверьте интернет и попробуйте снова.',
      );
    } catch (_) {
      throw const AuthServiceException(
        'Не удалось отправить код. Проверьте подключение к сети.',
      );
    }
  }

  @override
  Future<UserProfile?> verifyEmailOtp({
    required String email,
    required String code,
  }) async {
    final client = _client;
    if (client == null) {
      throw const AuthServiceException('Облако не подключено.');
    }

    final normalized = email.trim().toLowerCase();
    final trimmedCode = code.trim();
    try {
      await client.auth
          .verifyOTP(
            email: normalized,
            token: trimmedCode,
            type: OtpType.email,
          )
          .timeout(requestTimeout);
      return await fetchCurrentProfile();
    } on AuthException catch (error) {
      throw AuthServiceException(_mapAuthError(error.message));
    } on TimeoutException {
      throw const AuthServiceException(
        'Превышено время ожидания проверки кода. Попробуйте ещё раз.',
      );
    } catch (_) {
      throw const AuthServiceException(
        'Не удалось проверить код. Попробуйте ещё раз.',
      );
    }
  }

  @override
  Future<UserProfile?> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final client = _client;
    if (client == null) {
      throw const AuthServiceException(
        'Облако не подключено. Для входа запустите приложение с ключами Supabase.',
      );
    }

    final normalized = email.trim().toLowerCase();
    try {
      await client.auth
          .signInWithPassword(
            email: normalized,
            password: password,
          )
          .timeout(requestTimeout);
      return await fetchCurrentProfile();
    } on AuthException catch (error) {
      throw AuthServiceException(_mapAuthError(error.message));
    } on TimeoutException {
      throw const AuthServiceException(
        'Сервер не ответил вовремя. Проверьте интернет и попробуйте снова.',
      );
    } catch (_) {
      throw const AuthServiceException(
        'Не удалось выполнить вход. Проверьте подключение к сети.',
      );
    }
  }

  @override
  Future<UserProfile?> signUpWithPassword({
    required String email,
    required String password,
    String? displayName,
  }) async {
    final client = _client;
    if (client == null) {
      throw const AuthServiceException(
        'Облако не подключено. Для регистрации запустите приложение с ключами Supabase.',
      );
    }

    final normalized = email.trim().toLowerCase();
    final trimmedName = displayName?.trim();
    try {
      final res = await client.auth
          .signUp(
            email: normalized,
            password: password,
            emailRedirectTo: AppLinks.authCallbackUrl,
            data: trimmedName != null && trimmedName.length >= 2
                ? <String, dynamic>{'display_name': trimmedName}
                : null,
          )
          .timeout(requestTimeout);
      if (res.session == null) {
        throw const AuthServiceException(
          'Письмо для подтверждения отправлено на почту. Откройте ссылку в письме.',
        );
      }
      return await fetchCurrentProfile();
    } on AuthServiceException {
      rethrow;
    } on AuthException catch (error) {
      throw AuthServiceException(_mapAuthError(error.message));
    } on TimeoutException {
      throw const AuthServiceException(
        'Сервер не ответил вовремя. Проверьте интернет и попробуйте снова.',
      );
    } catch (_) {
      throw const AuthServiceException(
        'Не удалось создать аккаунт. Проверьте подключение к сети.',
      );
    }
  }

  @override
  Future<UserProfile?> fetchCurrentProfile() async {
    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      return null;
    }

    try {
      final row = await client
          .from('public_profiles')
          .select('id, display_name, city, trust_level, verified_contributions')
          .eq('id', user.id)
          .maybeSingle()
          .timeout(requestTimeout);

      if (row == null) {
        return UserProfile(
          id: user.id,
          displayName: 'Чайный путник',
          trustLevel: TrustLevel.newcomer,
          email: user.email,
        );
      }

      return UserProfile.fromJson(row, email: user.email);
    } catch (_) {
      return UserProfile(
        id: user.id,
        displayName: 'Чайный путник',
        trustLevel: TrustLevel.newcomer,
        email: user.email,
      );
    }
  }

  @override
  Future<UserProfile> updateDisplayName(String displayName) async {
    final client = _client;
    final user = client?.auth.currentUser;
    if (client == null || user == null) {
      throw const AuthServiceException('Сначала войдите в аккаунт.');
    }

    final trimmed = displayName.trim();
    if (trimmed.length < 2 || trimmed.length > 50) {
      throw const AuthServiceException(
        'Имя должно содержать от 2 до 50 символов.',
      );
    }

    try {
      final row = await client
          .from('public_profiles')
          .update(<String, dynamic>{'display_name': trimmed})
          .eq('id', user.id)
          .select('id, display_name, city, trust_level, verified_contributions')
          .single()
          .timeout(requestTimeout);
      return UserProfile.fromJson(row, email: user.email);
    } on PostgrestException catch (error) {
      throw AuthServiceException(
        error.message.contains('banned')
            ? 'Аккаунт ограничен модератором.'
            : 'Не удалось сохранить имя. Проверьте длину (от 2 до 50 символов).',
      );
    } catch (_) {
      throw const AuthServiceException(
        'Не удалось обновить имя. Проверьте подключение к сети.',
      );
    }
  }

  @override
  Future<void> signOut() async {
    final client = _client;
    if (client == null) {
      return;
    }
    try {
      await client.auth.signOut().timeout(requestTimeout);
    } catch (_) {
      // Best-effort local sign-out.
    }
  }

  static String _mapAuthError(String raw) {
    final lower = raw.toLowerCase();
    if (lower.contains('invalid login credentials') ||
        lower.contains('invalid credentials')) {
      return 'Неверный email или пароль. Если вы ранее заходили по ссылке из письма, используйте вкладку «Ссылка на почту».';
    }
    if (lower.contains('already registered') ||
        lower.contains('already exists')) {
      return 'Эта почта уже зарегистрирована. Переключитесь на «Войти» или войдите по ссылке на почту.';
    }
    if (lower.contains('password') &&
        (lower.contains('least') || lower.contains('short') || lower.contains('weak'))) {
      return 'Пароль должен содержать минимум 6 символов.';
    }
    if (lower.contains('rate limit') ||
        lower.contains('too many') ||
        lower.contains('security purposes')) {
      return 'Слишком частые запросы писем. Подождите немного или войдите по паролю.';
    }
    if (lower.contains('expired') ||
        lower.contains('invalid') ||
        lower.contains('otp') ||
        lower.contains('token')) {
      return 'Неверный или просроченный код. Запросите новую ссылку и попробуйте снова.';
    }
    if (lower.contains('email')) {
      return 'Проверьте правильность адреса электронной почты.';
    }
    return 'Не удалось выполнить вход. Попробуйте ещё раз.';
  }
}
