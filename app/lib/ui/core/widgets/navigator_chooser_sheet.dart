import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Bottom sheet (`S07`) allowing the user to build a route in an external
/// navigator app or copy coordinates in one tap.
class NavigatorChooserSheet extends StatelessWidget {
  const NavigatorChooserSheet({
    required this.title,
    required this.lat,
    required this.lng,
    super.key,
  });

  final String title;
  final double lat;
  final double lng;

  static Future<void> show(
    BuildContext context, {
    required String title,
    required double lat,
    required double lng,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => NavigatorChooserSheet(
        title: title,
        lat: lat,
        lng: lng,
      ),
    );
  }

  String get _latStr => lat.toStringAsFixed(6);
  String get _lngStr => lng.toStringAsFixed(6);

  String get _safeLabel => title
      .replaceAll('(', ' ')
      .replaceAll(')', ' ')
      .replaceAll('\n', ' ')
      .trim();

  Future<void> _launchWithFallback(
    BuildContext context, {
    required Uri primaryUri,
    Uri? fallbackUri,
    required String appLabel,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();

    try {
      if (await canLaunchUrl(primaryUri)) {
        final opened = await launchUrl(
          primaryUri,
          mode: LaunchMode.externalApplication,
        );
        if (opened) {
          return;
        }
      }
      if (fallbackUri != null) {
        final openedWeb = await launchUrl(
          fallbackUri,
          mode: LaunchMode.externalApplication,
        );
        if (openedWeb) {
          return;
        }
      }
    } catch (_) {
      // Fall through to clipboard fallback.
    }

    await Clipboard.setData(ClipboardData(text: '$_latStr, $_lngStr'));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Не удалось открыть $appLabel. Координаты скопированы: $_latStr, $_lngStr',
          ),
        ),
      );
  }

  Future<void> _copyCoords(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    Navigator.of(context).pop();
    final formatted = '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
    await Clipboard.setData(ClipboardData(text: formatted));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text('Координаты скопированы: $formatted')),
      );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final encodedLabel = Uri.encodeComponent(_safeLabel);

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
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
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Semantics(
                        header: true,
                        child: Text(
                          'Построить маршрут',
                          style: textTheme.titleLarge,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}',
                        style: AppTypography.tabularLabel(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  tooltip: 'Закрыть выбор навигатора',
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            _NavigatorRow(
              icon: Icons.navigation_rounded,
              iconColor: AppColors.spotPrimary,
              softBg: AppColors.spotSoft,
              title: 'Яндекс Карты',
              subtitle: 'Открыть точку и проложить маршрут',
              onTap: () => _launchWithFallback(
                context,
                primaryUri: Uri.parse(
                  'yandexmaps://maps.yandex.ru/?pt=$_lngStr,$_latStr&z=16&l=map',
                ),
                fallbackUri: Uri.parse(
                  'https://yandex.ru/maps/?pt=$_lngStr,$_latStr&z=16&l=map',
                ),
                appLabel: 'Яндекс Карты',
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            _NavigatorRow(
              icon: Icons.map_rounded,
              iconColor: AppColors.success,
              softBg: AppColors.successSoft,
              title: '2ГИС',
              subtitle: 'Пеший или автомобильный маршрут в 2ГИС',
              onTap: () => _launchWithFallback(
                context,
                primaryUri: Uri.parse(
                  'dgis://2gis.ru/routeSearch/rsType/car/to/$_lngStr,$_latStr',
                ),
                fallbackUri: Uri.parse(
                  'https://2gis.ru/geo/$_lngStr,$_latStr',
                ),
                appLabel: '2ГИС',
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            _NavigatorRow(
              icon: Icons.public_rounded,
              iconColor: AppColors.springPrimary,
              softBg: AppColors.springSoft,
              title: 'Google Карты',
              subtitle: 'Навигация через Google Maps',
              onTap: () => _launchWithFallback(
                context,
                primaryUri: Uri.parse(
                  'https://www.google.com/maps/search/?api=1&query=$_latStr,$_lngStr',
                ),
                appLabel: 'Google Карты',
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            _NavigatorRow(
              icon: Icons.explore_rounded,
              iconColor: AppColors.cachePrimary,
              softBg: AppColors.cacheSoft,
              title: 'Системный навигатор',
              subtitle: 'Organic Maps, OsmAnd или другой geo-клиент',
              onTap: () => _launchWithFallback(
                context,
                primaryUri: Uri.parse(
                  'geo:$_latStr,$_lngStr?q=$_latStr,$_lngStr($encodedLabel)',
                ),
                fallbackUri: Uri.parse(
                  'https://yandex.ru/maps/?pt=$_lngStr,$_latStr&z=16&l=map',
                ),
                appLabel: 'системный навигатор',
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            OutlinedButton.icon(
              onPressed: () => _copyCoords(context),
              icon: const Icon(Icons.copy_rounded, size: 20),
              label: const Text('Скопировать координаты'),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavigatorRow extends StatelessWidget {
  const _NavigatorRow({
    required this.icon,
    required this.iconColor,
    required this.softBg,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final Color softBg;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Semantics(
      button: true,
      label: '$title. $subtitle',
      excludeSemantics: true,
      child: Material(
        color: AppColors.bgCanvas,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
          side: const BorderSide(color: AppColors.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.sm,
                vertical: AppSpacing.xs,
              ),
              child: Row(
                children: <Widget>[
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: softBg,
                      borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
                    ),
                    child: Icon(icon, color: iconColor, size: 20),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(title, style: textTheme.titleSmall),
                        Text(subtitle, style: textTheme.bodySmall),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.textMuted,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
