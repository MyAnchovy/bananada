import 'dart:async';
import 'dart:convert';

import 'package:bananada/core/config/app_env.dart';
import 'package:http/http.dart' as http;

/// Contract for triggering authoritative Telegram notifications and fetching
/// short-lived moderator signed URLs via the `notify-telegram` Edge Function.
abstract interface class TelegramNotifyService {
  Future<void> notifyCachePending({
    required String pointId,
    required String? accessToken,
  });

  Future<void> notifyEmergencyReport({
    required String cacheId,
    String? accessToken,
  });

  Future<void> notifyCacheFound({
    required String findId,
    required String? accessToken,
  });

  Future<void> notifyCacheModerated({
    required String pointId,
    required String? accessToken,
  });

  Future<String?> fetchModeratorSecretPhotoUrl({
    required String pointId,
    required String? accessToken,
  });
}

/// Production HTTP client for `notify-telegram`. All notification triggers are
/// best-effort and never throw into UI flows if the network is flaky.
class DefaultTelegramNotifyService implements TelegramNotifyService {
  DefaultTelegramNotifyService({
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 10),
  }) : _httpClient = httpClient ?? http.Client();

  final http.Client _httpClient;
  final Duration timeout;

  @override
  Future<void> notifyCachePending({
    required String pointId,
    required String? accessToken,
  }) async {
    await _post(
      <String, dynamic>{'action': 'cache_pending', 'point_id': pointId},
      accessToken: accessToken,
    );
  }

  @override
  Future<void> notifyEmergencyReport({
    required String cacheId,
    String? accessToken,
  }) async {
    await _post(
      <String, dynamic>{'action': 'emergency_report', 'cache_id': cacheId},
      accessToken: accessToken,
    );
  }

  @override
  Future<void> notifyCacheFound({
    required String findId,
    required String? accessToken,
  }) async {
    await _post(
      <String, dynamic>{'action': 'cache_found', 'find_id': findId},
      accessToken: accessToken,
    );
  }

  @override
  Future<void> notifyCacheModerated({
    required String pointId,
    required String? accessToken,
  }) async {
    await _post(
      <String, dynamic>{'action': 'cache_moderated', 'point_id': pointId},
      accessToken: accessToken,
    );
  }

  @override
  Future<String?> fetchModeratorSecretPhotoUrl({
    required String pointId,
    required String? accessToken,
  }) async {
    final decoded = await _post(
      <String, dynamic>{
        'action': 'get_secret_photo_url',
        'point_id': pointId,
      },
      accessToken: accessToken,
    );
    final url = decoded?['signed_url'];
    return (url is String && url.startsWith('https://')) ? url : null;
  }

  Future<Map<String, dynamic>?> _post(
    Map<String, dynamic> body, {
    String? accessToken,
  }) async {
    final uri = AppEnv.notifyTelegramUri;
    if (uri == null) {
      return null;
    }
    try {
      final headers = <String, String>{
        'Content-Type': 'application/json',
        'apikey': AppEnv.supabasePublishableKey,
      };
      final token = accessToken?.trim();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
      final res = await _httpClient
          .post(uri, headers: headers, body: jsonEncode(body))
          .timeout(timeout);
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final parsed = jsonDecode(res.body);
        if (parsed is Map<String, dynamic>) {
          return parsed;
        }
      }
    } catch (_) {
      // Best-effort notification: never break user mutations on flaky network.
    }
    return null;
  }
}
