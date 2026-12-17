import 'package:flutter/foundation.dart';

/// Immutable representation of the singleton `public.app_config` row.
@immutable
final class AppRemoteConfig {
  const AppRemoteConfig({
    this.minAppVersion = '1.0.0',
    this.latestAppVersion = '1.0.0',
    this.updateUrl,
    this.mapStyleUrl,
    this.monetizationEnabled = false,
    this.cacheCreationEnabled = true,
    this.telegramAuthEnabled = true,
    this.waterGuideEnabled = false,
    this.offlineFreeLimit = 5,
    this.updatedAt,
  });

  final String minAppVersion;
  final String latestAppVersion;
  final String? updateUrl;
  final String? mapStyleUrl;
  final bool monetizationEnabled;
  final bool cacheCreationEnabled;
  final bool telegramAuthEnabled;
  final bool waterGuideEnabled;
  final int offlineFreeLimit;
  final DateTime? updatedAt;

  static const AppRemoteConfig defaults = AppRemoteConfig();

  factory AppRemoteConfig.fromJson(Map<String, dynamic> json) {
    final flagsRaw = json['feature_flags'];
    final flags = flagsRaw is Map<String, dynamic>
        ? flagsRaw
        : const <String, dynamic>{};

    final limitRaw = flags['offline_free_limit'];
    final offlineLimit = limitRaw is num ? limitRaw.toInt() : 5;

    final updatedRaw = json['updated_at'];
    final updatedAt = updatedRaw is String
        ? DateTime.tryParse(updatedRaw)
        : null;

    return AppRemoteConfig(
      minAppVersion: (json['min_app_version'] as String?) ?? '1.0.0',
      latestAppVersion: (json['latest_app_version'] as String?) ?? '1.0.0',
      updateUrl: json['update_url'] as String?,
      mapStyleUrl: json['map_style_url'] as String?,
      monetizationEnabled: flags['monetization_enabled'] == true,
      cacheCreationEnabled: flags['cache_creation_enabled'] != false,
      telegramAuthEnabled: flags['telegram_auth_enabled'] != false,
      waterGuideEnabled: flags['water_guide_enabled'] == true,
      offlineFreeLimit: offlineLimit,
      updatedAt: updatedAt,
    );
  }
}
