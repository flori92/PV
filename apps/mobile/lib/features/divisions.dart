import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class DivisionPage extends StatelessWidget {
  const DivisionPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Ma division', 'My division'))),
    body: PageList(
      children: [
        Read(query('my_division'), (context, data) {
          if (data == null) {
            return EmptyState(
              Icons.emoji_events_outlined,
              tr('Pas de saison en cours', 'No active season'),
              tr(
                'Les divisions reprennent au début de la prochaine saison.',
                'Divisions resume when the next season starts.',
              ),
            );
          }
          final division = data as Json;
          final tier = division['tier'] as String;
          final projected = division['projected_tier'] as String?;
          final board = (division['board'] as List).cast<Json>();
          final movement = switch (division['movement']) {
            'promotion' => tr('Promotion en vue', 'Promotion in sight'),
            'relegation' => tr('Risque de rétrogradation', 'Relegation risk'),
            'maintain' => tr('Maintien en vue', 'Staying in this tier'),
            _ => tr('Classement provisoire', 'Provisional standings'),
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              tr(
                                'Saison ${division['season']}',
                                'Season ${division['season']}',
                              ),
                              style: context.text.titleLarge,
                            ),
                          ),
                          RankBadge(tier),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        division['rank'] == null
                            ? tr(
                                'Pas encore classé dans cette saison.',
                                'Not ranked in this season yet.',
                              )
                            : tr(
                                '${ordinal(division['rank'] as int)} sur ${division['players']} · ${division['points']} points',
                                '${ordinal(division['rank'] as int)} of ${division['players']} · ${division['points']} points',
                              ),
                        style: context.text.bodyMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        projected == null
                            ? tr(
                                '$movement. La projection démarre à 100 joueurs éligibles.',
                                '$movement. Projections start at 100 eligible players.',
                              )
                            : tr(
                                '$movement · division estimée : $projected',
                                '$movement · estimated tier: $projected',
                              ),
                        style: context.text.bodyMedium!.copyWith(
                          color: context.pv.muted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr(
                          '${division['eligible_players']} joueurs éligibles sur 100 requis · minimum 10 matchs sur 3 journées pour être éligible.',
                          '${division['eligible_players']} eligible players; 100 required · at least 10 picks over 3 matchdays to qualify.',
                        ),
                        style: context.text.bodySmall,
                      ),
                    ],
                  ),
                ),
              ),
              const SectionTitle('VibeRank'),
              if (board.isEmpty)
                Text(
                  tr(
                    'Les scores de ta division apparaîtront ici.',
                    'Your division scores will appear here.',
                  ),
                  style: context.text.bodyMedium,
                )
              else
                Card(
                  child: Column(
                    children: [
                      for (final row in board)
                        ListTile(
                          leading: CircleAvatar(child: Text('${row['rank']}')),
                          title: Text(
                            (row['user'] as Json)['pseudo'] as String? ??
                                tr('Joueur masqué', 'Hidden player'),
                          ),
                          subtitle: Text(
                            tr(
                              '${row['points']} points · ${row['played']} scores',
                              '${row['points']} points · ${row['played']} picks',
                            ),
                          ),
                          trailing: row['me'] == true
                              ? const Icon(Icons.person, semanticLabel: 'You')
                              : null,
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'La projection est indicative et dépend des résultats validés. Jouer reste gratuit : les jetons ne modifient jamais le classement.',
                  'The projection is indicative and depends on settled results. Playing is free: tokens never affect the leaderboard.',
                ),
                style: context.text.bodySmall,
              ),
            ],
          );
        }),
      ],
    ),
  );
}

class HallOfFamePage extends StatelessWidget {
  const HallOfFamePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Hall of Fame', 'Hall of Fame'))),
    body: PageList(
      children: [
        Text(
          tr(
            'Les saisons clôturées des joueurs ayant activé le partage et rendu leur profil public.',
            'Closed seasons from players who enabled sharing and made their profile public.',
          ),
          style: context.text.bodyMedium!.copyWith(color: context.pv.muted),
        ),
        const SizedBox(height: 12),
        Read(query('hall_of_fame'), (context, data) {
          final players = (data as List).cast<Json>();
          if (players.isEmpty) {
            return EmptyState(
              Icons.emoji_events_outlined,
              tr('Le palmarès arrive', 'The Hall of Fame is coming'),
              tr(
                'Il apparaîtra dès qu’une saison sera clôturée par des joueurs qui partagent publiquement leur activité.',
                'It will appear once a season closes with players who publicly share their activity.',
              ),
            );
          }
          return Card(
            child: Column(
              children: [
                for (final (index, player) in players.indexed)
                  ListTile(
                    leading: CircleAvatar(
                      backgroundColor: index == 0 ? context.pv.gold : null,
                      child: Text('${index + 1}'),
                    ),
                    title: Text(
                      player['pseudo'] as String? ?? tr('Joueur', 'Player'),
                    ),
                    subtitle: Text(
                      tr(
                        '${player['wins']} saisons gagnées · ${player['podiums']} podiums',
                        '${player['wins']} season wins · ${player['podiums']} podiums',
                      ),
                    ),
                    trailing: Text(
                      '${player['points']} pts',
                      style: context.text.titleSmall,
                    ),
                  ),
              ],
            ),
          );
        }),
      ],
    ),
  );
}
