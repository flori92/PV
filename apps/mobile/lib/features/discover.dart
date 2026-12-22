import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/install.dart' as install;
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'home.dart' show installApp;

typedef _Entry = (IconData icon, String name, String help, String path);

/// Raccourcis de l'accueil : les pages les plus demandées, puis tout le reste.
class DiscoverStrip extends StatelessWidget {
  const DiscoverStrip({super.key});
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(children: [
      if (install.installable && MediaQuery.sizeOf(context).width < 1000)
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ActionChip(avatar: Icon(Icons.install_mobile, size: 18, color: context.pv.accent), label: Text(tr('Installer l’app', 'Install the app')), onPressed: () => installApp(context)),
        ),
      for (final (icon, label, path) in [
        (Icons.explore_outlined, tr('Tout découvrir', 'Discover all'), '/discover'),
        (Icons.ondemand_video, tr('Vidéos', 'Videos'), '/videos'),
        (Icons.storefront_outlined, tr('Boutique', 'Shop'), '/cosmetics'),
        (Icons.emoji_events_outlined, tr('Défis', 'Challenges'), '/challenges'),
        (Icons.quiz_outlined, 'VibeQuiz', '/quiz'),
        (Icons.trending_up, tr('Tendances', 'Trends'), '/trends'),
        (Icons.badge_outlined, tr('Ma carte', 'My card'), '/player-card'),
      ])
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ActionChip(avatar: Icon(icon, size: 18, color: context.pv.accent), label: Text(label), onPressed: () => context.push(path)),
        ),
    ]),
  );
}

/// Toutes les pages de l'app, rangées par usage.
class DiscoverPage extends StatelessWidget {
  const DiscoverPage({super.key});

  static List<(String, List<_Entry>)> _sections() => [
    (tr('Jouer', 'Play'), [
      (Icons.emoji_events_outlined, tr('Défis', 'Challenges'), tr('Last Man Standing, scores parfaits, duels', 'Last Man Standing, perfect scores, battles'), '/challenges'),
      (Icons.leaderboard_outlined, 'VibeRank', tr('Les 5 matchs de la semaine, sans jetons', 'The week’s 5 matches, no tokens'), '/rank'),
      (Icons.quiz_outlined, 'VibeQuiz', tr('Vise le million de points', 'Go for a million points'), '/quiz'),
      (Icons.groups_outlined, tr('Créer une ligue', 'Create a league'), tr('Entre amis ou ouverte à tous', 'With friends or open to all'), '/create-squad'),
    ]),
    (tr('Mon style', 'My style'), [
      (Icons.storefront_outlined, tr('Boutique', 'Shop'), tr('Photo, avatars et cadres à débloquer', 'Photo, avatars and frames to unlock'), '/cosmetics'),
      (Icons.star_outline, tr('Mes équipes', 'My teams'), tr('Les suivre et recevoir leurs alertes', 'Follow them and get alerts'), '/teams'),
      (Icons.badge_outlined, tr('Carte joueur', 'Player card'), tr('À partager avec tes amis', 'Share it with friends'), '/player-card'),
      (Icons.auto_awesome_outlined, 'VibeWrapped', tr('Ton année en chiffres', 'Your year in numbers'), '/wrapped'),
    ]),
    (tr('Classements', 'Rankings'), [
      (Icons.shield_outlined, tr('Ma division', 'My division'), tr('De Rookie à Legend', 'From Rookie to Legend'), '/division'),
      (Icons.workspace_premium_outlined, 'Hall of Fame', tr('Les champions des saisons', 'Season champions'), '/hall-of-fame'),
      (Icons.public, 'VibeNation', tr('Les pays s’affrontent', 'Countries face off'), '/nation'),
      (Icons.military_tech_outlined, 'VibeAwards', tr('Les prix de l’année', 'Awards of the year'), '/awards'),
    ]),
    (tr('Comprendre', 'Learn'), [
      (Icons.ondemand_video, tr('Vidéos du jour', 'Today’s videos'), tr('Résumés, buts et émissions', 'Highlights, goals and shows'), '/videos'),
      if (deskEnabled) (Icons.newspaper_outlined, tr('Journal', 'News'), tr('Deux éditions par jour', 'Two editions a day'), '/journal'),
      (Icons.trending_up, tr('Tendances', 'Trends'), tr('Ce que la communauté a joué', 'What the community picked'), '/trends'),
      (Icons.insights_outlined, tr('Mes statistiques', 'My statistics'), tr('Tes résultats en détail', 'Your results in detail'), '/stats'),
      (Icons.psychology_outlined, 'VibeAI', tr('Analyses calculées sur les résultats', 'Analysis computed from results'), '/vibe-ai'),
      (Icons.school_outlined, 'VibeAcademy', tr('Six leçons pour mieux jouer', 'Six lessons to play better'), '/academy'),
    ]),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Découvrir', 'Discover'))),
    body: SafeArea(child: PageList(children: [
      for (final (title, entries) in _sections()) ...[
        SectionTitle(title),
        Card(child: Column(children: [
          for (final (icon, name, help, path) in entries)
            ListTile(
              leading: CircleAvatar(backgroundColor: context.pv.accent.withValues(alpha: .15), child: Icon(icon, color: context.pv.accent)),
              title: Text(name),
              subtitle: Text(help),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push(path),
            ),
        ])),
      ],
    ])),
  );
}
