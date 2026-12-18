import 'dart:async';
import 'dart:convert';

import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

/// Issued by `telegram-auth` (`action: "start"`) and bound to this device via
/// [pollSecret].
final class TelegramAuthChallenge {
  const TelegramAuthChallenge({
    required this.challengeCode,
    required this.pollSecret,
    required this.deepLink,
    required this.expiresAt,
  });

  final String challengeCode;
  final String pollSecret;
  final String deepLink;
  final DateTime expiresAt;
}

/// Outcome of polling or submitting a 6-digit backup code for Telegram Auth.
enum TelegramAuthPollStatus {
  pending,
  verified,
  wrongCode,
  tooManyAttempts,
  expired,
  banned,
  invalid,
}

/// Result returned by [AuthService.pollTelegramAuth] and [AuthService.verifyTelegramBackupCode].
final class TelegramAuthPollResult {
  const TelegramAuthPollResult({
    required this.status,
    this.profile,
    this.attemptsLeft,
    this.isNewUser = false,
  });

  final TelegramAuthPollStatus status;
  final UserProfile? profile;
  final int? attemptsLeft;
  final bool isNewUser;
}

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
  Future<TelegramAuthChallenge> startTelegramAuth();
  Future<TelegramAuthPollResult> pollTelegramAuth(
    TelegramAuthChallenge challenge,
  );
  Future<TelegramAuthPollResult> verifyTelegramBackupCode({
    required TelegramAuthChallenge challenge,
    required String backupCode,
  });
  Future<void> deleteAccount();
  Future<void> signOut();
}

/// Supabase-backed implementation of [AuthService].
///
/// Degrades gracefully when [_client] is `null` (offline preview or tests).
class SupabaseAuthService implements AuthService {
  SupabaseAuthService({
    this._client,
    http.Client? httpClient,
    this.requestTimeout = const Duration(seconds: 10),
  }) : _httpClient = httpClient ?? http.Client();

  final SupabaseClient? _client;
  final http.Client _httpClient;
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
  Future<TelegramAuthChallenge> startTelegramAuth() async {
    final uri = AppEnv.telegramAuthUri;
    if (_client == null || uri == null) {
      throw const AuthServiceException(
        'Облако не подключено. Вход через Telegram недоступен в демо-режиме.',
      );
    }

    try {
      final response = await _httpClient
          .post(
            uri,
            headers: <String, String>{
              'Content-Type': 'application/json',
              'apikey': AppEnv.supabasePublishableKey,
            },
            body: jsonEncode(const <String, String>{'action': 'start'}),
          )
          .timeout(requestTimeout);

      final decoded = jsonDecode(response.body);
      if (response.statusCode == 429) {
        throw const AuthServiceException(
          'Слишком много попыток входа. Подождите минуту и попробуйте снова.',
        );
      }
      if (response.statusCode != 200 || decoded is! Map<String, dynamic>) {
        throw const AuthServiceException(
          'Не удалось начать вход через Telegram. Попробуйте позже.',
        );
      }

      final code = (decoded['challenge_code'] as String?) ?? '';
      final secret = (decoded['poll_secret'] as String?) ?? '';
      final link = (decoded['deep_link'] as String?) ?? '';
      final expiresRaw = (decoded['expires_at'] as String?) ?? '';
      if (code.isEmpty || secret.isEmpty || link.isEmpty) {
        throw const AuthServiceException('Сервер вернул неполный ответ для входа.');
      }

      return TelegramAuthChallenge(
        challengeCode: code,
        pollSecret: secret,
        deepLink: link,
        expiresAt: DateTime.tryParse(expiresRaw) ??
            DateTime.now().toUtc().add(const Duration(minutes: 5)),
      );
    } on AuthServiceException {
      rethrow;
    } on TimeoutException {
      throw const AuthServiceException(
        'Сервер не ответил вовремя. Проверьте интернет и попробуйте снова.',
      );
    } catch (_) {
      throw const AuthServiceException(
        'Не удалось связаться с сервером Telegram-входа.',
      );
    }
  }

  @override
  Future<TelegramAuthPollResult> pollTelegramAuth(
    TelegramAuthChallenge challenge,
  ) {
    return _exchangeTelegramAuth(
      action: 'poll',
      challenge: challenge,
    );
  }

  @override
  Future<TelegramAuthPollResult> verifyTelegramBackupCode({
    required TelegramAuthChallenge challenge,
    required String backupCode,
  }) {
    return _exchangeTelegramAuth(
      action: 'verify_code',
      challenge: challenge,
      backupCode: backupCode.trim(),
    );
  }

  Future<TelegramAuthPollResult> _exchangeTelegramAuth({
    required String action,
    required TelegramAuthChallenge challenge,
    String? backupCode,
  }) async {
    final client = _client;
    final uri = AppEnv.telegramAuthUri;
    if (client == null || uri == null) {
      throw const AuthServiceException('Облако не подключено.');
    }

    try {
      final response = await _httpClient
          .post(
            uri,
            headers: <String, String>{
              'Content-Type': 'application/json',
              'apikey': AppEnv.supabasePublishableKey,
            },
            body: jsonEncode(<String, dynamic>{
              'action': action,
              'challenge_code': challenge.challengeCode,
              'poll_secret': challenge.pollSecret,
              'backup_code': ?backupCode,
            }),
          )
          .timeout(requestTimeout);

      if (response.statusCode >= 500 && action == 'poll') {
        return const TelegramAuthPollResult(
          status: TelegramAuthPollStatus.pending,
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return TelegramAuthPollResult(
          status: action == 'poll'
              ? TelegramAuthPollStatus.pending
              : TelegramAuthPollStatus.invalid,
        );
      }

      final statusStr = (decoded['status'] as String?) ?? 'invalid';
      if (statusStr == 'pending') {
        return const TelegramAuthPollResult(
          status: TelegramAuthPollStatus.pending,
        );
      }
      if (statusStr == 'wrong_code') {
        return TelegramAuthPollResult(
          status: TelegramAuthPollStatus.wrongCode,
          attemptsLeft: (decoded['attempts_left'] as num?)?.toInt(),
        );
      }
      if (statusStr == 'too_many_attempts') {
        return const TelegramAuthPollResult(
          status: TelegramAuthPollStatus.tooManyAttempts,
        );
      }
      if (statusStr == 'expired') {
        return const TelegramAuthPollResult(
          status: TelegramAuthPollStatus.expired,
        );
      }
      if (statusStr == 'banned') {
        return const TelegramAuthPollResult(
          status: TelegramAuthPollStatus.banned,
        );
      }
      if (statusStr != 'verified') {
        return const TelegramAuthPollResult(
          status: TelegramAuthPollStatus.invalid,
        );
      }

      final tokenHash = (decoded['token_hash'] as String?) ?? '';
      if (tokenHash.isEmpty) {
        return const TelegramAuthPollResult(
          status: TelegramAuthPollStatus.invalid,
        );
      }

      await client.auth
          .verifyOTP(
            tokenHash: tokenHash,
            type: OtpType.magiclink,
          )
          .timeout(requestTimeout);
      final profile = await fetchCurrentProfile();
      return TelegramAuthPollResult(
        status: TelegramAuthPollStatus.verified,
        profile: profile,
        isNewUser: decoded['is_new_user'] == true,
      );
    } on AuthException catch (error) {
      throw AuthServiceException(_mapAuthError(error.message));
    } on TimeoutException {
      if (action == 'poll') {
        return const TelegramAuthPollResult(
          status: TelegramAuthPollStatus.pending,
        );
      }
      throw const AuthServiceException(
        'Превышено время ожидания. Проверьте интернет и попробуйте ещё раз.',
      );
    } catch (_) {
      if (action == 'poll') {
        return const TelegramAuthPollResult(
          status: TelegramAuthPollStatus.pending,
        );
      }
      throw const AuthServiceException(
        'Не удалось завершить вход через Telegram. Попробуйте ещё раз.',
      );
    }
  }

  @override
  Future<void> deleteAccount() async {
    final client = _client;
    final uri = AppEnv.deleteAccountUri;
    final accessToken = client?.auth.currentSession?.accessToken;
    if (client == null || uri == null || accessToken == null) {
      throw const AuthServiceException('Сначала войдите в аккаунт.');
    }

    try {
      final response = await _httpClient
          .post(
            uri,
            headers: <String, String>{
              'Content-Type': 'application/json',
              'apikey': AppEnv.supabasePublishableKey,
              'Authorization': 'Bearer $accessToken',
            },
            body: jsonEncode(const <String, String>{'confirm': 'DELETE'}),
          )
          .timeout(requestTimeout);

      if (response.statusCode != 200) {
        String msg = 'Не удалось удалить аккаунт. Попробуйте позже.';
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic> && decoded['error'] is String) {
            msg = decoded['error'] as String;
          }
        } catch (_) {
          // Keep generic error.
        }
        throw AuthServiceException(msg);
      }

      await signOut();
    } on AuthServiceException {
      rethrow;
    } on TimeoutException {
      throw const AuthServiceException(
        'Сервер не ответил вовремя. Проверьте сеть и попробуйте снова.',
      );
    } catch (_) {
      throw const AuthServiceException(
        'Не удалось удалить аккаунт. Проверьте подключение к сети.',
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
