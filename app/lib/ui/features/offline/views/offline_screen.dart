import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:bananada/ui/core/widgets/auth_email_otp_sheet.dart';
import 'package:bananada/ui/features/auth/view_models/auth_view_model.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:bananada/ui/features/point_create/views/create_point_screen.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum _OfflineSegment {
  offline,
  privateSpots,
  drafts,
}

/// Tab 2 («Офлайн»): saved offline cards with 2x2 km micro-maps & GPS compass,
/// private personal spots (live for signed-in users), and Outbox drafts queue.
class OfflineScreen extends StatefulWidget {
  const OfflineScreen({
    required this.mapViewModel,
    required this.authViewModel,
    required this.pointRepository,
    super.key,
  });

  final MapViewModel mapViewModel;
  final AuthViewModel authViewModel;
  final PointRepository pointRepository;

  @override
  State<OfflineScreen> createState() => _OfflineScreenState();
}

class _OfflineScreenState extends State<OfflineScreen> {
  _OfflineSegment _selectedSegment = _OfflineSegment.offline;
  String? _loadedPrivateUserId;

  @override
  void initState() {
    super.initState();
    widget.authViewModel.addListener(_onAuthChanged);
    _maybeLoadPrivatePoints();
  }

  @override
  void didUpdateWidget(covariant OfflineScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.authViewModel != widget.authViewModel) {
      oldWidget.authViewModel.removeListener(_onAuthChanged);
      widget.authViewModel.addListener(_onAuthChanged);
      _loadedPrivateUserId = null;
      _maybeLoadPrivatePoints();
    }
  }

  @override
  void dispose() {
    widget.authViewModel.removeListener(_onAuthChanged);
    super.dispose();
  }

  void _onAuthChanged() {
    final currentUserId = widget.authViewModel.userId;
    if (currentUserId == null) {
      _loadedPrivateUserId = null;
      widget.mapViewModel.clearMyPrivatePoints();
    } else if (_loadedPrivateUserId != currentUserId) {
      _maybeLoadPrivatePoints();
    }
  }

  void _maybeLoadPrivatePoints() {
    final currentUserId = widget.authViewModel.userId;
    if (currentUserId == null || _loadedPrivateUserId == currentUserId) {
      return;
    }
    _loadedPrivateUserId = currentUserId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.mapViewModel.loadMyPrivatePoints(widget.pointRepository);
      }
    });
  }

  void _openPointOnMap(MapPoint point) {
    widget.mapViewModel.focusOnPoint(point);
    context.go('/map');
  }

  void _openPointDetail(MapPoint point) {
    context.push('/point/${point.id}', extra: point);
  }

  Future<void> _signInForPrivate() async {
    final signedIn = await AuthEmailOtpSheet.show(
      context,
      authViewModel: widget.authViewModel,
      reasonText: 'Войдите по Email, чтобы видеть и сохранять личные точки.',
    );
    if (signedIn && mounted) {
      _loadedPrivateUserId = widget.authViewModel.userId;
      await widget.mapViewModel.loadMyPrivatePoints(widget.pointRepository);
    }
  }

  void _showCompassPreview(MapPoint point) {
    final textTheme = Theme.of(context).textTheme;
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        insetPadding: AppSpacing.dialogInset,
        child: SingleChildScrollView(
          padding: AppSpacing.dialogPadding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: const BoxDecoration(
                    color: AppColors.spotSoft,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.explore_rounded,
                    size: 32,
                    color: AppColors.spotPrimary,
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                'GPS\u2011компас и\u00A0карта 2×2\u00A0км',
                textAlign: TextAlign.center,
                style: textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                'На Этапе 6 здесь откроется стрелка курса до «${point.title}», '
                'точность GPS в метрах и загруженный фрагмент карты 2×2\u00A0км '
                'для уверенного выхода к точке без мобильной связи.',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xs,
                ),
                decoration: BoxDecoration(
                  color: AppColors.bgCanvas,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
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
              const SizedBox(height: AppSpacing.md),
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
        listenable: Listenable.merge(<Listenable>[
          widget.mapViewModel,
          widget.authViewModel,
        ]),
        builder: (context, _) {
          final savedPoints = widget.mapViewModel.savedOfflinePoints;
          final privatePoints = widget.mapViewModel.myPrivatePoints;
          final limit = widget.mapViewModel.offlineLimit;
          final isLargeText = MediaQuery.textScalerOf(context).scale(14) > 18;

          return ListView(
            padding: AppSpacing.screenListPadding,
            children: <Widget>[
              if (isLargeText)
                Wrap(
                  spacing: AppSpacing.xs,
                  runSpacing: AppSpacing.xs,
                  children: <Widget>[
                    ChoiceChip(
                      label: const Text('Офлайн'),
                      selected: _selectedSegment == _OfflineSegment.offline,
                      onSelected: (_) => setState(
                        () => _selectedSegment = _OfflineSegment.offline,
                      ),
                    ),
                    ChoiceChip(
                      label: const Text('Личные'),
                      selected:
                          _selectedSegment == _OfflineSegment.privateSpots,
                      onSelected: (_) {
                        setState(
                          () => _selectedSegment = _OfflineSegment.privateSpots,
                        );
                        _maybeLoadPrivatePoints();
                      },
                    ),
                    ChoiceChip(
                      label: const Text('Черновики'),
                      selected: _selectedSegment == _OfflineSegment.drafts,
                      onSelected: (_) => setState(
                        () => _selectedSegment = _OfflineSegment.drafts,
                      ),
                    ),
                  ],
                )
              else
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
                    final next = selection.first;
                    setState(() => _selectedSegment = next);
                    if (next == _OfflineSegment.privateSpots) {
                      _maybeLoadPrivatePoints();
                    }
                  },
                ),
              const SizedBox(height: AppSpacing.md),
              if (_selectedSegment == _OfflineSegment.offline) ...<Widget>[
                _OfflineHeaderSummary(
                  savedCount: savedPoints.length,
                  limit: limit,
                ),
                const SizedBox(height: AppSpacing.sm),
                if (savedPoints.isEmpty)
                  _EmptyFeatureCard(
                    icon: Icons.explore_rounded,
                    accent: AppColors.springPrimary,
                    softBg: AppColors.springSoft,
                    title: 'Микро-карты 2×2\u00A0км и\u00A0GPS\u2011компас',
                    body:
                        'Сохраняйте до $limit карточек родников, мест или тайников '
                        'на вкладке «Карта». В лесу без мобильной сети вы откроете '
                        'описание, ориентиры, участок карты 2×2\u00A0км и стрелку '
                        'GPS\u2011компаса за одно нажатие.',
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
                  const SizedBox(height: AppSpacing.sm),
                  for (final point in savedPoints) ...<Widget>[
                    _SavedOfflinePointCard(
                      point: point,
                      onOpenMap: () => _openPointOnMap(point),
                      onOpenCompass: () => _showCompassPreview(point),
                      onRemove: () =>
                          widget.mapViewModel.toggleOfflineSave(point),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                  ],
                ],
              ],
              if (_selectedSegment == _OfflineSegment.privateSpots)
                ..._buildPrivateSection(context, textTheme, privatePoints),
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

  List<Widget> _buildPrivateSection(
    BuildContext context,
    TextTheme textTheme,
    List<MapPoint> privatePoints,
  ) {
    if (!widget.authViewModel.isSignedIn) {
      return <Widget>[
        _EmptyFeatureCard(
          icon: Icons.lock_outline_rounded,
          accent: AppColors.privatePrimary,
          softBg: AppColors.privateSoft,
          title: 'Личные приватные точки',
          body:
              'Ваши укромные поляны и любимые подходы к воде, которые видны '
              'только вам. Войдите по Email, чтобы сохранять личные точки '
              'в своём облачном пространстве.',
          ctaLabel: 'Войти по Email',
          onPressed: _signInForPrivate,
        ),
      ];
    }

    if (widget.mapViewModel.isLoadingPrivatePoints && privatePoints.isEmpty) {
      return const <Widget>[
        Padding(
          padding: EdgeInsets.symmetric(vertical: AppSpacing.xl),
          child: Center(
            child: CircularProgressIndicator(color: AppColors.privatePrimary),
          ),
        ),
      ];
    }

    return <Widget>[
      FilledButton.icon(
        onPressed: () => context.push(
          '/create-point',
          extra: CreatePointArgs(
            initialCenter: widget.mapViewModel.userLocation ??
                MapViewModel.defaultCenter,
            initialIsPrivate: true,
          ),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.privatePrimary,
        ),
        icon: const Icon(Icons.add_location_alt_rounded, size: 20),
        label: const Text('Добавить личную точку'),
      ),
      const SizedBox(height: AppSpacing.sm),
      if (privatePoints.isEmpty)
        _EmptyFeatureCard(
          icon: Icons.lock_outline_rounded,
          accent: AppColors.privatePrimary,
          softBg: AppColors.privateSoft,
          title: 'Личных точек пока нет',
          body:
              'Создайте точку в режиме «Только мне»: она не появится в общей '
              'ленте и будет видна на карте только вам.',
          ctaLabel: 'Обновить список',
          onPressed: () =>
              widget.mapViewModel.loadMyPrivatePoints(widget.pointRepository),
        )
      else ...<Widget>[
        for (final point in privatePoints) ...<Widget>[
          _PrivatePointCard(
            point: point,
            onOpenDetail: () => _openPointDetail(point),
            onOpenMap: () => _openPointOnMap(point),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    ];
  }
}

class _PrivatePointCard extends StatelessWidget {
  const _PrivatePointCard({
    required this.point,
    required this.onOpenDetail,
    required this.onOpenMap,
  });

  final MapPoint point;
  final VoidCallback onOpenDetail;
  final VoidCallback onOpenMap;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Card(
      child: Padding(
        padding: AppSpacing.cardPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                const Icon(
                  Icons.lock_outline_rounded,
                  size: 16,
                  color: AppColors.privatePrimary,
                ),
                const SizedBox(width: 6),
                Text(
                  point.category.label,
                  style: textTheme.labelSmall?.copyWith(
                    color: AppColors.privatePrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.xxs),
            Text(point.title, style: textTheme.titleMedium),
            const SizedBox(height: AppSpacing.xxs),
            Text(
              '${point.lat.toStringAsFixed(5)}, ${point.lng.toStringAsFixed(5)}',
              style: AppTypography.tabularLabel(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Builder(
              builder: (context) {
                final isLargeText =
                    MediaQuery.textScalerOf(context).scale(14) > 18;
                final openBtn = FilledButton.icon(
                  onPressed: onOpenDetail,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.privatePrimary,
                  ),
                  icon: const Icon(Icons.open_in_full_rounded, size: 18),
                  label: const Text('Открыть'),
                );
                final mapBtn = OutlinedButton.icon(
                  onPressed: onOpenMap,
                  icon: const Icon(Icons.map_outlined, size: 20),
                  label: const Text('На карте'),
                );
                if (isLargeText) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      openBtn,
                      const SizedBox(height: AppSpacing.xs),
                      mapBtn,
                    ],
                  );
                }
                return Row(
                  children: <Widget>[
                    Expanded(child: openBtn),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(child: mapBtn),
                  ],
                );
              },
            ),
          ],
        ),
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
        padding: AppSpacing.cardPadding,
        child: Row(
          children: <Widget>[
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.springSoft,
                borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
              ),
              child: const Icon(
                Icons.offline_pin_rounded,
                color: AppColors.springPrimary,
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text('Доступно без сети', style: textTheme.titleSmall),
                  const SizedBox(height: AppSpacing.xxs),
                  Text(
                    'Карточки с микро-картой 2×2\u00A0км и GPS\u2011компасом (Этап 6)',
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.xs),
            Semantics(
              label: 'Сохранено $savedCount из $limit карточек',
              excludeSemantics: true,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.sm,
                  vertical: AppSpacing.xxs,
                ),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSecondary,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusSm),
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
        padding: AppSpacing.cardPadding,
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
                      const SizedBox(height: AppSpacing.xxs),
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
            const SizedBox(height: AppSpacing.xs),
            Text(
              '${point.lat.toStringAsFixed(5)}, ${point.lng.toStringAsFixed(5)}',
              style: AppTypography.tabularLabel(
                fontSize: 12,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            Builder(
              builder: (context) {
                final isLargeText =
                    MediaQuery.textScalerOf(context).scale(14) > 18;
                final compassBtn = FilledButton.icon(
                  onPressed: onOpenCompass,
                  style: FilledButton.styleFrom(backgroundColor: _accent),
                  icon: const Icon(Icons.explore_rounded, size: 20),
                  label: const Text('Компас'),
                );
                final mapBtn = OutlinedButton.icon(
                  onPressed: onOpenMap,
                  icon: const Icon(Icons.map_outlined, size: 20),
                  label: const Text('На карте'),
                );
                if (isLargeText) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      compassBtn,
                      const SizedBox(height: AppSpacing.xs),
                      mapBtn,
                    ],
                  );
                }
                return Row(
                  children: <Widget>[
                    Expanded(child: compassBtn),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(child: mapBtn),
                  ],
                );
              },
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
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.lg,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Align(
              alignment: Alignment.centerLeft,
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: softBg,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                ),
                child: Icon(icon, color: accent, size: 24),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(title, style: textTheme.titleLarge),
            const SizedBox(height: AppSpacing.xs),
            Text(
              body,
              style: textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
                height: 1.45,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton.icon(
              onPressed: onPressed,
              icon: const Icon(Icons.arrow_forward_rounded, size: 20),
              label: Text(ctaLabel),
            ),
          ],
        ),
      ),
    );
  }
}
