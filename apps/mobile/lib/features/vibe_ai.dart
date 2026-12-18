import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class VibeAIPage extends ConsumerStatefulWidget {
  const VibeAIPage({super.key});

  @override
  ConsumerState<VibeAIPage> createState() => _VibeAIPageState();
}

class _VibeAIPageState extends ConsumerState<VibeAIPage> {
  int? _home;
  int? _away;
  int _days = 365;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('VibeAI')),
    body: PageList(
      children: [
        Text(
          tr(
            'Consultant statistique transparent : calculs déterministes, résultats validés et données de ton compte. Pas d’IA générative, de pronostic futur ni de conseil de mise.',
            'Transparent statistical guide: deterministic calculations from settled results and your account data. No generative AI, future predictions or betting advice.',
          ),
          style: context.text.bodyMedium!.copyWith(color: context.pv.muted),
        ),
        const SectionTitle('Ton VibeRank'),
        Read(query('vibeai_player'), (context, data) {
          final summary = data as Json;
          final picks = summary['picks'] as Json;
          final played = picks['played'] as int;
          final sports = (summary['sports'] as List).cast<Json>();
          final qualified = sports
              .where((sport) => sport['qualified'] == true)
              .toList();
          final specialty = qualified.isEmpty ? null : qualified.first;
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr(
                      '$played scores classés sur les 365 derniers jours · ${picks['points']} points',
                      '$played ranked picks in the last 365 days · ${picks['points']} points',
                    ),
                    style: context.text.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    played < 10
                        ? tr(
                            'Échantillon trop petit pour tirer une conclusion fiable. Il faut au moins 10 scores dans une discipline.',
                            'Too few results for a reliable conclusion. At least 10 picks in one sport are needed.',
                          )
                        : tr(
                            '${percent(picks['hits'] as int, played)} de bons résultats · ${picks['exacts']} scores exacts',
                            '${percent(picks['hits'] as int, played)} correct outcomes · ${picks['exacts']} exact scores',
                          ),
                    style: context.text.bodyMedium,
                  ),
                  if (specialty != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      tr(
                        'Discipline la plus précise avec un échantillon suffisant : ${specialty['name_fr']} (${percent(specialty['hits'] as int, specialty['played'] as int)} sur ${specialty['played']} scores).',
                        'Most accurate sport with a sufficient sample: ${specialty['name_en']} (${percent(specialty['hits'] as int, specialty['played'] as int)} over ${specialty['played']} picks).',
                      ),
                      style: context.text.bodyMedium,
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
        const SectionTitle('Comparer deux équipes'),
        Read(query('vibeai_teams'), (context, data) {
          final teams = (data as List).cast<Json>();
          if (teams.isEmpty) {
            return EmptyState(
              Icons.insights_outlined,
              tr(
                'Données vérifiées indisponibles',
                'Verified data unavailable',
              ),
              tr(
                'Le comparateur attend au moins trois résultats réglés par équipe, provenant de sources dont les droits sont approuvés.',
                'The comparison needs at least three settled results per team from sources with approved rights.',
              ),
            );
          }
          Json? team(int? id) => id == null
              ? null
              : teams.where((item) => item['id'] == id).firstOrNull;
          String label(Json item) =>
              '${item['name']} · ${tr(item['sport_fr'] as String, item['sport_en'] as String)}';
          final home = team(_home);
          final sport = home?['sport'] as String?;
          final options = sport == null
              ? teams
              : teams.where((item) => item['sport'] == sport).toList();
          final homeValue = options.any((item) => item['id'] == _home)
              ? _home
              : null;
          final awayValue = options.any((item) => item['id'] == _away)
              ? _away
              : null;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<int>(
                key: ValueKey('vibeai-home-${homeValue ?? 'none'}'),
                initialValue: homeValue,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: tr('Première équipe', 'First team'),
                ),
                items: [
                  for (final item in teams)
                    DropdownMenuItem(
                      value: item['id'] as int,
                      child: Text(
                        label(item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _home = value;
                  if (team(_away)?['sport'] != team(value)?['sport']) {
                    _away = null;
                  }
                }),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                key: ValueKey('vibeai-away-${awayValue ?? 'none'}'),
                initialValue: awayValue,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: tr('Deuxième équipe', 'Second team'),
                ),
                items: [
                  for (final item in options)
                    DropdownMenuItem(
                      value: item['id'] as int,
                      child: Text(
                        label(item),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => _away = value),
              ),
              const SizedBox(height: 10),
              SegmentedButton<int>(
                segments: [
                  ButtonSegment(value: 90, label: Text(tr('90 j', '90 d'))),
                  ButtonSegment(value: 365, label: Text(tr('1 an', '1 year'))),
                  ButtonSegment(
                    value: 730,
                    label: Text(tr('2 ans', '2 years')),
                  ),
                ],
                selected: {_days},
                onSelectionChanged: (value) =>
                    setState(() => _days = value.first),
              ),
              if (_home != null && _away != null && _home != _away) ...[
                const SizedBox(height: 12),
                Read(
                  query('vibeai_compare', {
                    'p_home': _home,
                    'p_away': _away,
                    'p_days': _days,
                  }),
                  (context, data) => _comparison(context, data as Json),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                tr(
                  'Les statistiques décrivent les résultats passés, elles ne prédisent pas un match. Source et dernière mise à jour affichées avec les données.',
                  'Statistics describe past results; they do not predict a match. Sources and latest update are shown with the data.',
                ),
                style: context.text.bodySmall,
              ),
            ],
          );
        }),
      ],
    ),
  );

  Widget _comparison(BuildContext context, Json comparison) {
    final home = comparison['home'] as Json;
    final away = comparison['away'] as Json;
    final meetings = (comparison['head_to_head'] as List).cast<Json>();
    String average(Json team, String key) =>
        (team[key] as num).toStringAsFixed(2);
    String date(String? value) => value == null
        ? tr('inconnue', 'unknown')
        : '${dayLabel(DateTime.parse(value).toLocal())} ${hour(DateTime.parse(value).toLocal())}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final team in [home, away])
          Card(
            child: ListTile(
              title: Text(team['name'] as String),
              subtitle: Text(
                tr(
                  '${team['played']} matchs · ${team['wins']} V / ${team['draws']} N / ${team['losses']} D · forme ${team['form']}',
                  '${team['played']} matches · ${team['wins']} W / ${team['draws']} D / ${team['losses']} L · form ${team['form']}',
                ),
              ),
              trailing: Text(
                '${average(team, 'average_scored')} / ${average(team, 'average_conceded')}',
              ),
            ),
          ),
        Text(
          tr(
            'Buts/points marqués · concédés par match',
            'Scored · conceded per match',
          ),
          style: context.text.bodySmall,
        ),
        SectionTitle(tr('Confrontations directes', 'Head-to-head')),
        if (meetings.isEmpty)
          Text(
            tr(
              'Aucune confrontation directe dans la période choisie.',
              'No head-to-head matches in the selected period.',
            ),
            style: context.text.bodyMedium,
          )
        else
          Card(
            child: Column(
              children: [
                for (final match in meetings)
                  ListTile(
                    title: Text(
                      '${match['home']} ${match['home_score']} – ${match['away_score']} ${match['away']}',
                    ),
                    subtitle: Text(
                      '${date(match['kickoff'] as String?)} · ${match['source']}',
                    ),
                  ),
              ],
            ),
          ),
        Text(
          tr(
            'Sources : ${((comparison['sources'] as List).cast<String>()).join(', ')} · actualisé le ${date(comparison['as_of'] as String?)}.',
            'Sources: ${((comparison['sources'] as List).cast<String>()).join(', ')} · updated ${date(comparison['as_of'] as String?)}.',
          ),
          style: context.text.bodySmall,
        ),
      ],
    );
  }
}
