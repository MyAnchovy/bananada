import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/data/repositories/point_repository.dart';
import 'package:bananada/data/services/supabase_point_service.dart';
import 'package:bananada/domain/models/map_point.dart';
import 'package:bananada/domain/models/moderation_models.dart';
import 'package:bananada/domain/models/point_detail.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Signed-in Profile additions for Stage 5:
/// 1. Moderator Queue shortcut card (Keepers & Admins only).
/// 2. 1-tap Telegram Bot (`@bananada_bot`) connection & notification toggles.
/// 3. Author's own tea caches status list (pending moderation / active / rejected).
class TelegramModerationPanel extends StatefulWidget {
  const TelegramModerationPanel({
    required this.profile,
    required this.pointRepository,
    super.key,
  });

  final UserProfile? profile;
  final PointRepository pointRepository;

  @override
  State<TelegramModerationPanel> createState() =>
      _TelegramModerationPanelState();
}

class _TelegramModerationPanelState extends State<TelegramModerationPanel> {
  TelegramLinkStatus? _tgStatus;
  List<MapPoint> _myCaches = const <MapPoint>[];
  int _pendingModerationCount = 0;
  bool _isBusy = false;

  bool get _isModerator {
    final trust = widget.profile?.trustLevel;
    return trust == TrustLevel.keeper || trust == TrustLevel.admin;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant TelegramModerationPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile?.id != widget.profile?.id ||
        oldWidget.profile?.trustLevel != widget.profile?.trustLevel) {
      _load();
    }
  }

  Future<void> _load() async {
    final statusFuture = widget.pointRepository.fetchTelegramLinkStatus();
    final cachesFuture = widget.pointRepository.fetchMyCaches();
    Future<ModerationQueue?>? modFuture;
    if (_isModerator) {
      modFuture = widget.pointRepository
          .fetchModerationQueue()
          .then<ModerationQueue?>((q) => q)
          .catchError((_) => null);
    }

    final status = await statusFuture;
    final caches = await cachesFuture;
    final modQueue = modFuture != null ? await modFuture : null;
    if (!mounted) return;
    setState(() {
      _tgStatus = status;
      _myCaches = caches;
      _pendingModerationCount = modQueue?.totalCount ?? 0;
    });
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _connectTelegram() async {
    setState(() => _isBusy = true);
    try {
      final token = await widget.pointRepository.createTelegramLinkToken();
      final uri = Uri.tryParse(token.deepLink);
      if (uri != null) {
        final launched = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (!launched) {
          _showSnack(
            'Откройте @${AppLinks.telegramBotUsername} в Telegram и нажмите Start.',
          );
        }
      }
    } on PointServiceException catch (error) {
      _showSnack(error.message);
    } catch (_) {
      _showSnack('Не удалось открыть Telegram-бота. Попробуйте позже.');
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _unlinkTelegram() async {
    setState(() => _isBusy = true);
    try {
      await widget.pointRepository.unlinkTelegram();
      if (mounted) {
        setState(() {
          _tgStatus = (_tgStatus ?? const TelegramLinkStatus(isLinked: false))
              .copyWith(isLinked: false);
        });
        _showSnack('Telegram отключён.');
      }
    } on PointServiceException catch (error) {
      _showSnack(error.message);
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _togglePref({
    bool? notifyCacheFound,
    bool? notifyNewCache,
  }) async {
    final current = _tgStatus;
    if (current == null) return;
    setState(() {
      _tgStatus = current.copyWith(
        notifyCacheFound: notifyCacheFound,
        notifyNewCache: notifyNewCache,
      );
    });
    try {
      await widget.pointRepository.updateTelegramNotificationPrefs(
        notifyCacheFound: notifyCacheFound,
        notifyNewCache: notifyNewCache,
      );
    } catch (_) {
      if (mounted) {
        setState(() => _tgStatus = current);
        _showSnack('Не удалось сохранить настройку уведомлений.');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final isLinked = _tgStatus?.isLinked == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        // 1. Moderator Queue shortcut (Keepers & Admins)
        if (_isModerator) ...<Widget>[
          Card(
            color: AppColors.eighthCupSoft.withValues(alpha: 0.72),
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: AppColors.eighthCupText.withValues(alpha: 0.14),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.gavel_rounded,
                  color: AppColors.eighthCupText,
                ),
              ),
              title: Text(
                'Очередь модерации',
                style: textTheme.titleSmall?.copyWith(
                  color: AppColors.eighthCupText,
                ),
              ),
              subtitle: Text(
                _pendingModerationCount > 0
                    ? 'Ждут проверки: $_pendingModerationCount'
                    : 'Проверка новых тайников и жалоб',
                style: textTheme.bodySmall,
              ),
              trailing: const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.eighthCupText,
              ),
              onTap: () async {
                await context.push('/moderation');
                if (mounted) {
                  _load();
                }
              },
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
        ],

        // 2. Telegram bot link & notification preferences
        Card(
          child: Padding(
            padding: AppSpacing.cardPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    const Icon(
                      Icons.send_rounded,
                      size: 22,
                      color: AppColors.springPrimary,
                    ),
                    const SizedBox(width: AppSpacing.xs),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Telegram-бот @${AppLinks.telegramBotUsername}',
                          style: textTheme.titleMedium,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _load,
                      tooltip: 'Проверить статус подключения Telegram',
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: AppSpacing.xxs),
                Text(
                  isLinked
                      ? (_isModerator
                          ? 'Telegram подключён: сюда приходят тайники на проверку (с кнопками), экстренные сигналы и находки.'
                          : 'Telegram подключён: уведомления о проверке тайников и находках активны.')
                      : (_isModerator
                          ? 'Подключите бота в одно касание, чтобы получать новые чайные тайники с фото контейнера и кнопки модерации прямо в Telegram.'
                          : 'Подключите бота, чтобы узнавать, когда ваш тайник одобрен или найден.'),
                  style: textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                if (!isLinked)
                  FilledButton.icon(
                    onPressed: _isBusy ? null : _connectTelegram,
                    style: FilledButton.styleFrom(
                      backgroundColor: AppColors.springPrimary,
                    ),
                    icon: const Icon(Icons.link_rounded, size: 20),
                    label: const Text('Подключить Telegram'),
                  )
                else ...<Widget>[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _tgStatus?.notifyCacheFound ?? true,
                    onChanged: (v) => _togglePref(notifyCacheFound: v),
                    activeThumbColor: AppColors.surfacePrimary,
                    activeTrackColor: AppColors.springPrimary,
                    title: Text(
                      'Находки моих тайников',
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _tgStatus?.notifyNewCache ?? true,
                    onChanged: (v) => _togglePref(notifyNewCache: v),
                    activeThumbColor: AppColors.surfacePrimary,
                    activeTrackColor: AppColors.springPrimary,
                    title: Text(
                      'Новые тайники сообщества',
                      style: textTheme.bodyMedium?.copyWith(
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xxs),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: _isBusy ? null : _unlinkTelegram,
                      child: const Text('Отключить Telegram'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),

        // 3. User's own tea caches status list
        if (_myCaches.isNotEmpty) ...<Widget>[
          const SizedBox(height: AppSpacing.sm),
          Card(
            child: Padding(
              padding: AppSpacing.cardPadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Semantics(
                    header: true,
                    child: Text(
                      'Мои чайные тайники (${_myCaches.length})',
                      style: textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  for (final cache in _myCaches)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.inventory_2_outlined,
                        color: AppColors.cachePrimary,
                      ),
                      title: Text(cache.title, style: textTheme.titleSmall),
                      subtitle: Text(
                        cache.cacheStatus?.label ?? 'Тайник',
                        style: textTheme.bodySmall,
                      ),
                      trailing: const Icon(
                        Icons.chevron_right_rounded,
                        color: AppColors.textMuted,
                      ),
                      onTap: () =>
                          context.push('/point/${cache.id}', extra: cache),
                    ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
