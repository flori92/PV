import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class FollowTeam extends ConsumerWidget {
  const FollowTeam(this.id, this.name, {super.key});
  final int id;
  final String name;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = (ref.watch(profileProvider)?['fav_teams'] as List? ?? [])
        .contains(id);
    return IconButton(
      tooltip:
          (on ? tr('Ne plus suivre ', 'Unfollow ') : tr('Suivre ', 'Follow ')) +
          name,
      icon: Icon(
        on
            ? Icons.notifications_active_rounded
            : Icons.notifications_none_rounded,
        color: on ? context.pv.accent : context.pv.muted,
        size: 21,
      ),
      onPressed: () async {
        final ok = await guard(
          context,
          () => ref.send('follow_team', {'p_team': id, 'p_follow': !on}),
        );
        if (ok && context.mounted) {
          toast(
            context,
            on
                ? tr('$name retiré des favoris', '$name unfollowed')
                : tr(
                    '$name ajouté · alertes dans Réglages',
                    '$name followed · manage alerts in Settings',
                  ),
          );
        }
      },
    );
  }
}

class TeamsPage extends ConsumerStatefulWidget {
  const TeamsPage({super.key});
  @override
  ConsumerState<TeamsPage> createState() => _TeamsState();
}

class _TeamsState extends ConsumerState<TeamsPage> {
  String _search = '';
  @override
  Widget build(BuildContext context) {
    final ids = ref.watch(profileProvider)?['fav_teams'] as List? ?? const [];
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Mes équipes', 'My teams')),
        actions: [
          IconButton(
            tooltip: tr('Réglages des alertes', 'Alert settings'),
            icon: const Icon(Icons.tune),
            onPressed: () => context.push('/settings'),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Text(
                    tr(
                      'Active la cloche pour retrouver les prochains matchs dans tes favoris et suivre leur déroulement.',
                      'Tap the bell to add upcoming games to Favourites and follow the action.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: tr('Rechercher une équipe', 'Find a team'),
                    ),
                    onChanged: (s) =>
                        setState(() => _search = s.trim().toLowerCase()),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Read(query('team_directory'), (context, data) {
                final list = (data as List)
                    .cast<Json>()
                    .where(
                      (x) =>
                          (x['name'] as String).toLowerCase().contains(_search),
                    )
                    .toList();
                list.sort((a, b) {
                  final x = ids.contains(a['id']), y = ids.contains(b['id']);
                  return x == y
                      ? (a['name'] as String).compareTo(b['name'] as String)
                      : x
                      ? -1
                      : 1;
                });
                if (list.isEmpty) {
                  return Center(
                    child: Text(tr('Aucune équipe trouvée', 'No team found')),
                  );
                }
                return ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final team = list[i],
                        name = team['name'] as String,
                        sport = team['sport'] as String;
                    return ListTile(
                      leading: Icon(sportIcon(sport)),
                      title: Text(name),
                      subtitle: Text(sportNames()[sport] ?? sport),
                      trailing: FollowTeam(team['id'] as int, name),
                    );
                  },
                );
              }),
            ),
          ],
        ),
      ),
    );
  }
}

String eventLabel(Json e) {
  final label = switch (e['kind']) {
    'goal' => tr('But', 'Goal'),
    'card' =>
      e['red'] == true
          ? tr('Carton rouge', 'Red card')
          : tr('Carton jaune', 'Yellow card'),
    'sub' => tr('Remplacement', 'Substitution'),
    'var' => 'VAR',
    _ => tr('Action', 'Event'),
  };
  final added = e['extra'] == null ? '' : '+${e['extra']}';
  return [
    if (e['minute'] != null) '${e['minute']}$added′',
    label,
    e['team'],
    e['player'],
    e['other'],
  ].whereType<String>().where((x) => x.isNotEmpty).join(' · ');
}

String matchAlert(String kind, Json p) {
  final fixture = [p['home'], p['away']].join(' – ');
  final line = switch (kind) {
    'lineups' => tr('Compositions disponibles', 'Lineups available'),
    'started' => tr('Coup d’envoi', 'Kick-off'),
    'halftime' => tr('Mi-temps', 'Half-time'),
    'score' => tr('Score actualisé', 'Score update'),
    'final' => tr('Score final', 'Final score'),
    'postponed' => tr('Match reporté', 'Postponed'),
    'cancelled' => tr('Match annulé', 'Cancelled'),
    'incident' => eventLabel(p['event'] as Json),
    _ => '',
  };
  final goal = p['goal'] as Json?;
  final share = p['domination'] as num?;
  return [
    fixture,
    p['score'],
    goal?['team'] == null
        ? line
        : tr('But pour ${goal!['team']}', 'Goal for ${goal['team']}'),
    goal?['player'],
    if (share != null) leadLabel(share, '${p['home']}', '${p['away']}'),
  ].whereType<String>().where((x) => x.isNotEmpty).join(' · ');
}

String leadLabel(num home, String h, String a) => home == 50
    ? tr('Match équilibré', 'Even game')
    : tr(
        '${home > 50 ? h : a} domine à ${home > 50 ? home : 100 - home} %',
        '${home > 50 ? h : a} on top, ${home > 50 ? home : 100 - home}%',
      );

String? _statName(String key) => switch (key) {
  'possession' => tr('Possession (%)', 'Possession (%)'),
  'xg' => tr('Buts attendus (xG)', 'Expected goals (xG)'),
  'shots' => tr('Tirs', 'Shots'),
  'on_target' => tr('Tirs cadrés', 'Shots on target'),
  'inside' => tr('Tirs dans la surface', 'Shots inside the box'),
  'outside' => tr('Tirs de loin', 'Shots outside the box'),
  'blocked' => tr('Tirs contrés', 'Blocked shots'),
  'passes' => tr('Passes réussies', 'Accurate passes'),
  'corners' => tr('Corners', 'Corners'),
  'fouls' => tr('Fautes', 'Fouls'),
  'saves' => tr('Arrêts du gardien', 'Saves'),
  _ => null,
};

class _Versus extends StatelessWidget {
  const _Versus(this.label, this.home, this.away);
  final String label;
  final num home, away;
  @override
  Widget build(BuildContext context) {
    final sum = home + away;
    final style = context.text.titleSmall!.copyWith(fontFeatures: tabular);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          Row(
            children: [
              Text('$home', style: style),
              Expanded(child: Text(label, textAlign: TextAlign.center)),
              Text('$away', style: style),
            ],
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: sum == 0 ? .5 : home / sum,
            minHeight: 6,
            borderRadius: BorderRadius.circular(3),
            color: context.pv.accent,
            backgroundColor: context.pv.muted.withValues(alpha: .35),
          ),
        ],
      ),
    );
  }
}

class MatchFeed extends StatelessWidget {
  const MatchFeed(this.fixture, {super.key});
  final Fixture fixture;
  @override
  Widget build(BuildContext context) {
    final f = fixture;
    final teams = (f.j['lineups'] as List? ?? []).cast<Json>();
    final events = (f.j['events'] as List? ?? []).cast<Json>();
    final stats = f.j['stats'] as Json? ?? const {};
    final rows = (stats['rows'] as List? ?? []).cast<Json>();
    final share = stats['home'] as num?;
    return PageList(
      children: [
        if (f.j['feed_at'] != null)
          Text(
            tr(
              'Relevé du ${dateTime(localDate(f.j['feed_at']))}',
              'Updated ${dateTime(localDate(f.j['feed_at']))}',
            ),
            style: context.text.bodySmall,
          ),
        if (share != null) ...[
          SectionTitle(tr('Domination', 'Momentum')),
          _Versus(leadLabel(share, f.home, f.away), share, 100 - share),
          Text(
            tr(
              'Estimation PredVibe d’après la possession ou les passes, les tirs et les buts attendus.',
              'PredVibe estimate from possession or passes, shots and expected goals.',
            ),
            style: context.text.bodySmall,
          ),
        ],
        SectionTitle(tr('Statistiques', 'Statistics')),
        if (rows.isEmpty)
          Text(
            tr(
              'Aucune statistique fournie pour ce match pour le moment.',
              'No statistics available for this game yet.',
            ),
          ),
        for (final r in rows)
          if (_statName(r['key'] as String) case final name?)
            _Versus(name, r['home'] as num, r['away'] as num),
        SectionTitle(tr('Fil du match', 'Match timeline')),
        if (events.isEmpty)
          Text(
            tr(
              'Aucune action confirmée pour le moment.',
              'No confirmed events yet.',
            ),
          ),
        for (final e in events.reversed)
          ListTile(
            leading: Icon(
              switch (e['kind']) {
                'goal' => Icons.sports_soccer,
                'card' => Icons.style,
                'sub' => Icons.swap_horiz,
                _ => Icons.tv,
              },
              color: e['kind'] == 'card'
                  ? (e['red'] == true ? Colors.red : Colors.amber)
                  : context.pv.accent,
            ),
            title: Text(eventLabel(e)),
          ),
        SectionTitle(tr('Compositions', 'Lineups')),
        if (teams.isEmpty)
          Text(
            tr(
              'Les compositions apparaîtront ici si la compétition les fournit.',
              'Lineups will appear here when available for this competition.',
            ),
          ),
        for (final team in teams)
          Card(
            child: ExpansionTile(
              initiallyExpanded: true,
              title: Text(team['team'] as String),
              subtitle: Text(
                [
                  team['formation'],
                  team['coach'],
                ].whereType<String>().join(' · '),
              ),
              children: [
                for (final key in ['starters', 'bench'])
                  if ((team[key] as List).isNotEmpty) ...[
                    Text(
                      key == 'starters'
                          ? tr('Titulaires', 'Starting XI')
                          : tr('Remplaçants', 'Substitutes'),
                      style: context.text.titleSmall,
                    ),
                    for (final player in (team[key] as List).cast<Json>())
                      ListTile(
                        dense: true,
                        leading: Text((player['number'] ?? '–').toString()),
                        title: Text(player['name'] as String),
                        trailing: Text(player['position'] as String? ?? ''),
                      ),
                  ],
              ],
            ),
          ),
      ],
    );
  }
}
