// Défis V2 : Last Man Standing, Perfect Score, MultiSport, duels d'équipe, événements officiels et VibePredict.
// Aucun jeton n'est engagé : seuls des points, un classement et de l'XP.
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/countries.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/media.dart';
import '../core/widgets.dart';
import 'rank.dart';

String challengeKind(String k) => switch (k) {
  'lms' => 'Last Man Standing',
  'perfect' => 'Perfect Score',
  'multisport' => 'MultiSport Challenge',
  'battle' => 'VibeBattle',
  'predict' => 'VibePredict',
  _ => tr('Événement', 'Event'),
};

String challengeRules(Json c) => switch (c['kind']) {
  'lms' => tr('Chaque semaine, choisis une équipe qui doit gagner. Une équipe ne sert qu’une fois. Un nul, une défaite ou une semaine sans choix t’élimine. Le dernier en lice gagne.',
      'Each week, pick one team that must win. Each team can be used once. A draw, a loss or a week without a pick knocks you out. Last one standing wins.'),
  'perfect' => tr('Seul le score exact compte : 1 point par score parfait.', 'Only the exact score counts: 1 point per perfect score.'),
  'multisport' => tr('Choisis le vainqueur de matchs de plusieurs sports : 3 points par bon choix, plus 5 points par sport où tu as au moins un bon choix.',
      'Pick winners across several sports: 3 points per correct pick, plus 5 points for each sport with at least one correct pick.'),
  'battle' => (c['rules'] as Json?)?['mode'] == 'clubs'
      ? tr('Club contre club : les points VibeRank des cinq meilleurs membres de chaque club pendant la période.', 'Club vs club: VibeRank points of each club’s top five members during the period.')
      : tr('Deux équipes s’affrontent avec leurs points VibeRank de la période${(c['rules'] as Json?)?['exact_only'] == true ? ', scores exacts seulement' : ''}.',
          'Two teams face off with their VibeRank points for the period${(c['rules'] as Json?)?['exact_only'] == true ? ', exact scores only' : ''}.'),
  'predict' => tr('Réponds aux questions avant leur clôture. Les points sont attribués quand la réponse officielle est publiée.', 'Answer before each question closes. Points are awarded once the official answer is published.'),
  _ => tr('Score de chaque match : 3 points pour le bon résultat, 2 de plus pour le score exact.', 'Score each match: 3 points for the right result, 2 more for the exact score.'),
};

IconData challengeIcon(String k) => switch (k) {
  'lms' => Icons.person_off_outlined,
  'perfect' => Icons.gps_fixed,
  'multisport' => Icons.sports,
  'battle' => Icons.groups_2_outlined,
  'predict' => Icons.psychology_alt_outlined,
  _ => Icons.celebration_outlined,
};

Future<void> joinChallengeWithCode(BuildContext context, WidgetRef ref) async {
  final code = await askText(context, tr('Rejoindre un défi', 'Join a challenge'), label: tr('Code à 8 caractères', '8-character code'), ok: tr('Rejoindre', 'Join'), max: 8);
  if (code == null || code.trim().isEmpty || !context.mounted) return;
  Json? c;
  if (await guard(context, () async => c = await ref.send('join_challenge', {'p_code': code.trim().toUpperCase()}) as Json) && context.mounted) context.push('/challenge/${c!['id']}');
}

class ChallengesPage extends ConsumerWidget {
  const ChallengesPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: Text(tr('Défis', 'Challenges')), actions: [
      IconButton(tooltip: tr('Rejoindre avec un code', 'Join with a code'), icon: const Icon(Icons.vpn_key_outlined), onPressed: () => joinChallengeWithCode(context, ref)),
    ]),
    floatingActionButton: FloatingActionButton.extended(onPressed: () => context.push('/create-challenge'), icon: const Icon(Icons.add), label: Text(tr('Créer un défi', 'New challenge'))),
    body: SafeArea(child: PageList(bottom: 96, children: [
      Text(tr('Des modes gratuits, sans jetons : seuls les points et l’XP comptent.', 'Free modes with no tokens: only points and XP count.'), style: context.text.bodyMedium),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final (icon, label, path) in [
          (Icons.public, 'VibeNation', '/nation'),
          (Icons.military_tech_outlined, 'VibeAwards', '/awards'),
          (Icons.school_outlined, 'VibeAcademy', '/academy'),
          (Icons.quiz_outlined, 'VibeQuiz', '/quiz'),
        ])
          ActionChip(avatar: Icon(icon, size: 18), label: Text(label), onPressed: () => context.push(path)),
      ]),
      Read(query('list_challenges'), (context, d) {
        final all = (d as List).cast<Json>();
        final running = all.where((c) => c['closed'] != true).toList();
        final official = running.where((c) => c['official'] == true).toList();
        final mine = running.where((c) => c['official'] != true && c['joined'] == true).toList();
        final open = running.where((c) => c['official'] != true && c['joined'] != true).toList();
        final replay = all.where((c) => c['closed'] == true).toList();
        if (all.isEmpty) {
          return Padding(padding: const EdgeInsets.only(top: 24), child: EmptyState(Icons.emoji_events_outlined, tr('Aucun défi pour l’instant', 'No challenges yet'), tr('Crée le premier et invite tes amis avec son code.', 'Create the first one and invite friends with its code.')));
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (title, list) in [(tr('Événements officiels', 'Official events'), official), (tr('Mes défis', 'My challenges'), mine), (tr('Défis publics', 'Public challenges'), open), ('VibeReplay', replay)])
            if (list.isNotEmpty) ...[SectionTitle(title), Card(child: Column(children: [for (final c in list) ChallengeTile(c)]))],
        ]);
      }),
    ])),
  );
}

class ChallengeTile extends StatelessWidget {
  const ChallengeTile(this.c, {super.key});
  final Json c;
  @override
  Widget build(BuildContext context) {
    final closed = c['closed'] == true, ends = localDate(c['ends_at'] as String);
    return ListTile(
      leading: CircleAvatar(backgroundColor: context.pv.accent.withValues(alpha: .15), child: Icon(challengeIcon(c['kind'] as String), color: context.pv.accent)),
      title: Text(c['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text([challengeKind(c['kind'] as String), tr('${c['players']} joueurs', '${c['players']} players'), if (closed) tr('terminé', 'finished') else tr('jusqu’au ${dayMonth(ends)}', 'until ${dayMonth(ends)}')].join(' · ')),
      trailing: c['joined'] == true && !closed ? Icon(Icons.check_circle, color: context.pv.good, size: 20) : const Icon(Icons.chevron_right),
      onTap: () => context.push('/challenge/${c['id']}'),
    );
  }
}

class ChallengePage extends ConsumerWidget {
  const ChallengePage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = query('get_challenge', {'p_id': id});
    final c = ref.watch(readProvider(q)).value?.data as Json?;
    final canJoin = c != null && c['joined'] != true && c['closed'] != true && !(c['kind'] == 'lms' && c['state'] != 'open');
    final battle = c?['kind'] == 'battle', clubs = (c?['rules'] as Json?)?['mode'] == 'clubs';
    return Scaffold(
      appBar: AppBar(title: Text(c?['name'] as String? ?? ''), actions: [
        if (c?['code'] != null)
          IconButton(tooltip: tr('Partager le code', 'Share the code'), icon: const Icon(Icons.share_outlined), onPressed: () {
            Clipboard.setData(ClipboardData(text: c!['code'] as String));
            toast(context, tr('Code ${c['code']} copié.', 'Code ${c['code']} copied.'));
          }),
      ]),
      body: SafeArea(child: PageList(children: [Read(q, (context, d) => _Body(d as Json, q))])),
      bottomNavigationBar: !canJoin || (battle && clubs)
          ? null
          : SafeArea(minimum: const EdgeInsets.all(16), child: battle
              ? Row(children: [
                  for (final t in [1, 2]) ...[
                    if (t == 2) const SizedBox(width: 12),
                    Expanded(child: AsyncButton(tr('Équipe $t', 'Team $t'), () => ref.send('join_challenge', {'p_id': id, 'p_team': t}))),
                  ],
                ])
              : AsyncButton(tr('Rejoindre le défi', 'Join the challenge'), () => ref.send('join_challenge', {'p_id': id}), icon: Icons.login)),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body(this.c, this.q);
  final Json c;
  final Query q;
  @override
  Widget build(BuildContext context) {
    final t = context.text, kind = c['kind'] as String, me = c['me'] as Json?;
    final out = me?['eliminated_round'] != null, playing = me != null && c['closed'] != true && !out;
    final board = (c['board'] as List).cast<Json>(), picks = (c['my_picks'] as List).cast<Json>();
    final fx = fixtures(c['fixtures']), questions = (c['questions'] as List).cast<Json>();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(challengeIcon(kind), color: context.pv.accent),
          const SizedBox(width: 8),
          Expanded(child: Text(challengeKind(kind), style: t.titleMedium)),
          if (c['official'] == true) Chip(label: Text(tr('Officiel', 'Official')), visualDensity: VisualDensity.compact),
        ]),
        if ((c['description'] as String? ?? '').isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(c['description'] as String)),
        const SizedBox(height: 8),
        Text(challengeRules(c), style: t.bodySmall),
        const SizedBox(height: 8),
        Text(tr('Du ${dayMonth(localDate(c['starts_at'] as String))} au ${dayMonth(localDate(c['ends_at'] as String))} · ${c['players']} joueurs',
            'From ${dayMonth(localDate(c['starts_at'] as String))} to ${dayMonth(localDate(c['ends_at'] as String))} · ${c['players']} players'), style: t.labelMedium),
        if (c['closed'] == true) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('Défi terminé', 'Challenge finished'), style: t.labelLarge!.copyWith(color: context.pv.gold))),
        if (kind == 'lms' && me != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(
          out ? tr('Éliminé à la journée ${me['eliminated_round']}', 'Out in round ${me['eliminated_round']}') : tr('Encore en lice · journée ${c['round']}', 'Still in · round ${c['round']}'),
          style: t.labelLarge!.copyWith(color: out ? context.pv.bad : context.pv.good))),
      ]))),
      if (kind == 'battle') _Teams(c),
      if (kind == 'predict') ...[
        SectionTitle(tr('Questions', 'Questions')),
        if (questions.isEmpty) Text(tr('Les questions arrivent bientôt.', 'Questions are coming soon.'), style: t.bodySmall),
        for (final question in questions) _Question(question, joined: me != null),
      ],
      if (playing && fx.isNotEmpty && kind != 'predict') ...[
        SectionTitle(kind == 'lms' ? tr('Choisis ton équipe de la journée ${c['round']}', 'Pick your team for round ${c['round']}') : tr('Matchs à pronostiquer', 'Matches to predict')),
        for (final f in fx) _PickCard(c, f, picks.where((p) => (p['fixture'] as Json)['id'] == f.id).firstOrNull),
      ],
      if (playing && fx.isEmpty && kind != 'predict' && kind != 'battle')
        Padding(padding: const EdgeInsets.only(top: 12), child: Text(tr('Aucun match ouvert pour l’instant dans ce défi.', 'No open match in this challenge right now.'), style: t.bodySmall)),
      if (picks.isNotEmpty) ...[
        SectionTitle(tr('Mes choix', 'My picks')),
        Card(child: Column(children: [for (final p in picks) _PickLine(p)])),
      ],
      if (board.isNotEmpty && kind != 'battle') ...[
        SectionTitle(tr('Classement', 'Standings')),
        Card(child: Column(children: [
          for (final r in board)
            PlayerRow(
              rank: r['rank'] as int,
              user: r['user'] as Json,
              value: kind == 'lms' ? (r['eliminated_round'] == null ? tr('en lice', 'in') : tr('J${r['eliminated_round']}', 'R${r['eliminated_round']}')) : '${r['points']} pts',
              detail: kind == 'multisport' ? tr('${r['sports']} sports', '${r['sports']} sports') : kind == 'perfect' || kind == 'event' ? tr('${r['correct']} bons résultats', '${r['correct']} right results') : '',
              me: r['me'] == true,
            ),
        ])),
      ],
    ]);
  }
}

class _Teams extends StatelessWidget {
  const _Teams(this.c);
  final Json c;
  @override
  Widget build(BuildContext context) {
    final teams = ((c['teams'] as List?) ?? const []).cast<Json>(), t = context.text, mine = (c['me'] as Json?)?['team'];
    final win = (c['winner'] as Json?)?['team'];
    return Card(child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [
      for (final (i, team) in teams.indexed) ...[
        if (i == 1) Padding(padding: const EdgeInsets.symmetric(horizontal: 8), child: Text('VS', style: t.titleLarge)),
        Expanded(child: Column(children: [
          Text(team['name'] as String? ?? tr('Équipe ${team['team']}', 'Team ${team['team']}'), style: t.titleSmall, textAlign: TextAlign.center, maxLines: 2),
          const SizedBox(height: 6),
          Text('${team['score']}', style: t.displaySmall!.copyWith(fontFeatures: tabular, color: win == team['team'] ? context.pv.gold : null)),
          Text(tr('${team['players']} joueurs', '${team['players']} players'), style: t.bodySmall),
          if (mine == team['team']) Text(tr('ton équipe', 'your team'), style: t.labelSmall!.copyWith(color: context.pv.accent)),
        ])),
      ],
    ])));
  }
}

class _Question extends ConsumerWidget {
  const _Question(this.q, {required this.joined});
  final Json q;
  final bool joined;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = (q['options'] as List).cast<String>(), open = q['open'] == true, t = context.text;
    return Card(margin: const EdgeInsets.only(bottom: 12), child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(q['question'] as String, style: t.titleMedium),
      Text(open ? tr('Clôture ${dateTime(localDate(q['closes_at'] as String))} · ${q['points']} pts', 'Closes ${dateTime(localDate(q['closes_at'] as String))} · ${q['points']} pts') : tr('Clôturée', 'Closed'), style: t.bodySmall),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 6, children: [
        for (final (i, o) in options.indexed)
          ChoiceChip(
            label: Text(o),
            selected: q['mine'] == i,
            avatar: q['answer'] == i ? const Icon(Icons.check_circle, size: 18) : null,
            onSelected: open && joined ? (_) => guard(context, () => ref.send('predict_answer', {'p_question': q['id'], 'p_choice': i})) : null,
          ),
      ]),
      if (q['earned'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr('+${q['earned']} pts', '+${q['earned']} pts'), style: t.labelLarge!.copyWith(color: (q['earned'] as int) > 0 ? context.pv.good : context.pv.muted))),
    ])));
  }
}

class _PickCard extends ConsumerStatefulWidget {
  const _PickCard(this.c, this.f, this.pick);
  final Json c;
  final Fixture f;
  final Json? pick;
  @override
  ConsumerState<_PickCard> createState() => _PickCardState();
}

class _PickCardState extends ConsumerState<_PickCard> {
  late int home = widget.pick?['home'] as int? ?? 0, away = widget.pick?['away'] as int? ?? 0;

  Future<void> _send(Json args) => guard(context, () => ref.send('challenge_pick', {'p_challenge': widget.c['id'], 'p_fixture': widget.f.id, ...args}));

  Widget _stepper(BuildContext context, int v, ValueChanged<int> set) => Row(mainAxisSize: MainAxisSize.min, children: [
    IconButton(visualDensity: VisualDensity.compact, tooltip: tr('Moins', 'Less'), onPressed: v > 0 ? () => setState(() => set(v - 1)) : null, icon: const Icon(Icons.remove)),
    SizedBox(width: 28, child: Text('$v', textAlign: TextAlign.center, style: context.text.titleLarge!.copyWith(fontFeatures: tabular))),
    IconButton(visualDensity: VisualDensity.compact, tooltip: tr('Plus', 'More'), onPressed: v < 300 ? () => setState(() => set(v + 1)) : null, icon: const Icon(Icons.add)),
  ]);

  @override
  Widget build(BuildContext context) => PhotoCard(widget.f, _body, margin: const EdgeInsets.only(bottom: 10));

  Widget _body(BuildContext context) {
    final f = widget.f, kind = widget.c['kind'] as String, t = context.text, side = widget.pick?['side'];
    final used = (((widget.c['me'] as Json?)?['used_teams'] as List?) ?? const []).cast<int>();
    final draw = f.factors.containsKey('1N2:N') || (f.factors.isEmpty && const {'football', 'handball', 'rugby', 'hockey'}.contains(f.sport));
    Widget choice(String value, String label, int? teamId) {
      final taken = kind == 'lms' && teamId != null && used.contains(teamId) && side != value;
      return Expanded(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 3), child: ChoiceChip(
        label: SizedBox(width: double.infinity, child: Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis)),
        selected: side == value,
        onSelected: taken ? null : (_) => _send({'p_side': value}),
        tooltip: taken ? tr('Équipe déjà utilisée', 'Team already used') : null,
      )));
    }

    return Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text('${f.home} – ${f.away}', style: t.titleSmall, maxLines: 2)),
        Text('${dayLabel(f.kickoff)} ${hour(f.kickoff)}', style: t.bodySmall),
      ]),
      Text(f.competition, style: t.bodySmall),
      const SizedBox(height: 8),
      if (kind == 'perfect' || kind == 'event')
        Row(children: [
          Expanded(child: Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, children: [_stepper(context, home, (v) => home = v), const Text('–'), _stepper(context, away, (v) => away = v)])),
          FilledButton.tonal(onPressed: () => _send({'p_home': home, 'p_away': away}), child: Text(widget.pick == null ? tr('Valider', 'Save') : tr('Modifier', 'Update'))),
        ])
      else
        Row(children: [
          choice('home', f.home, (f.j['home_id'] as num?)?.toInt()),
          if (kind == 'multisport' && draw) choice('draw', tr('Nul', 'Draw'), null),
          choice('away', f.away, (f.j['away_id'] as num?)?.toInt()),
        ]),
    ]));
  }
}

class _PickLine extends StatelessWidget {
  const _PickLine(this.p);
  final Json p;
  @override
  Widget build(BuildContext context) {
    final f = Fixture(p['fixture'] as Json), outcome = p['outcome'] as String?;
    final mine = p['home'] != null ? '${p['home']}–${p['away']}' : switch (p['side']) { 'home' => f.home, 'away' => f.away, _ => tr('Nul', 'Draw') };
    return ListTile(
      dense: true,
      title: Text('${f.home} – ${f.away}', maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(tr('Ton choix : $mine${f.hasScore ? ' · score ${f.homeScore}–${f.awayScore}' : ''}', 'Your pick: $mine${f.hasScore ? ' · score ${f.homeScore}–${f.awayScore}' : ''}')),
      trailing: switch (outcome) {
        'win' => Text('+${p['points']}', style: context.text.titleMedium!.copyWith(color: context.pv.good)),
        'loss' => Icon(Icons.close, color: context.pv.bad),
        'void' => Text(tr('annulé', 'void'), style: context.text.bodySmall),
        _ => Text(f.statusLabel, style: context.text.bodySmall),
      },
    );
  }
}

class CreateChallengePage extends ConsumerStatefulWidget {
  const CreateChallengePage({super.key, this.squad});
  final String? squad;
  @override
  ConsumerState<CreateChallengePage> createState() => _CreateChallengePageState();
}

class _CreateChallengePageState extends ConsumerState<CreateChallengePage> {
  late String kind = widget.squad == null ? 'lms' : 'battle';
  late bool clubs = widget.squad != null;
  final name = TextEditingController(), about = TextEditingController();
  bool public = false, exactOnly = false;
  int weeks = 4, size = 1;
  final Set<String> sports = {};
  String? opponent;

  @override
  void dispose() {
    name.dispose();
    about.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = context.text;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Nouveau défi', 'New challenge'))),
      body: SafeArea(child: PageList(children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final k in ['lms', 'perfect', 'multisport', 'battle'])
            ChoiceChip(avatar: Icon(challengeIcon(k), size: 18), label: Text(challengeKind(k)), selected: kind == k, onSelected: (_) => setState(() => kind = k)),
        ]),
        const SizedBox(height: 8),
        Text(challengeRules({'kind': kind, 'rules': {'mode': clubs ? 'clubs' : 'teams', 'exact_only': exactOnly}}), style: t.bodySmall),
        const SizedBox(height: 16),
        TextField(controller: name, maxLength: 60, decoration: InputDecoration(labelText: tr('Nom du défi', 'Challenge name'))),
        TextField(controller: about, maxLength: 280, maxLines: 2, decoration: InputDecoration(labelText: tr('Description (facultatif)', 'Description (optional)'))),
        if (kind == 'multisport') ...[
          SectionTitle(tr('Sports (aucun = tous)', 'Sports (none = all)')),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final s in const ['football', 'basketball', 'hockey', 'handball', 'volleyball', 'rugby', 'americanfootball', 'cricket', 'tennis', 'baseball'])
              FilterChip(label: Text(sportName(s)), selected: sports.contains(s), onSelected: (v) => setState(() => v ? sports.add(s) : sports.remove(s))),
          ]),
        ],
        if (kind == 'battle') ...[
          SectionTitle(tr('Format', 'Format')),
          SegmentedButton<String>(
            segments: [ButtonSegment(value: 'teams', label: Text(tr('Entre joueurs', 'Players'))), ButtonSegment(value: 'clubs', label: Text(tr('Club contre club', 'Club vs club')))],
            selected: {clubs ? 'clubs' : 'teams'},
            onSelectionChanged: (v) => setState(() => clubs = v.first == 'clubs'),
          ),
          const SizedBox(height: 12),
          if (!clubs)
            SegmentedButton<int>(
              segments: const [ButtonSegment(value: 1, label: Text('1 v 1')), ButtonSegment(value: 2, label: Text('2 v 2')), ButtonSegment(value: 5, label: Text('5 v 5'))],
              selected: {size},
              onSelectionChanged: (v) => setState(() => size = v.first),
            )
          else
            Read(query('public_squads'), (context, d) {
              final list = (d as List).cast<Json>().where((s) => s['id'] != widget.squad && s['kind'] == 'squad').toList();
              if (widget.squad == null) return Text(tr('Lance un duel de clubs depuis la page de ton club.', 'Start a club battle from your club’s page.'), style: t.bodySmall);
              if (list.isEmpty) return Text(tr('Aucun club public à défier pour l’instant.', 'No public club to challenge yet.'), style: t.bodySmall);
              return DropdownButtonFormField<String>(
                initialValue: opponent,
                decoration: InputDecoration(labelText: tr('Club adverse', 'Opposing club')),
                items: [for (final s in list) DropdownMenuItem(value: s['id'] as String, child: Text(s['name'] as String, overflow: TextOverflow.ellipsis))],
                onChanged: (v) => setState(() => opponent = v),
              );
            }),
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Scores exacts seulement', 'Exact scores only')), value: exactOnly, onChanged: (v) => setState(() => exactOnly = v)),
        ],
        SectionTitle(tr('Durée : $weeks semaine${weeks > 1 ? 's' : ''}', 'Length: $weeks week${weeks > 1 ? 's' : ''}')),
        Slider(value: weeks.toDouble(), min: 1, max: 12, divisions: 11, label: '$weeks', onChanged: (v) => setState(() => weeks = v.round())),
        if (!(kind == 'battle' && clubs))
          SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr('Défi public', 'Public challenge')), subtitle: Text(tr('Visible par tous ; sinon, sur code uniquement.', 'Visible to everyone; otherwise code only.')), value: public, onChanged: (v) => setState(() => public = v)),
        const SizedBox(height: 12),
        Text(tr('Le défi commence demain à minuit. Aucun jeton n’est engagé.', 'The challenge starts tomorrow at midnight. No tokens are involved.'), style: t.bodySmall),
        const SizedBox(height: 12),
        AsyncButton(tr('Créer le défi', 'Create challenge'), name.text.trim().length < 3 && name.text.isNotEmpty ? null : () async {
          final c = await ref.send('create_challenge', {
            'p_kind': kind,
            'p_name': name.text.trim(),
            'p_description': about.text.trim(),
            'p_visibility': public && !(kind == 'battle' && clubs) ? 'public' : 'private',
            'p_sports': kind == 'multisport' ? sports.toList() : <String>[],
            'p_competitions': <int>[],
            'p_weeks': weeks,
            'p_rules': kind != 'battle' ? <String, dynamic>{} : clubs ? {'mode': 'clubs', 'squad_1': widget.squad, 'squad_2': opponent, 'exact_only': exactOnly} : {'team_size': size, 'exact_only': exactOnly},
          }) as Json;
          if (context.mounted) context.pushReplacement('/challenge/${c['id']}');
        }, icon: Icons.check),
      ])),
    );
  }
}

String sportName(String s) => switch (s) {
  'football' => tr('Football', 'Soccer'),
  'basketball' => 'Basket',
  'hockey' => 'Hockey',
  'handball' => 'Handball',
  'volleyball' => 'Volley',
  'rugby' => 'Rugby',
  'americanfootball' => tr('Football US', 'NFL'),
  'cricket' => 'Cricket',
  'tennis' => 'Tennis',
  'baseball' => 'Baseball',
  _ => s,
};

class NationPage extends StatelessWidget {
  const NationPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('VibeNation')),
    body: SafeArea(child: PageList(children: [
      Text(tr('Les pays classés sur la moyenne VibeRank de leurs dix meilleurs joueurs de la saison. Trois joueurs au moins par pays.', 'Countries ranked on the season VibeRank average of their top ten players. At least three players per country.'), style: context.text.bodyMedium),
      const SizedBox(height: 12),
      Read(query('nation_leaderboard'), (context, d) {
        final rows = (d as List).cast<Json>();
        if (rows.isEmpty) return EmptyState(Icons.public, tr('Classement en préparation', 'Table in progress'), tr('Il faut trois joueurs classés dans un pays pour qu’il apparaisse.', 'A country appears once three of its players are ranked.'));
        return Card(child: Column(children: [
          for (final r in rows)
            ListTile(
              leading: SizedBox(width: 34, child: Text('${r['rank']}', style: context.text.titleMedium, textAlign: TextAlign.center)),
              title: Row(children: [Flag(r['country'] as String, size: 18), const SizedBox(width: 8), Expanded(child: Text(countryName(r['country'] as String)))]),
              subtitle: Text(tr('${r['players']} joueurs', '${r['players']} players')),
              trailing: Text('${r['score']}', style: context.text.titleMedium!.copyWith(fontFeatures: tabular)),
              selected: r['mine'] == true,
            ),
        ]));
      }),
    ])),
  );
}

class AwardsPage extends StatelessWidget {
  const AwardsPage({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('VibeAwards')),
    body: SafeArea(child: PageList(children: [
      Read(query('vibe_awards'), (context, d) {
        final data = d as Json, awards = (data['awards'] as List).cast<Json>();
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Les récompenses de l’année ${data['year']}. Il faut au moins 30 pronostics VibeRank pour les trois premiers prix.', 'The ${data['year']} awards. The first three need at least 30 VibeRank picks.'), style: context.text.bodyMedium),
          for (final a in awards) ...[
            SectionTitle(switch (a['code']) {
              'points' => tr('Joueur de l’année', 'Player of the year'),
              'exacts' => tr('Roi du score exact', 'Exact-score king'),
              'accuracy' => tr('Meilleure précision', 'Best accuracy'),
              'quiz' => tr('Champion du VibeQuiz', 'VibeQuiz champion'),
              _ => tr('Maître des défis', 'Challenge master'),
            }),
            if ((a['winners'] as List).isEmpty)
              Text(tr('Pas encore de lauréat.', 'No winner yet.'), style: context.text.bodySmall)
            else
              Card(child: Column(children: [
                for (final (i, w) in (a['winners'] as List).cast<Json>().indexed)
                  PlayerRow(rank: i + 1, user: w['user'] as Json, value: a['code'] == 'accuracy' ? '${w['value']} %' : '${w['value']}'),
              ])),
          ],
        ]);
      }),
    ])),
  );
}

class AcademyPage extends StatelessWidget {
  const AcademyPage({super.key});
  static final _lessons = [
    (Icons.calculate_outlined, tr('Lire un multiplicateur', 'Reading a multiplier'), tr('Un multiplicateur ×2,10 rend 210 VC pour 100 VC engagés si le pronostic est juste. Plus il est haut, moins l’issue est probable : ×1,40 correspond à environ 70 % de chances, ×4,00 à 25 %.', 'A ×2.10 multiplier returns 210 VC for 100 VC if the pick is right. The higher it is, the less likely the outcome: ×1.40 means about a 70% chance, ×4.00 about 25%.')),
    (Icons.layers_outlined, tr('Simples ou combiné', 'Singles or combo'), tr('Un combiné multiplie les multiplicateurs, mais il faut tout réussir. Une seule erreur rend une partie des jetons à partir de 3 matchs, deux font tout perdre. Avec des simples, chaque match vit sa vie : c’est plus régulier.', 'A combo multiplies the multipliers, but every pick must be right. From 3 matches a single miss returns part of your tokens; two misses lose it all. Singles stand alone: results are steadier.')),
    (Icons.gps_fixed, tr('Score exact ou bon résultat', 'Exact score or right result'), tr('En VibeRank, le bon résultat vaut 3 points et le score exact 2 de plus. Viser un score réaliste (1–0, 2–1, 1–1 au football) rapporte plus souvent qu’un score fou.', 'In VibeRank the right result is worth 3 points and the exact score 2 more. Realistic scores (1–0, 2–1, 1–1 in soccer) pay off more often than wild ones.')),
    (Icons.person_off_outlined, tr('Planifier un Last Man Standing', 'Planning a Last Man Standing'), tr('Garde les grosses équipes pour les semaines difficiles et utilise tôt les favoris qui reçoivent un adversaire faible. Une équipe ne sert qu’une fois.', 'Save the big teams for tough weeks and use favourites at home to weak sides early. Each team only works once.')),
    (Icons.insights_outlined, tr('Se méfier des séries', 'Beware of streaks'), tr('Cinq victoires de suite ne garantissent pas la sixième. Regarde la forme, les absences et le calendrier plutôt que la seule série.', 'Five wins in a row do not guarantee a sixth. Look at form, absences and schedule, not just the streak.')),
    (Icons.self_improvement, tr('Jouer tranquille', 'Play calmly'), tr('Les VibeCoins n’ont aucune valeur et ne s’achètent pas. Si le jeu te prend trop de temps, active une pause dans tes réglages.', 'VibeCoins have no value and cannot be bought. If the game takes too much of your time, turn on a break in settings.')),
  ];
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('VibeAcademy')),
    body: SafeArea(child: PageList(children: [
      Text(tr('Six leçons courtes pour mieux pronostiquer.', 'Six short lessons to predict better.'), style: context.text.bodyMedium),
      const SizedBox(height: 12),
      for (final (icon, title, body) in _lessons)
        Card(margin: const EdgeInsets.only(bottom: 10), child: ExpansionTile(
          leading: Icon(icon, color: context.pv.accent),
          title: Text(title),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          children: [Text(body)],
        )),
    ])),
  );
}

/// Salon du match : réactions et discussion, 24 h avant et après le coup d'envoi.
class MatchRoom extends ConsumerStatefulWidget {
  const MatchRoom(this.fixture, {super.key});
  final String fixture;
  @override
  ConsumerState<MatchRoom> createState() => _MatchRoomState();
}

class _MatchRoomState extends ConsumerState<MatchRoom> {
  final text = TextEditingController();
  static const emojis = {'fire': '🔥', 'goal': '⚽', 'wow': '😮', 'sad': '😢', 'clap': '👏'};

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final q = query('match_room', {'p_fixture': widget.fixture});
    return Column(children: [
      Expanded(child: PageList(children: [
        Read(q, (context, d) {
          final room = d as Json, reactions = room['reactions'] as Json, messages = (room['messages'] as List).cast<Json>();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 8, runSpacing: 6, children: [
              for (final e in emojis.entries)
                ChoiceChip(
                  label: Text('${e.value} ${reactions[e.key] ?? 0}'),
                  selected: room['mine'] == e.key,
                  onSelected: (on) => guard(context, () => ref.send('react_match', {'p_fixture': widget.fixture, 'p_emoji': on ? e.key : null})),
                ),
            ]),
            const SizedBox(height: 12),
            if (messages.isEmpty)
              Text(tr('Lance la discussion du match.', 'Start the match chat.'), style: context.text.bodySmall)
            else
              for (final m in messages)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Avatar(userName(m['user'] as Json), size: 32, cosmetic: (m['user'] as Json)['cosmetic'] as String?),
                  title: Text(userName(m['user'] as Json), style: context.text.labelLarge),
                  subtitle: Text(m['body'] as String),
                  trailing: m['mine'] == true
                      ? IconButton(tooltip: tr('Supprimer', 'Delete'), icon: const Icon(Icons.delete_outline, size: 18), onPressed: () => guard(context, () => ref.send('delete_match_message', {'p_id': m['id']})))
                      : IconButton(tooltip: tr('Signaler', 'Report'), icon: const Icon(Icons.flag_outlined, size: 18), onPressed: () => reportDialog(context, ref, 'user', (m['user'] as Json)['id'] as String)),
                ),
          ]);
        }),
      ])),
      SafeArea(top: false, child: Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 8), child: Row(children: [
        Expanded(child: TextField(controller: text, maxLength: 280, decoration: InputDecoration(hintText: tr('Ton message', 'Your message'), counterText: ''), textInputAction: TextInputAction.send, onSubmitted: (_) => _post())),
        IconButton(tooltip: tr('Envoyer', 'Send'), onPressed: _post, icon: const Icon(Icons.send)),
      ]))),
    ]);
  }

  Future<void> _post() async {
    final body = text.text.trim();
    if (body.isEmpty) return;
    if (await guard(context, () => ref.send('post_match_message', {'p_fixture': widget.fixture, 'p_body': body}))) text.clear();
  }
}
