/// Application runtime configuration and external links for «Бананада».
///
/// Credentials are read strictly from compile-time `--dart-define` values.
/// When omitted (for example in local preview or widget tests), the app
/// falls back gracefully to offline demo mode.
final class AppEnv {
  const AppEnv._();

  static const String supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  static const String supabasePublishableKey = String.fromEnvironment(
    'SUPABASE_PUBLISHABLE_KEY',
  );

  static bool get isSupabaseConfigured =>
      supabaseUrl.trim().isNotEmpty && supabasePublishableKey.trim().isNotEmpty;

  static final RegExp _safeStoragePathRegex = RegExp(
    r'^[A-Za-z0-9._-]+/[A-Za-z0-9._/-]+$',
  );

  /// Returns a safe CDN URL for an object in the public `point-photos` bucket,
  /// or `null` if Supabase is unconfigured or [path] fails safety validation.
  static String? publicPhotoUrl(String? path) {
    if (!isSupabaseConfigured || path == null) {
      return null;
    }
    final trimmed = path.trim();
    if (trimmed.length < 3 || trimmed.length > 500) {
      return null;
    }
    final lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') ||
        lower.startsWith('https://') ||
        lower.startsWith('data:') ||
        lower.startsWith('javascript:') ||
        trimmed.startsWith('/') ||
        trimmed.contains('..') ||
        trimmed.contains('//') ||
        trimmed.contains(r'\') ||
        !_safeStoragePathRegex.hasMatch(trimmed)) {
      return null;
    }

    final base = supabaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return '$base/storage/v1/object/public/point-photos/$trimmed';
  }

  /// Edge Function endpoint for EXIF-stripped photo uploads (`upload-photo`).
  static Uri? get uploadPhotoUri {
    if (!isSupabaseConfigured) {
      return null;
    }
    final base = supabaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return Uri.tryParse('$base/functions/v1/upload-photo');
  }

  /// Edge Function endpoint for Telegram notifications & moderator secret photo URLs.
  static Uri? get notifyTelegramUri {
    if (!isSupabaseConfigured) {
      return null;
    }
    final base = supabaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return Uri.tryParse('$base/functions/v1/notify-telegram');
  }

  /// Edge Function endpoint for passwordless Telegram Bot login (`telegram-auth`).
  static Uri? get telegramAuthUri {
    if (!isSupabaseConfigured) {
      return null;
    }
    final base = supabaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return Uri.tryParse('$base/functions/v1/telegram-auth');
  }

  /// Edge Function endpoint for self-service account deletion (`delete-account`).
  static Uri? get deleteAccountUri {
    if (!isSupabaseConfigured) {
      return null;
    }
    final base = supabaseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return Uri.tryParse('$base/functions/v1/delete-account');
  }
}

/// Brand constants and official community links.
final class AppLinks {
  const AppLinks._();

  static const String appName = 'Бананада';
  static const String brandTagline = 'от проекта «Восьмая\u00A0чаша»';
  static const String packageName = 'ru.eightcup.bananada';
  static const String authCallbackUrl = 'ru.eightcup.bananada://login-callback';
  static const String logoAssetPath = 'assets/brand/bananada_logo_3a.svg';

  static const String telegramChannelUrl = 'https://t.me/eighthbowltea';
  static const String telegramBotUsername = 'bananada_bot';
  static const String telegramBotUrl = 'https://t.me/bananada_bot';
  static const String websiteUrl = 'https://8cha.tilda.ws/';

  /// OpenStreetMap standard raster tiles for crisp Russian labels & outdoor legibility
  /// during closed beta (remotely swappable via `app_config.map_style_url`).
  static const String defaultMapTileUrl =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  static const String mapAttributionText = '© OpenStreetMap';
}
