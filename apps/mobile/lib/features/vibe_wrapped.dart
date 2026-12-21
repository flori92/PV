import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class VibeWrappedPage extends ConsumerWidget {
  const VibeWrappedPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: const Text('VibeWrapped')),
    body: SafeArea(child: PageList(children: [
      Text(tr('Ton bilan des 12 derniers mois, calculé sur tes pronostics réglés : scores VibeRank et choix de tes tickets.', 'Your last 12 months, from your settled picks: VibeRank scores and ticket selections.'), style: context.text.bodyMedium),
      Read(query('my_stats', {'p_days': 365}), (context, data) {
        final stats = data as Json;
        final picks = stats['picks'] as Json;
        final tickets = stats['tickets'] as Json;
        final sports = (stats['all'] as List? ?? const []).cast<Json>().where((s) => (s['played'] as int) > 0).toList()
          ..sort((a, b) => (b['played'] as int).compareTo(a['played'] as int));
        final played = sports.fold(0, (n, s) => n + (s['played'] as int)), hits = sports.fold(0, (n, s) => n + (s['won'] as int));
        final ranked = picks['played'] as int, chosen = played - ranked, right = hits - (picks['hits'] as int);
        final exacts = picks['exacts'] as int;
        final pseudo = ref.watch(profileProvider)?['pseudo'] as String? ?? tr('Joueur', 'Player');
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const SizedBox(height: 8),
          Card(child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr('TON ANNÉE SPORTIVE', 'YOUR SPORTS YEAR'), style: context.text.labelLarge),
              const SizedBox(height: 8),
              Text(tr('$pseudo, voici ton bilan', '$pseudo, here is your recap'), style: context.text.headlineSmall),
              const SizedBox(height: 16),
              Row(children: [
                _Stat(tr('PRÉCISION', 'ACCURACY'), percent(hits, played)),
                _Stat(tr('PRONOSTICS', 'PICKS'), num0(played)),
                _Stat(tr('SCORES EXACTS', 'EXACT SCORES'), num0(exacts)),
              ]),
              const SizedBox(height: 12),
              Text(tr('VibeRank : ${picks['hits']} bon${(picks['hits'] as int) > 1 ? 's' : ''} résultat${(picks['hits'] as int) > 1 ? 's' : ''} sur $ranked, ${picks['points']} points', 'VibeRank: ${picks['hits']} right out of $ranked, ${picks['points']} points'), style: context.text.bodyMedium),
              Text(tr('Tickets : $right bon${right > 1 ? 's' : ''} choix sur $chosen, ${tickets['won']} ticket${(tickets['won'] as int) > 1 ? 's' : ''} gagné${(tickets['won'] as int) > 1 ? 's' : ''} sur ${tickets['settled']}', 'Tickets: $right right out of $chosen selections, ${tickets['won']} won out of ${tickets['settled']}'), style: context.text.bodyMedium),
            ]),
          )),
          SectionTitle(tr('Tes sports les plus joués', 'Your most-played sports')),
          if (sports.isEmpty)
            EmptyState(Icons.insights_outlined, tr('Pas encore de pronostic réglé', 'No settled picks yet'), tr('Tes pronostics apparaîtront ici une fois les matchs terminés.', 'Your picks will show here once the matches are over.'))
          else
            Card(child: Column(children: [
              for (final (i, sport) in sports.take(3).indexed)
                ListTile(
                  leading: Text('${i + 1}', style: context.text.titleLarge),
                  title: Text(sport[appLang] as String),
                  subtitle: Text(tr('${sport['won']} justes sur ${sport['played']}', '${sport['won']} right out of ${sport['played']}')),
                  trailing: Text(percent(sport['won'] as int, sport['played'] as int), style: context.text.titleMedium),
                ),
            ])),
          const SizedBox(height: 12),
          AsyncButton(tr('Partager mon bilan', 'Share my recap'), () => _share(context, played, hits, picks['exacts'] as int, sports), icon: Icons.ios_share),
          const SizedBox(height: 8),
          Text(tr('Période glissante de 365 jours. Ton solde et tes mises ne sont pas inclus dans le partage.', 'Rolling 365-day period. Your balance and stakes are not included when sharing.'), style: context.text.bodySmall),
        ]);
      }),
    ])),
  );

  Future<void> _share(BuildContext context, int played, int hits, int exacts, List<Json> sports) async {
    final topSport = sports.isEmpty ? null : sports.first[appLang] as String;
    final text = tr(
      'Mon VibeWrapped PredVibe : $played pronostics, ${percent(hits, played)} de précision et $exacts scores exacts${topSport == null ? '' : ' · sport favori : $topSport'}. Et toi ? Jeu gratuit, sans mise.',
      'My PredVibe VibeWrapped: $played picks, ${percent(hits, played)} accuracy and $exacts exact scores${topSport == null ? '' : ' · top sport: $topSport'}. How did you do? Free game, no stakes.',
    );
    try {
      await SharePlus.instance.share(ShareParams(text: text));
    } on PlatformException catch (e) {
      if (context.mounted) toast(context, e.message ?? tr('Impossible de partager le bilan.', 'Could not share the recap.'));
    } on MissingPluginException {
      if (context.mounted) toast(context, tr('Le partage n’est pas disponible dans cette version.', 'Sharing is unavailable in this build.'));
    }
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);
  final String label, value;
  @override
  Widget build(BuildContext context) => Expanded(child: Column(children: [
    Text(value, style: context.text.titleLarge),
    const SizedBox(height: 2),
    Text(label, textAlign: TextAlign.center, style: context.text.labelSmall),
  ]));
}
