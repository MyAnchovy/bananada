import 'package:bananada/domain/models/app_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

/// Update urgency derived from comparing installed semver against `app_config`.
enum UpdateAvailability {
  upToDate,
  optionalUpdate,
  requiredUpdate,
}

/// Snapshot returned by [AppUpdateService.evaluate].
@immutable
final class AppUpdateStatus {
  const AppUpdateStatus({
    required this.installedVersion,
    required this.latestVersion,
    required this.minVersion,
    required this.availability,
    this.updateUrl,
  });

  final String installedVersion;
  final String latestVersion;
  final String minVersion;
  final UpdateAvailability availability;
  final String? updateUrl;

  bool get hasUpdate => availability != UpdateAvailability.upToDate;
  bool get isRequired => availability == UpdateAvailability.requiredUpdate;
}

/// Checks installed app semver against remote `public.app_config`.
class AppUpdateService {
  const AppUpdateService();

  Future<String> getInstalledVersion() async {
    try {
      final info = await PackageInfo.fromPlatform();
      final clean = info.version.trim();
      return clean.isEmpty ? '1.0.0' : clean;
    } catch (_) {
      return '1.0.0';
    }
  }

  /// Pure semver comparator: returns `< 0` if `a < b`, `0` if equal, `> 0` if `a > b`.
  static int compareSemver(String a, String b) {
    final pa = _parseParts(a);
    final pb = _parseParts(b);
    for (var i = 0; i < 3; i++) {
      final diff = pa[i].compareTo(pb[i]);
      if (diff != 0) return diff;
    }
    return 0;
  }

  static List<int> _parseParts(String raw) {
    final core = raw.trim().split('+').first.split('-').first;
    final segments = core.split('.');
    return List<int>.generate(3, (i) {
      if (i >= segments.length) return 0;
      return int.tryParse(segments[i].trim()) ?? 0;
    });
  }

  static AppUpdateStatus evaluate({
    required String installedVersion,
    required AppRemoteConfig config,
  }) {
    if (compareSemver(installedVersion, config.minAppVersion) < 0) {
      return AppUpdateStatus(
        installedVersion: installedVersion,
        latestVersion: config.latestAppVersion,
        minVersion: config.minAppVersion,
        availability: UpdateAvailability.requiredUpdate,
        updateUrl: config.updateUrl,
      );
    }
    if (compareSemver(installedVersion, config.latestAppVersion) < 0) {
      return AppUpdateStatus(
        installedVersion: installedVersion,
        latestVersion: config.latestAppVersion,
        minVersion: config.minAppVersion,
        availability: UpdateAvailability.optionalUpdate,
        updateUrl: config.updateUrl,
      );
    }
    return AppUpdateStatus(
      installedVersion: installedVersion,
      latestVersion: config.latestAppVersion,
      minVersion: config.minAppVersion,
      availability: UpdateAvailability.upToDate,
      updateUrl: config.updateUrl,
    );
  }
}
