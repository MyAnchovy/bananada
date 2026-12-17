import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_typography.dart';
import 'package:bananada/ui/core/widgets/welcome_legend_dialog.dart';
import 'package:bananada/ui/features/map/view_models/map_view_model.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// Tab 3 («О проекте»): story of «Бананада» and legend «Басё-ан», quick filter
/// for editorial spots, community & safety rules, and clean integration card
/// for «Восьмая чаша» links.
class AboutScreen extends StatefulWidget {
  const AboutScreen({
    required this.mapViewModel,
    super.key,
  });

  final MapViewModel mapViewModel;

  @override
  State<AboutScreen> createState() => _AboutScreenState();
}

class _AboutScreenState extends State<AboutScreen> {
  bool _isLegendExpanded = false;

  Future<void> _openExternalLink(String rawUrl, String label) async {
    final uri = Uri.tryParse(rawUrl);
    if (uri == null || uri.scheme != 'https') {
      return;
    }
    try {
      final launched = await launchUrl(
        uri,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Не удалось открыть $label: $rawUrl')),
          );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(content: Text('Ссылка $label: $rawUrl')),
          );
      }
    }
  }

  void _openVerifiedPointsOnMap() {
    widget.mapViewModel.showOnly8ChaPoints();
    context.go('/map');
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('О проекте'),
      ),
      body: ListenableBuilder(
        listenable: widget.mapViewModel,
        builder: (context, _) {
          final verifiedCount = widget.mapViewModel.verifiedBy8ChaCount;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
            children: <Widget>[
              // Hero header for «Бананада» with SVG logo
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(18),
                        child: SvgPicture.asset(
                          AppLinks.logoAssetPath,
                          width: 72,
                          height: 72,
                          semanticsLabel: 'Логотип Бананада',
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              AppLinks.appName,
                              style: AppTypography.brandDisplay(fontSize: 26),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Живая карта мест для чаепитий, родников с замерами '
                              'воды и бережных чайных тайников.',
                              style: textTheme.bodyMedium?.copyWith(
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Expandable legend of «Басё-ан»
              Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Semantics(
                      button: true,
                      expanded: _isLegendExpanded,
                      child: InkWell(
                        onTap: () => setState(
                          () => _isLegendExpanded = !_isLegendExpanded,
                        ),
                        borderRadius: BorderRadius.circular(14),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: AppColors.eighthCupSoft,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: const Icon(
                                  Icons.auto_stories_rounded,
                                  color: AppColors.eighthCupText,
                                  size: 22,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      'Легенда «Басё-ан»',
                                      style: textTheme.titleMedium,
                                    ),
                                    Text(
                                      'Монах Хуайсу, листья бацзяо и обитель поэта Басё',
                                      style: textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                _isLegendExpanded
                                    ? Icons.keyboard_arrow_up_rounded
                                    : Icons.keyboard_arrow_down_rounded,
                                color: AppColors.textSecondary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (_isLegendExpanded) ...<Widget>[
                      const Divider(),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Китайский исток. В эпоху Тан монах и мастер каллиграфии '
                              'Хуайсу высадил вокруг своей кельи множество деревьев '
                              'бацзяо и упражнялся в письме прямо на их широких '
                              'зелёных листьях. Так бацзяо стал знаком простоты, '
                              'ясности и внимательного покоя.',
                              style: textTheme.bodyMedium?.copyWith(
                                color: AppColors.textPrimary,
                                height: 1.48,
                              ),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Путь Басё-ан. Спустя века японский поэт Мацуо Басё '
                              'посадил подаренный росток у своей скромной обители '
                              'Басё-ан: тихого пристанища для чая, друзей и долгих '
                              'дорог. «Бананада» наследует этот дух: делиться '
                              'хорошей водой и тихими точками без суеты.',
                              style: textTheme.bodyMedium?.copyWith(
                                color: AppColors.textSecondary,
                                height: 1.48,
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextButton.icon(
                              onPressed: () => WelcomeLegendDialog.show(context),
                              icon: const Icon(
                                Icons.menu_book_rounded,
                                size: 18,
                              ),
                              label: const Text('Показать открытку приветствия'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Editorial filter button: «Точки, проверенные Восьмой чашей»
              Semantics(
                button: true,
                child: Material(
                  color: AppColors.eighthCupSoft,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(
                      color: AppColors.eighthCupGold.withValues(alpha: 0.65),
                    ),
                  ),
                  child: InkWell(
                    onTap: _openVerifiedPointsOnMap,
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: AppColors.eighthCupText,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.verified_rounded,
                              color: AppColors.surfacePrimary,
                              size: 26,
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Точки, проверенные Восьмой чашей',
                                  style: textTheme.titleMedium?.copyWith(
                                    color: AppColors.eighthCupText,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  verifiedCount > 0
                                      ? 'Показать на карте ($verifiedCount в этой области)'
                                      : 'Включить фильтр авторских точек на карте',
                                  style: AppTypography.tabularLabel(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.eighthCupText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Icon(
                            Icons.arrow_forward_rounded,
                            color: AppColors.eighthCupText,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Community & safety rules card
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(
                            Icons.shield_outlined,
                            color: AppColors.spotPrimary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Правила сообщества и безопасности',
                              style: textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const _RuleItem(
                        icon: Icons.water_drop_outlined,
                        color: AppColors.springPrimary,
                        title: 'Родники и вода',
                        description:
                            'Замеры PPM и pH носят справочный характер и не '
                            'заменяют анализ СЭС. Всегда кипятите воду для чая '
                            'и отмечайте загрязнение, если заметили проблему.',
                      ),
                      const SizedBox(height: 10),
                      const _RuleItem(
                        icon: Icons.local_fire_department_outlined,
                        color: AppColors.spotPrimary,
                        title: 'Огонь, горелка и чистый след',
                        description:
                            'Проверяйте местный противопожарный режим перед '
                            'разведением огня, не используйте горелку в закрытых '
                            'помещениях и забирайте весь мусор с собой.',
                      ),
                      const SizedBox(height: 10),
                      const _RuleItem(
                        icon: Icons.inventory_2_outlined,
                        color: AppColors.cachePrimary,
                        title: 'Чайные тайники',
                        description:
                            'Разрешён только жёсткий прозрачный контейнер с '
                            'читаемой наружной запиской и чаем в чистом '
                            'подписанном пакете или фабричной упаковке (без '
                            'фольги, изоленты и прикопов). Подозрительные '
                            'свёртки не трогайте: сразу нажимайте красную '
                            'кнопку тревоги.',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Clean modern integration card: «Создано проектом „Восьмая чаша“»
              Card(
                color: AppColors.surfacePrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: AppColors.borderStrong),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: AppColors.brandDeep,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.local_cafe_rounded,
                              color: AppColors.eighthCupSoft,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Создано проектом «Восьмая чаша»',
                                  style: textTheme.titleMedium,
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Чайные встречи, экспедиции за водой и живое '
                                  'сообщество в Telegram.',
                                  style: textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: () => _openExternalLink(
                          AppLinks.telegramChannelUrl,
                          'Telegram-канал',
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.brandDeep,
                          foregroundColor: AppColors.surfacePrimary,
                        ),
                        icon: const Icon(Icons.send_rounded, size: 19),
                        label: const Text('Telegram-канал «Восьмая чаша»'),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () => _openExternalLink(
                          AppLinks.websiteUrl,
                          'сайт 8cha.tilda.ws',
                        ),
                        icon: const Icon(Icons.language_rounded, size: 19),
                        label: const Text('Сайт проекта 8cha.tilda.ws'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _RuleItem extends StatelessWidget {
  const _RuleItem({
    required this.icon,
    required this.color,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: textTheme.titleSmall),
              const SizedBox(height: 2),
              Text(
                description,
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
