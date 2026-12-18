import 'package:bananada/core/config/app_env.dart';
import 'package:bananada/ui/core/theme/app_colors.dart';
import 'package:bananada/ui/core/theme/app_spacing.dart';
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
            padding: AppSpacing.screenListPadding,
            children: <Widget>[
              // Hero header for «Бананада» with SVG logo
              Card(
                child: Padding(
                  padding: AppSpacing.cardPadding,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: <Widget>[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusCard,
                        ),
                        child: SvgPicture.asset(
                          AppLinks.logoAssetPath,
                          width: 72,
                          height: 72,
                          semanticsLabel: 'Логотип Бананада',
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              AppLinks.appName,
                              style: AppTypography.brandDisplay(fontSize: 26),
                            ),
                            const SizedBox(height: AppSpacing.xxs),
                            Text(
                              'Живая карта мест для чаепитий, родников с\u00A0замерами '
                              'воды и\u00A0бережных чайных тайников.',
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
              const SizedBox(height: AppSpacing.sm),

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
                        borderRadius: BorderRadius.circular(
                          AppSpacing.radiusCard,
                        ),
                        child: Padding(
                          padding: AppSpacing.cardPadding,
                          child: Row(
                            children: <Widget>[
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: AppColors.eighthCupSoft,
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusMd,
                                  ),
                                ),
                                child: const Icon(
                                  Icons.auto_stories_rounded,
                                  color: AppColors.eighthCupText,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: <Widget>[
                                    Text(
                                      'Легенда «Басё-ан»',
                                      style: textTheme.titleMedium,
                                    ),
                                    const SizedBox(height: AppSpacing.xxs),
                                    Text(
                                      'Монах Хуайсу, листья бацзяо и\u00A0сад поэта Басё',
                                      style: textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.xs),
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
                        padding: AppSpacing.cardPadding,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              'Китайский исток. В VIII веке монах и мастер каллиграфии '
                              'Хуайсу посадил вокруг своей кельи целую рощу деревьев '
                              'бацзяо и оттачивал письмо прямо на их широких свежих '
                              'листьях, когда не хватало бумаги. Так лист бацзяо стал '
                              'знаком открытости, живого творчества и красоты без пафоса.',
                              style: textTheme.bodyMedium?.copyWith(
                                color: AppColors.textPrimary,
                                height: 1.48,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              'Сад Басё-ан. Спустя века японский поэт-странник Мацуо '
                              'Басё пересадил подаренный учеником росток бацзяо у '
                              'своего скромного домика на берегу реки и назвал его '
                              'Басё-ан. Под шум дождя по широким листьям там собирались '
                              'друзья, кипятили воду, пили чай и делились историями из дорог.',
                              style: textTheme.bodyMedium?.copyWith(
                                color: AppColors.textPrimary,
                                height: 1.48,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.sm),
                            Text(
                              'Дух «Бананады». Мы переносим идею этого живого сада на '
                              'карту путешествий: собираем разные места для чаепитий '
                              'на природе и в городе, делимся родниками с замерами воды '
                              'и оставляем друг другу чайные тайники.',
                              style: textTheme.bodyMedium?.copyWith(
                                color: AppColors.textSecondary,
                                height: 1.48,
                              ),
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            TextButton.icon(
                              onPressed: () => WelcomeLegendDialog.show(context),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.xs,
                                ),
                              ),
                              icon: const Icon(
                                Icons.menu_book_rounded,
                                size: 20,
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
              const SizedBox(height: AppSpacing.sm),

              // Editorial filter button: «Одобрено „Восьмой чашей“»
              Semantics(
                button: true,
                child: Material(
                  color: AppColors.eighthCupSoft,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
                    side: BorderSide(
                      color: AppColors.eighthCupGold.withValues(alpha: 0.65),
                    ),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _openVerifiedPointsOnMap,
                    child: Padding(
                      padding: AppSpacing.cardPadding,
                      child: Row(
                        children: <Widget>[
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: AppColors.eighthCupText,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusMd,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.verified_rounded,
                              color: AppColors.surfacePrimary,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Одобрено «Восьмой\u00A0чашей»',
                                  style: textTheme.titleMedium?.copyWith(
                                    color: AppColors.eighthCupText,
                                  ),
                                ),
                                const SizedBox(height: AppSpacing.xxs),
                                Text(
                                  verifiedCount > 0
                                      ? 'Авторские точки на карте ($verifiedCount в этой области)'
                                      : 'Показать авторские точки на карте',
                                  style: AppTypography.tabularLabel(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.eighthCupText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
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
              const SizedBox(height: AppSpacing.sm),

              // Community & safety rules card (unified 24dp + 12dp = 36dp text rail)
              Card(
                child: Padding(
                  padding: AppSpacing.cardPadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(
                            Icons.shield_outlined,
                            size: 24,
                            color: AppColors.spotPrimary,
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'Правила сообщества и\u00A0безопасности',
                              style: textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      const _RuleItem(
                        icon: Icons.water_drop_outlined,
                        color: AppColors.springPrimary,
                        title: 'Родники и вода',
                        description:
                            'Замеры PPM и\u00A0pH носят справочный характер и\u00A0не\u00A0'
                            'заменяют анализ СЭС. Всегда кипятите воду для чая '
                            'и\u00A0отмечайте загрязнение, если заметили проблему.',
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      const _RuleItem(
                        icon: Icons.local_fire_department_outlined,
                        color: AppColors.spotPrimary,
                        title: 'Огонь, горелка и чистый след',
                        description:
                            'Проверяйте местный противопожарный режим перед '
                            'разведением огня, не\u00A0используйте горелку в\u00A0закрытых '
                            'помещениях и\u00A0забирайте весь мусор с\u00A0собой.',
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      const _RuleItem(
                        icon: Icons.inventory_2_outlined,
                        color: AppColors.cachePrimary,
                        title: 'Чайные тайники',
                        description:
                            'Разрешён только жёсткий прозрачный контейнер '
                            'с\u00A0читаемой наружной запиской и\u00A0чаем в\u00A0чистом '
                            'подписанном пакете или фабричной упаковке (без '
                            'фольги, изоленты и\u00A0прикопов). Подозрительные '
                            'свёртки не\u00A0трогайте: сразу нажимайте красную '
                            'кнопку тревоги.',
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.sm),

              // Clean modern integration card: «Создано проектом „Восьмая чаша“»
              Card(
                color: AppColors.surfacePrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
                  side: const BorderSide(color: AppColors.borderStrong),
                ),
                child: Padding(
                  padding: AppSpacing.cardPadding,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              color: AppColors.brandDeep,
                              borderRadius: BorderRadius.circular(
                                AppSpacing.radiusMd,
                              ),
                            ),
                            child: const Icon(
                              Icons.local_cafe_rounded,
                              color: AppColors.eighthCupSoft,
                              size: 24,
                            ),
                          ),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Создано проектом «Восьмая\u00A0чаша»',
                                  style: textTheme.titleMedium,
                                ),
                                const SizedBox(height: AppSpacing.xxs),
                                Text(
                                  'Чайные встречи, экспедиции за водой и\u00A0живое '
                                  'сообщество в\u00A0Telegram.',
                                  style: textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.md),
                      FilledButton.icon(
                        onPressed: () => _openExternalLink(
                          AppLinks.telegramChannelUrl,
                          'Telegram-канал',
                        ),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.brandDeep,
                          foregroundColor: AppColors.surfacePrimary,
                        ),
                        icon: const Icon(Icons.send_rounded, size: 20),
                        label: const Text('Telegram-канал «Восьмая\u00A0чаша»'),
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      OutlinedButton.icon(
                        onPressed: () => _openExternalLink(
                          AppLinks.websiteUrl,
                          'сайт 8cha.tilda.ws',
                        ),
                        icon: const Icon(Icons.language_rounded, size: 20),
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
        SizedBox(
          width: 24,
          child: Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, size: 20, color: color),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(title, style: textTheme.titleSmall),
              const SizedBox(height: AppSpacing.xxs),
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
