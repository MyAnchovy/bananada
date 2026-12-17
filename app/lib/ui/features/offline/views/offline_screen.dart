import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum _OfflineSegment {
  offline,
  privateSpots,
  drafts,
}

/// Tab 2 («Офлайн»): saved offline cards with 2x2 km micro-maps & GPS compass,
/// private personal spots, and Outbox drafts queue scaffold for Stage 6.
class OfflineScreen extends StatefulWidget {
  const OfflineScreen({
    required this.mapViewModel,
    super.key,
  });

  final MapViewModel mapViewModel;

  @override
  State<OfflineScreen> createState() => _OfflineScreenState();
}

class _OfflineScreenState extends State<OfflineScreen> {
  _OfflineSegment _selectedSegment = _OfflineSegment.offline;

  void _openPointOnMap(MapPoint point) {
    widget.mapViewModel.focusOnPoint(point);
    context.go('/map');
  }

  void _showCompassPreview(MapPoint point) {
    final textTheme = Theme.of(context).textTheme;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 68,
                  height: 68,
                  decoration: const BoxDecoration(
                    color: AppColors.spotSoft,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.explore_rounded,
                    size: 36,
                    color: AppColors.spotPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                'GPS-компас и карта 2x2 км',
                textAlign: TextAlign.center,
                style: textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              Text(
                'На Этапе 6 здесь откроется стрелка курса до «${point.title}», '
                'точность GPS в метрах и загруженный фрагмент карты 2x2 км '
                'для уверенного выхода к точке без мобильной связи.',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: AppColors.bgCanvas,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.borderSubtle),
                ),
                child: Text(
                  'Координаты: ${point.lat.toStringAsFixed(5)}, '
                  '${point.lng.toStringAsFixed(5)}',
                  textAlign: TextAlign.center,
                  style: AppTypography.tabularLabel(
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Понятно'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Офлайн и сохранённое'),
      ),
      body: ListenableBuilder(
        listenable: widget.mapViewModel,
        builder: (context, _) {
          final savedPoints = widget.mapViewModel.savedOfflinePoints;
          final limit = widget.mapViewModel.offlineLimit;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: <Widget>[
              SegmentedButton<_OfflineSegment>(
                showSelectedIcon: false,
                segments: const <ButtonSegment<_OfflineSegment>>[
                  ButtonSegment<_OfflineSegment>(
                    value: _OfflineSegment.offline,
                    label: Text('Офлайн'),
                  ),
                  ButtonSegment<_OfflineSegment>(
                    value: _OfflineSegment.privateSpots,
                    label: Text('Личные'),
                  ),
                  ButtonSegment<_OfflineSegment>(
                    value: _OfflineSegment.drafts,
                    label: Text('Черновики'),
                  ),
                ],
                selected: <_OfflineSegment>{_selectedSegment},
                onSelectionChanged: (selection) {
                  setState(() => _selectedSegment = selection.first);
                },
              ),
              const SizedBox(height: 16),
              if (_selectedSegment == _OfflineSegment.offline) ...<Widget>[
                _OfflineHeaderSummary(
                  savedCount: savedPoints.length,
                  limit: limit,
                ),
                const SizedBox(height: 14),
                if (savedPoints.isEmpty)
                  _EmptyFeatureCard(
                    icon: Icons.explore_rounded,
                    accent: AppColors.springPrimary,
                    softBg: AppColors.springSoft,
                    title: 'Микро-карты 2x2 км и GPS-компас',
                    body:
                        'Сохраняйте до $limit карточек родников, мест или тайников '
                        'на вкладке «Карта». В лесу без мобильной сети вы откроете '
                        'описание, ориентиры, участок карты 2x2 км и стрелку GPS-компаса '
                        'за одно нажатие.',
                    ctaLabel: 'Выбрать точку на карте',
                    onPressed: () => context.go('/map'),
                  )
                else ...<Widget>[
                  Semantics(
                    header: true,
                    child: Text(
                      'Сохранённые карточки',
                      style: textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(height: 10),
                  for (final point in savedPoints) ...<Widget>[
                    _SavedOfflinePointCard(
                      point: point,
                      onOpenMap: () => _openPointOnMap(point),
                      onOpenCompass: () => _showCompassPreview(point),
                      onRemove: () => widget.mapViewModel.toggleOfflineSave(point),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ],
              if (_selectedSegment == _OfflineSegment.privateSpots)
                _EmptyFeatureCard(
                  icon: Icons.lock_outline_rounded,
                  accent: AppColors.privatePrimary,
                  softBg: AppColors.privateSoft,
                  title: 'Личные приватные точки',
                  body:
                      'Ваши укромные поляны и любимые подходы к воде, которые видны '
                      'только вам. Приватные точки хранятся отдельно и никогда не '
                      'раскрываются другим пользователям.',
                  ctaLabel: 'Перейти в профиль',
                  onPressed: () => context.go('/profile'),
                ),
              if (_selectedSegment == _OfflineSegment.drafts)
                _EmptyFeatureCard(
                  icon: Icons.outbox_rounded,
                  accent: AppColors.spotPrimary,
                  softBg: AppColors.spotSoft,
                  title: 'Очередь черновиков (Outbox)',
                  body:
                      'Если в лесу пропала связь, новые точки, замеры PPM/pH и '
                      'отметки находок сохранятся здесь локально. При появлении '
                      'интернета приложение бережно отправит их на сервер.',
                  ctaLabel: 'Вернуться на карту',
                  onPressed: () => context.go('/map'),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _OfflineHeaderSummary extends StatelessWidget {
  const _OfflineHeaderSummary({
    required this.savedCount,
    required this.limit,
  });

  final int savedCount;
  final int limit;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: <Widget>[
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: AppColors.springSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.offline_pin_rounded,
                color: AppColors.springPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Доступно без сети', style: textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    'Карточки с микро-картой 2x2 км и GPS-компасом (Этап 6)',
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Semantics(
              label: 'Сохранено $savedCount из $limit карточек',
              excludeSemantics: true,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSecondary,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '$savedCount / $limit',
                  style: AppTypography.tabularLabel(
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SavedOfflinePointCard extends StatelessWidget {
  const _SavedOfflinePointCard({
    required this.point,
    required this.onOpenMap,
    required this.onOpenCompass,
    required this.onRemove,
  });

  final MapPoint point;
  final VoidCallback onOpenMap;
  final VoidCallback onOpenCompass;
  final VoidCallback onRemove;

  Color get _accent => switch (point.category) {
        PointCategory.spot => AppColors.spotPrimary,
        PointCategory.spring => AppColors.springPrimary,
        PointCategory.cache => AppColors.cachePrimary,
        PointCategory.teahouse => AppColors.eighthCupText,
      };

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        point.category.label,
                        style: textTheme.labelSmall?.copyWith(
                          color: _accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(point.title, style: textTheme.titleMedium),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: onRemove,
                  tooltip: 'Удалить «${point.title}» из офлайна',
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              '${point.lat.toStringAsFixed(5)}, ${point.lng.toStringAsFixed(5)}',
              style: AppTypography.tabularLabel(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: <Widget>[
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onOpenCompass,
                    style: FilledButton.styleFrom(backgroundColor: _accent),
                    icon: const Icon(Icons.explore_rounded, size: 18),
                    label: const Text('Компас'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: onOpenMap,
                    icon: const Icon(Icons.map_outlined, size: 18),
                    label: const Text('На карте'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyFeatureCard extends StatelessWidget {
  const _EmptyFeatureCard({
    required this.icon,
    required this.accent,
    required this.softBg,
    required this.title,
    required this.body,
    required this.ctaLabel,
    required this.onPressed,
  });

  final IconData icon;
  final Color accent;
  final Color softBg;
  final String title;
  final String body;
  final String ctaLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: softBg,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(icon, color: accent, size: 28),
              ),
            ),
            const SizedBox(height: 14),
            Text(title, style: textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              body,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 18),
            OutlinedButton.icon(
              onPressed: onPressed,
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: Text(ctaLabel),
            ),
          ],
        ),
      ),
    );
  }
}
