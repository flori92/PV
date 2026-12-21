import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/countries.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/media.dart';
import '../core/widgets.dart';
import 'home.dart';

/// Score prévu pour un match classé : gratuit, modifiable jusqu'au coup d'envoi.
class ScorePicker extends ConsumerStatefulWidget {
  const ScorePicker(this.f, {super.key, this.teams = false});
  final Fixture f;
  final bool teams;
  @override
  ConsumerState<ScorePicker> createState() => _ScorePickerState();
}

class _ScorePickerState extends ConsumerState<ScorePicker> {
  late int h, a;
  bool dirty = false;

  void _load() {
    h = widget.f.pick?['home'] as int? ?? 0;
    a = widget.f.pick?['away'] as int? ?? 0;
    dirty = false;
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ScorePicker old) {
    super.didUpdateWidget(old);
    if (!dirty || old.f.pick?['version'] != widget.f.pick?['version']) _load();
  }

  Future<void> save() async {
    try {
      await ref.send('put_pick', {'p_fixture': widget.f.id, 'p_home': h, 'p_away': a, 'p_version': widget.f.pick?['version']});
      dirty = false;
    } on ApiError catch (e) {
      if (e.code == 'VERSION_CONFLICT') ref.invalidate(readProvider);
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) => widget.teams ? PhotoCard(widget.f, _body) : Card(child: Builder(builder: _body));

  Widget _body(BuildContext context) {
    final f = widget.f, t = context.text;
    Widget step(String team, String? logo, int v, void Function(int) set) => Expanded(
      child: Column(
        children: [
          if (widget.teams) Crest(team, size: 36, logo: logo),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Text(team, maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis, style: t.labelMedium),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.remove_circle_outline),
                tooltip: tr('Un point de moins pour $team', 'One fewer point for $team'),
                onPressed: v == 0
                    ? null
                    : () => setState(() {
                        set(v - 1);
                        dirty = true;
                      }),
              ),
              SizedBox(
                width: 34,
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    '$v',
                    textAlign: TextAlign.center,
                    style: t.headlineMedium!.copyWith(fontFeatures: tabular),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.add_circle_outline),
                tooltip: tr('Un point de plus pour $team', 'One more point for $team'),
                onPressed: v >= 300
                    ? null
                    : () => setState(() {
                        set(v + 1);
                        dirty = true;
                      }),
              ),
            ],
          ),
          TextButton(
            onPressed: () async {
              final typed = await askText(context, team, label: tr('Score', 'Score'), initial: '$v', ok: tr('OK', 'OK'), max: 3);
              final n = int.tryParse(typed ?? '');
              if (n != null && n >= 0 && n <= 300) {
                setState(() {
                  set(n);
                  dirty = true;
                });
              }
            },
            child: Text(tr('Saisir', 'Enter')),
          ),
        ],
      ),
    );
    return Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.emoji_events, size: 18, color: context.pv.gold),
                const SizedBox(width: 6),
                Expanded(child: Text(widget.teams ? f.competition : tr('Match classé : ton score', 'Ranked match: your score'), style: t.titleSmall)),
                Text(widget.teams ? '${dayLabel(f.kickoff, short: true)} ${f.statusLabel}' : tr('Gratuit', 'Free'), style: t.bodySmall),
              ],
            ),
            const SizedBox(height: 8),
            if (f.pickable) ...[
              Row(children: [step(f.home, f.homeLogo, h, (v) => h = v), step(f.away, f.awayLogo, a, (v) => a = v)]),
              const SizedBox(height: 8),
              if (dirty || f.pick == null)
                AsyncButton(f.pick == null ? tr('Enregistrer $h – $a', 'Save $h – $a') : tr('Modifier en $h – $a', 'Change to $h – $a'), save)
              else
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.check_circle, size: 18, color: context.pv.good),
                    const SizedBox(width: 6),
                    Flexible(child: Text(tr('Enregistré, modifiable jusqu’au coup d’envoi', 'Saved, editable until kick-off'), style: t.bodySmall)),
                  ],
                ),
            ] else ...[
              if (widget.teams)
                Row(
                  children: [
                    Expanded(child: Text(f.home, style: t.titleSmall)),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      child: Text(f.homeScore == null ? '–' : '${f.homeScore} – ${f.awayScore}', style: t.titleLarge),
                    ),
                    Expanded(
                      child: Text(f.away, textAlign: TextAlign.right, style: t.titleSmall),
                    ),
                  ],
                ),
              const SizedBox(height: 8),
              f.pick == null ? Text(tr('Pas de score donné pour ce match.', 'You made no pick for this match.'), style: t.bodySmall) : PickResult(f.pick!),
            ],
          ],
        ),
    );
  }
}

class RankPage extends ConsumerStatefulWidget {
  const RankPage({super.key, this.standings = false});
  final bool standings;
  @override
  ConsumerState<RankPage> createState() => _RankPageState();
}

class _RankPageState extends ConsumerState<RankPage> {
  int? matchday;
  String scope = 'global', period = 'season';

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    initialIndex: widget.standings ? 1 : 0,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('VibeRank'),
        actions: const [MobileAccountActions()],
        bottom: TabBar(
          tabs: [
            Tab(text: tr('Mes scores', 'My scores')),
            Tab(text: tr('Classement', 'Table')),
          ],
        ),
      ),
      body: SafeArea(
        child: TabBarView(
          children: [
            PageList(
              children: [
                // Bloc secondaire : silencieux en cas d'erreur ou de quota atteint.
                Consumer(builder: (context, ref, _) {
                  final data = ref.watch(readProvider(query('my_division'))).value?.data;
                  if (data is! Json) return const SizedBox.shrink();
                  final division = data;
                  return Card(
                    child: ListTile(
                      leading: const Icon(Icons.shield_outlined),
                      title: Text(tr('Division ${division['tier']}', '${division['tier']} division')),
                      subtitle: Text(division['rank'] == null
                          ? tr('Commence ta saison VibeRank', 'Start your VibeRank season')
                          : tr('${ordinal(division['rank'] as int)} · ${division['points']} points', '${ordinal(division['rank'] as int)} · ${division['points']} points')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/division'),
                    ),
                  );
                }),
                Read(query('season'), (context, d) {
                  if (d == null) return EmptyState(Icons.emoji_events_outlined, tr('Pas de saison en cours', 'No season running'), tr('La prochaine commence lundi.', 'The next one starts on Monday.'));
                  final s = d as Json, all = fixtures(s['fixtures']), now = s['matchday'] as int, days = {now, ...all.map((f) => f.matchday!)}.toList()..sort();
                  final md = matchday ?? now, list = all.where((f) => f.matchday == md).toList();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(tr('Bon résultat : 3 points. Score exact : 2 de plus. Les jetons ne comptent pas.', 'Right result: 3 points. Exact score: 2 more. Tokens do not count.'), style: context.text.bodyMedium!.copyWith(color: context.pv.muted)),
                      const SizedBox(height: 10),
                      SizedBox(
                        height: 52,
                        child: ListView(
                          scrollDirection: Axis.horizontal,
                          children: [
                            for (final n in days)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(label: Text(tr('Journée $n', 'Matchday $n')), selected: n == md, onSelected: (_) => setState(() => matchday = n)),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (list.isEmpty) EmptyState(Icons.hourglass_empty, tr('Sélection en préparation', 'Selection in progress'), tr('Jusqu’à 5 matchs classés sont choisis chaque semaine, tous sports confondus.', 'Up to 5 ranked matches are chosen each week, across every sport.')),
                      for (final f in list)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: ScorePicker(f, teams: true, key: ValueKey(f.id)),
                        ),
                      if ((s['past'] as List? ?? const []).isNotEmpty) ...[
                        SectionTitle(tr('Mon palmarès VibeRank', 'My VibeRank history')),
                        Card(
                          child: Column(
                            children: [
                              for (final result in (s['past'] as List).cast<Json>())
                                ListTile(
                                  leading: Icon((result['rank'] as int) == 1 ? Icons.emoji_events : Icons.military_tech_outlined, color: (result['rank'] as int) <= 3 ? context.pv.gold : context.pv.muted),
                                  title: Text(tr('Saison ${result['season']}', 'Season ${result['season']}')),
                                  subtitle: Text(tr('${ordinal(result['rank'] as int)} · ${result['points']} points', '${ordinal(result['rank'] as int)} · ${result['points']} points')),
                                  trailing: result['tier'] == null ? null : RankBadge(result['tier'] as String),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                }),
              ],
            ),
            PageList(
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final (k, l) in _zones(ref.watch(profileProvider))) ChoiceChip(showCheckmark: false, label: Text(l), selected: scope == k, onSelected: (_) => setState(() => scope = k)),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final (k, l) in [('season', tr('Saison', 'Season')), ('week', tr('Cette semaine', 'This week')), ('coins', tr('Jetons (amis)', 'Tokens (friends)'))]) ChoiceChip(label: Text(l), selected: period == k, onSelected: (_) => setState(() => period = k)),
                  ],
                ),
                const SizedBox(height: 12),
                if (period == 'coins')
                  Read(
                    query('coin_leaderboard'),
                    (context, d) => Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Card(child: Column(children: [for (final (i, r) in (d as List).cast<Json>().indexed) _Row(i + 1, r['user'] as Json, vc(r['balance'] as int), '', r['me'] == true)])),
                        const SizedBox(height: 10),
                        Text(tr('Classement de jeu, sans prix ni grade. Seuls tes amis qui partagent leur activité y figurent.', 'Just for fun, no prize or grade. Only friends who share their activity appear.'), style: context.text.bodySmall),
                      ],
                    ),
                  )
                else
                  Read(query('leaderboard', {'p_scope': scope, 'p_period': period}), (context, d) {
                    final board = d as Json, rows = (board['rows'] as List).cast<Json>();
                    if (board['need_city'] == true) return EmptyState(Icons.location_city_outlined, tr('Indique ta ville', 'Set your city'), tr('Le classement ville n’affiche que les joueurs qui ont renseigné la même ville, dans le même pays. Ajoute-la dans les réglages.', 'The city table only lists players who set the same city, in the same country. Add yours in settings.'), action: tr('Ouvrir les réglages', 'Open settings'), onAction: () => context.push('/settings'));
                    if (rows.isEmpty) return EmptyState(Icons.leaderboard_outlined, tr('Personne au classement', 'Nobody ranked yet'), tr('Les points arrivent avec les premiers résultats classés.', 'Points arrive with the first ranked results.'));
                    final me = rows.where((r) => r['me'] == true).firstOrNull;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (me != null) ...[_Pinned(me, board['players'] as int, scope, _zones(ref.watch(profileProvider)).firstWhere((z) => z.$1 == scope).$2), const SizedBox(height: 20)],
                        _Podium(rows.where((r) => (r['rank'] as int) <= 3).take(3).toList(), period == 'week'),
                        if (rows.any((r) => (r['rank'] as int) > 3)) Card(
                          child: Column(
                            children: [
                              for (final r in rows.where((r) => (r['rank'] as int) > 3)) _Row(r['rank'] as int, r['user'] as Json, '${r['points']} pts', [if (scope == 'city' && r['city'] != null) r['city'] as String, tr('${r['exacts']} exacts', '${r['exacts']} exact'), percent(r['hits'] as int, r['played'] as int), if (r['eligible'] != true) tr('provisoire', 'provisional')].join(' · '), r['me'] == true),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(tr('Égalité : scores exacts, puis précision, sinon même rang. Classement définitif dès 10 matchs sur 3 journées. Calculé à ${hour(localDate(d['computed_at'] as String))}.', 'Ties: exact scores, then accuracy, otherwise shared rank. Official from 10 matches over 3 matchdays. Computed at ${hour(localDate(d['computed_at'] as String))}.'), style: context.text.bodySmall),
                      ],
                    );
                  }),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// Zones du classement, nommées d'après la résidence déclarée.
List<(String, String)> _zones(Json? me) {
  final continent = continents[continentOf(me?['country'] as String?)];
  return [
    ('city', (me?['city'] as String?) ?? tr('Ma ville', 'My city')),
    ('country', me?['country'] == null ? tr('Mon pays', 'My country') : countryName(me!['country'] as String)),
    ('continent', continent == null ? tr('Continent', 'Continent') : tr(continent.$1, continent.$2)),
    ('global', tr('Monde', 'World')),
    ('friends', tr('Amis', 'Friends')),
  ];
}

String _tierName(String tier) => switch (tier) {
  'Bronze' => 'Bronze',
  'Silver' => tr('Argent', 'Silver'),
  'Gold' => tr('Or', 'Gold'),
  'Platinum' => tr('Platine', 'Platinum'),
  'Diamond' => tr('Diamant', 'Diamond'),
  'Master' => tr('Maître', 'Master'),
  'Legend' => tr('Légende', 'Legend'),
  _ => 'Rookie',
};

class _Pinned extends ConsumerWidget {
  const _Pinned(this.r, this.players, this.scope, this.zone);
  final Json r;
  final int players;
  final String scope, zone;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.text;
    // Division : bloc secondaire, absent en cas d'erreur plutôt que de masquer la carte.
    final div = ref.watch(readProvider(query('my_division'))).value?.data;
    final division = div is Json ? div : null;
    final dRank = division?['rank'] as int?, dPlayers = division?['players'] as int? ?? 0;
    return Container(
    padding: const EdgeInsets.fromLTRB(20, 16, 8, 20),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(20),
      gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xff29234a), Color(0xff5733ac)]),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr('MA POSITION · ${zone.toUpperCase()}', 'MY POSITION · ${zone.toUpperCase()}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelLarge!.copyWith(color: ice, letterSpacing: 1)),
              const SizedBox(height: 8),
              Wrap(crossAxisAlignment: WrapCrossAlignment.end, spacing: 16, runSpacing: 4, children: [
                Text(ordinal(r['rank'] as int), style: t.displaySmall!.copyWith(color: Colors.white, fontStyle: FontStyle.italic, fontWeight: FontWeight.w800)),
                Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('${num0(r['points'] as int)} pts', style: t.headlineSmall!.copyWith(color: Colors.white))),
              ]),
              Text(tr('sur $players joueurs', 'of $players players'), style: t.bodyMedium!.copyWith(color: const Color(0xFFD9D2FF))),
              if (division != null) ...[
                const SizedBox(height: 12),
                Text(tr('Division ${_tierName(division['tier'] as String)}', '${_tierName(division['tier'] as String)} division'), style: t.titleMedium!.copyWith(color: goldColor, fontStyle: FontStyle.italic)),
                if (dRank != null && dPlayers > 0) ...[
                  const SizedBox(height: 8),
                  Semantics(
                    label: tr('${ordinal(dRank)} sur $dPlayers dans la division', '${ordinal(dRank)} of $dPlayers in the division'),
                    child: ExcludeSemantics(child: ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(minHeight: 8, value: (dPlayers - dRank + 1) / dPlayers, color: const Color(0xFF9C84FF), backgroundColor: const Color(0x33FFFFFF)))),
                  ),
                ],
              ],
            ],
          ),
        ),
        IconButton(
          color: Colors.white,
          tooltip: tr('Partager mon classement', 'Share my position'),
          icon: const Icon(Icons.share_outlined),
          onPressed: () => SharePlus.instance.share(
            ShareParams(
              text: tr(
                'Je suis ${ordinal(r['rank'] as int)} au VibeRank (${switch (scope) {
                  'friends' => 'amis',
                  'country' => 'pays',
                  'city' => 'ville',
                  'continent' => 'continent',
                  _ => 'général',
                }}) avec ${r['points']} points. Tu fais mieux ? PredVibe, jeu gratuit de pronostics, 18+.',
                'I am ${ordinal(r['rank'] as int)} on VibeRank (${switch (scope) {
                  'friends' => 'friends',
                  'country' => 'country',
                  'city' => 'city',
                  'continent' => 'continent',
                  _ => 'global',
                }}) with ${r['points']} points. Can you beat that? PredVibe, free prediction game, 18+.',
              ),
            ),
          ),
        ),
      ],
    ),
  );
  }
}

/// Les trois premiers, en cartes à médaille ; la suite reste en liste.
class _Podium extends StatelessWidget {
  const _Podium(this.top, this.week);
  final List<Json> top;
  final bool week;
  @override
  Widget build(BuildContext context) {
    if (top.isEmpty) return const SizedBox.shrink();
    final medals = [context.pv.gold, gradeColor(context, 'Silver'), gradeColor(context, 'Bronze')];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Icon(Icons.emoji_events_outlined, color: context.pv.gold),
        const SizedBox(width: 8),
        Expanded(child: Semantics(header: true, child: Text(week ? tr('Podium de la semaine', 'This week’s podium') : tr('Podium de la saison', 'Season podium'), style: context.text.titleLarge))),
      ]),
      const SizedBox(height: 10),
      for (final r in top) Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: r['me'] == true ? context.pv.raised : context.pv.card,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Container(
                width: 40, height: 40, alignment: Alignment.center,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: medals[(r['rank'] as int) - 1], width: 2)),
                child: Text('${r['rank']}', semanticsLabel: ordinal(r['rank'] as int), style: context.text.titleMedium!.copyWith(color: medals[(r['rank'] as int) - 1], fontWeight: FontWeight.w800)),
              ),
              const SizedBox(width: 12),
              Avatar((r['user'] as Json)['pseudo'] as String?, size: 40, cosmetic: (r['user'] as Json)['cosmetic'] as String?),
              const SizedBox(width: 12),
              Expanded(child: Text(r['me'] == true ? tr('${userName(r['user'] as Json)} (moi)', '${userName(r['user'] as Json)} (me)') : userName(r['user'] as Json), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.titleMedium)),
              Text('${num0(r['points'] as int)} pts', style: context.text.titleMedium!.copyWith(fontFeatures: tabular)),
            ]),
          ),
        ),
      ),
      const SizedBox(height: 6),
    ]);
  }
}

class _Row extends StatelessWidget {
  const _Row(this.rank, this.user, this.value, this.detail, this.me);
  final int rank;
  final Json user;
  final String value, detail;
  final bool me;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: me ? context.pv.raised : Colors.transparent,
    child: PlayerRow(rank: rank, user: user, value: value, detail: detail, me: me),
  );
}

class PlayerRow extends StatelessWidget {
  const PlayerRow({super.key, required this.rank, required this.user, required this.value, this.detail = '', this.me = false, this.trailing});
  final int rank;
  final Json user;
  final String value, detail;
  final bool me;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    child: Row(
      children: [
        SizedBox(
          width: 34,
          child: rank <= 3 ? Icon(Icons.emoji_events, semanticLabel: ordinal(rank), color: [context.pv.gold, gradeColor(context, 'Silver'), gradeColor(context, 'Bronze')][rank - 1]) : Text('$rank', style: context.text.titleSmall!.copyWith(fontFeatures: tabular)),
        ),
        Avatar(user['pseudo'] as String?, size: 36, cosmetic: user['cosmetic'] as String?),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(me ? tr('${userName(user)} (moi)', '${userName(user)} (me)') : userName(user), style: context.text.titleSmall, overflow: TextOverflow.ellipsis),
              if (detail.isNotEmpty) Text(detail, style: context.text.bodySmall),
            ],
          ),
        ),
        Text(value, style: context.text.titleSmall!.copyWith(fontFeatures: tabular)),
        ?trailing,
      ],
    ),
  );
}

void openProfile(BuildContext context, WidgetRef ref, Json user) => showModalBottomSheet<void>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  constraints: const BoxConstraints(maxWidth: 560),
  builder: (sheet) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Avatar(user['pseudo'] as String?, size: 64, cosmetic: user['cosmetic'] as String?),
        const SizedBox(height: 8),
        Text(userName(user), style: context.text.headlineSmall),
        const SizedBox(height: 4),
        Text(tr('Niveau ${user['level']}', 'Level ${user['level']}'), style: context.text.bodyMedium),
        const SizedBox(height: 4),
        RankBadge(user['grade'] as String),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          icon: const Icon(Icons.flag_outlined),
          label: Text(tr('Signaler', 'Report')),
          onPressed: () {
            Navigator.pop(sheet);
            reportDialog(context, ref, 'user', user['id'] as String);
          },
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          icon: const Icon(Icons.block),
          label: Text(tr('Bloquer ce joueur', 'Block this player')),
          onPressed: () async {
            Navigator.pop(sheet);
            if (!await confirm(context, tr('Bloquer ${userName(user)} ?', 'Block ${userName(user)}?'), tr('Vous ne verrez plus vos messages ni vos profils.', 'You will no longer see each other’s messages or profiles.'), tr('Bloquer', 'Block')) || !context.mounted) return;
            if (await guard(context, () => ref.send('block_user', {'p_user': user['id'], 'p_block': true})) && context.mounted) toast(context, tr('Joueur bloqué.', 'Player blocked.'));
          },
        ),
        TextButton(
          onPressed: () {
            Navigator.pop(sheet);
            context.push('/friends');
          },
          child: Text(tr('Gérer mes amis', 'Manage friends')),
        ),
      ],
    ),
  ),
);
