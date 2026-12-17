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
}

/// Brand constants and official community links.
final class AppLinks {
  const AppLinks._();

  static const String appName = 'Бананада';
  static const String brandTagline = 'от проекта «Восьмая чаша»';
  static const String packageName = 'ru.eightcup.bananada';
  static const String logoAssetPath = 'assets/brand/bananada_logo_3a.svg';

  static const String telegramChannelUrl = 'https://t.me/eighthbowltea';
  static const String websiteUrl = 'https://8cha.tilda.ws/';

  /// OpenStreetMap standard raster tiles for crisp Russian labels & outdoor legibility
  /// during closed beta (remotely swappable via `app_config.map_style_url`).
  static const String defaultMapTileUrl =
      'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

  static const String mapAttributionText = '© OpenStreetMap';
}
