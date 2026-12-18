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
      Text(tr('Ton bilan des 12 derniers mois, calculé à partir de tes scores réels.', 'Your last 12 months, based on your actual picks.'), style: context.text.bodyMedium),
      Read(query('my_stats', {'p_days': 365}), (context, data) {
        final stats = data as Json;
        final picks = stats['picks'] as Json;
        final tickets = stats['tickets'] as Json;
        final sports = (stats['sports'] as List).cast<Json>().where((s) => (s['played'] as int) > 0).toList()
          ..sort((a, b) => (b['played'] as int).compareTo(a['played'] as int));
        final played = picks['played'] as int;
        final hits = picks['hits'] as int;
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
                _Stat(tr('SCORES', 'PICKS'), num0(played)),
                _Stat(tr('EXACTS', 'EXACT'), num0(exacts)),
              ]),
              const SizedBox(height: 12),
              Text(tr('${picks['points']} points VibeRank · ${tickets['won']} tickets réussis sur ${tickets['settled']}', '${picks['points']} VibeRank points · ${tickets['won']} successful tickets out of ${tickets['settled']}'), style: context.text.bodyMedium),
            ]),
          )),
          SectionTitle(tr('Tes sports les plus joués', 'Your most-played sports')),
          if (sports.isEmpty)
            EmptyState(Icons.insights_outlined, tr('Pas encore de scores classés', 'No ranked picks yet'), tr('Tes prochains pronostics classés apparaîtront ici.', 'Your upcoming ranked picks will show here.'))
          else
            Card(child: Column(children: [
              for (final (i, sport) in sports.take(3).indexed)
                ListTile(
                  leading: Text('${i + 1}', style: context.text.titleLarge),
                  title: Text(sport[appLang] as String),
                  subtitle: Text('${sport['won']} ${tr('bons résultats', 'right results')}'),
                  trailing: Text('${sport['played']}', style: context.text.titleMedium),
                ),
            ])),
          const SizedBox(height: 12),
          AsyncButton(tr('Partager mon bilan', 'Share my recap'), () => _share(context, pseudo, picks, sports), icon: Icons.ios_share),
          const SizedBox(height: 8),
          Text(tr('Période glissante de 365 jours. Ton solde et tes mises ne sont pas inclus dans le partage.', 'Rolling 365-day period. Your balance and stakes are not included when sharing.'), style: context.text.bodySmall),
        ]);
      }),
    ])),
  );

  Future<void> _share(BuildContext context, String pseudo, Json picks, List<Json> sports) async {
    final played = picks['played'] as int, hits = picks['hits'] as int;
    final topSport = sports.isEmpty ? null : sports.first[appLang] as String;
    final text = tr(
      'Mon VibeWrapped PredVibe : $played scores joués, ${percent(hits, played)} de précision et ${picks['exacts']} scores exacts${topSport == null ? '' : ' · sport favori : $topSport'}. Et toi ? Jeu gratuit, sans mise.',
      'My PredVibe VibeWrapped: $played picks, ${percent(hits, played)} accuracy and ${picks['exacts']} exact scores${topSport == null ? '' : ' · top sport: $topSport'}. How did you do? Free game, no stakes.',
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
