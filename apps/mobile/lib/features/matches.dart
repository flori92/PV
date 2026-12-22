import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/media.dart';
import '../core/widgets.dart';
import 'journal.dart';
import 'challenges.dart';
import 'home.dart';
import 'team_alerts.dart';
import 'rank.dart';
import 'ticket.dart';

enum MatchFilter {
  all, upcoming, open, live, finished;

  String get label => switch (this) {
    all => tr('Tous les statuts', 'All statuses'),
    upcoming => tr('À venir', 'Upcoming'),
    open => tr('Pronostics ouverts', 'Open for picks'),
    live => tr('En cours', 'In progress'),
    finished => tr('Terminés', 'Finished'),
  };

  bool accepts(Fixture f) => switch (this) {
    all => true,
    upcoming => f.status == 'scheduled' && f.kickoff.isAfter(DateTime.now()),
    open => f.open,
    live => f.status == 'live',
    finished => f.status == 'finished',
  };
}

final _wordBreaks = RegExp(r"[\s.’'–-]+");

String searchKey(String value) {
  var text = value.trim().toLowerCase().replaceAll('œ', 'oe').replaceAll('æ', 'ae').replaceAll('ß', 'ss');
  for (final entry in const {'àáâãäå': 'a', 'èéêë': 'e', 'ìíîï': 'i', 'òóôöõø': 'o', 'ùúûü': 'u', 'ç': 'c', 'ñ': 'n', 'ýÿ': 'y'}.entries) {
    for (final letter in entry.key.split('')) {
      text = text.replaceAll(letter, entry.value);
    }
  }
  return text.replaceAll(_wordBreaks, ' ');
}

class MatchesPage extends ConsumerStatefulWidget {
  const MatchesPage({super.key, this.searchOnOpen = false});
  final bool searchOnOpen;
  @override
  ConsumerState<MatchesPage> createState() => _MatchesPageState();
}

class _MatchesPageState extends ConsumerState<MatchesPage> {
  static const _before = 4, _after = 45;
  final _days = ScrollController(initialScrollOffset: (_before - 1) * 72);
  final _sports = ScrollController();
  final search = TextEditingController();
  int offset = 0;
  int? comp;
  String? sport;
  MatchFilter filter = MatchFilter.all;
  bool favs = false;
  late bool searching = widget.searchOnOpen;

  @override
  void dispose() {
    _days.dispose();
    _sports.dispose();
    search.dispose();
    super.dispose();
  }

  void _scrollSports(int direction) {
    if (!_sports.hasClients) return;
    final position = _sports.position;
    final target = (position.pixels + direction * position.viewportDimension * .8).clamp(0.0, position.maxScrollExtent).toDouble();
    _sports.animateTo(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final n = DateTime.now();
    DateTime day(int i) => DateTime(n.year, n.month, n.day + i);
    final q = query('list_fixtures', {
      // Une recherche porte sur toute la période affichée, pas sur le seul jour choisi.
      'p_from': utcDay(day(searching ? -_before : offset)), 'p_to': utcDay(day(searching ? 15 : offset + 1)), 'p_competition': comp, 'p_favorites': favs, 'p_sport': sport,
    });
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 4, 0), child: Row(children: [
        if (searching) Expanded(child: TextField(controller: search, autofocus: true, onChanged: (_) => setState(() {}), decoration: InputDecoration(hintText: tr('Club ou compétition', 'Club or competition'), isDense: true)))
        else ...[Expanded(child: Semantics(header: true, child: Text(tr('Matchs', 'Matches'), style: context.text.headlineMedium))), const Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: WalletChip())), const MobileAccountActions()],
        PopupMenuButton<MatchFilter>(
          tooltip: tr('Filtrer par statut', 'Filter by status'),
          initialValue: filter,
          icon: Icon(Icons.filter_list, color: filter == MatchFilter.all ? null : context.pv.accent),
          onSelected: (value) => setState(() => filter = value),
          itemBuilder: (_) => [
            for (final item in MatchFilter.values)
              CheckedPopupMenuItem(value: item, checked: item == filter, child: Text(item.label)),
          ],
        ),
        IconButton(icon: Icon(searching ? Icons.close : Icons.search), tooltip: searching ? tr('Fermer la recherche', 'Close search') : tr('Rechercher', 'Search'), onPressed: () => setState(() { searching = !searching; search.clear(); })),
      ])),
      if (!searching) SizedBox(height: 68, child: ListView.builder(controller: _days, scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8), itemExtent: 72, itemCount: _before + _after, itemBuilder: (context, i) {
        final o = i - _before, sel = o == offset, cs = Theme.of(context).colorScheme;
        return Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Semantics(selected: sel, button: true, child: Material(color: sel ? cs.primary : context.pv.card, borderRadius: BorderRadius.circular(10), child: InkWell(borderRadius: BorderRadius.circular(10), onTap: () => setState(() => offset = o),
          child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 6), child: Text(dayLabel(day(o), short: true), style: context.text.labelMedium!.copyWith(color: sel ? cs.onPrimary : null)))))))));
      })),
      if (sport != null && comp == null) AgendaLink(sport),
      Read(query('list_sports'), rows: 0, (context, d) {
        final showArrows = MediaQuery.sizeOf(context).width >= 900;
        return SizedBox(height: 76, child: Row(children: [
          if (showArrows) IconButton(tooltip: tr('Sports précédents', 'Previous sports'), onPressed: () => _scrollSports(-1), icon: const Icon(Icons.chevron_left)),
          Expanded(child: ListView(controller: _sports, scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
            for (final (code, label) in [(null, tr('Tous', 'All')), ...sportChoices(d as List)])
              _SportTab(code == null ? Icons.apps : sportIcon(code), label, sport == code, () { if (!openAgenda(context, code)) setState(() { sport = code; comp = null; }); }),
          ])),
          if (showArrows) IconButton(tooltip: tr('Sports suivants', 'More sports'), onPressed: () => _scrollSports(1), icon: const Icon(Icons.chevron_right)),
        ]));
      }),
      Read(query('list_competitions'), rows: 0, (context, d) => SizedBox(height: 56, child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
        for (final (label, sel, tap) in [
          if (filter != MatchFilter.all) ('${filter.label}  ×', true, () => filter = MatchFilter.all),
          (tr('Toutes', 'All'), comp == null && !favs && filter == MatchFilter.all, () { comp = null; favs = false; filter = MatchFilter.all; }),
          (tr('Favoris', 'Favourites'), favs, () => favs = !favs),
          for (final c in (d as List).cast<Json>().where((c) => sport == null || c['sport'] == sport)) (c['name'] as String, comp == c['id'], () => comp = comp == c['id'] ? null : c['id'] as int),
        ]) Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: ChoiceChip(label: Text(label), selected: sel, onSelected: (_) => setState(tap))),
      ]))),
      Expanded(child: PageList(children: [
        Read(q, (context, d) {
          final s = searchKey(search.text);
          final list = fixtures(d).where(filter.accepts).where((f) =>
              s.isEmpty || searchKey('${f.home} ${f.away} ${f.competition}').contains(s)).toList();
          if (list.isEmpty) {
            if (filter != MatchFilter.all) {
              return EmptyState(Icons.filter_list_off, tr('Aucun match pour ce statut', 'No matches with this status'),
                filter.label, action: tr('Tous les statuts', 'All statuses'), onAction: () => setState(() => filter = MatchFilter.all));
            }
            if (!favs && !searching) return _NextDay(sport, comp, day(offset + 1), (d) => setState(() => offset = DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(n.year, n.month, n.day)).inDays));
            return EmptyState(Icons.event_busy_outlined, tr('Aucun match', 'No matches'), favs ? tr('Ajoute une étoile à un match ou choisis tes compétitions dans les réglages.', 'Star a match or pick your competitions in settings.') : tr('Essaie un autre jour ou une autre compétition.', 'Try another day or competition.'));
          }
          final groups = <int, List<Fixture>>{};
          for (final f in list) { (groups[f.competitionId] ??= []).add(f); }
          return Column(children: [for (final g in groups.entries) _League(g.value.first.competition, g.value, showDay: searching, key: ValueKey(g.key))]);
        }),
      ])),
    ]);
  }
}

/// Jour sans match : on propose directement la prochaine date où il y en a, avec un aperçu.
class _NextDay extends StatelessWidget {
  const _NextDay(this.sport, this.comp, this.from, this.go);
  final String? sport;
  final int? comp;
  final DateTime from;
  final void Function(DateTime) go;
  @override
  Widget build(BuildContext context) => Read(query('next_fixtures', {'p_from': utcDay(from), 'p_competition': comp, 'p_sport': sport}), rows: 2, (context, d) {
    final next = fixtures(d);
    if (next.isEmpty) return EmptyState(Icons.event_busy_outlined, tr('Aucun match', 'No matches'), tr('Aucun match programmé pour ce choix dans les douze prochains mois.', 'No match scheduled for this choice in the next twelve months.'));
    final first = next.first.kickoff, same = next.where((f) => dayLabel(f.kickoff) == dayLabel(first)).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      NoticeBar(Icons.event_outlined, tr('Pas de match ce jour-là. Prochains : ${dayLabel(first).toLowerCase()}.', 'No matches that day. Next: ${dayLabel(first)}.')),
      for (final f in same.take(4)) Padding(padding: const EdgeInsets.only(bottom: 12), child: MatchCard(f, calendar: true, showDay: true)),
      if (DateTime(first.year, first.month, first.day).difference(DateTime.now()).inDays < _MatchesPageState._after) OutlinedButton(onPressed: () => go(first), child: Text(tr('Voir les ${plural(same.length, 'match', 'matchs', '', '')} de ce jour', 'See ${plural(same.length, '', '', 'match', 'matches')} on that day'))),
    ]);
  });
}

class _SportTab extends StatelessWidget {
  const _SportTab(this.icon, this.label, this.on, this.onTap);
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = on ? context.pv.accent : context.pv.muted;
    return Semantics(button: true, selected: on, child: InkWell(borderRadius: BorderRadius.circular(12), onTap: onTap, child: ConstrainedBox(constraints: const BoxConstraints(minWidth: 72), child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6), child: FittedBox(fit: BoxFit.scaleDown, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
      Container(padding: const EdgeInsets.all(8), decoration: BoxDecoration(shape: BoxShape.circle, color: on ? context.pv.raised : context.pv.card, border: Border.all(color: on ? c : context.pv.line)), child: Icon(icon, size: 20, color: c)),
      const SizedBox(height: 4), Text(label, style: context.text.labelSmall!.copyWith(color: c))]))))));
  }
}

class _League extends StatefulWidget {
  const _League(this.name, this.list, {super.key, this.showDay = false});
  final String name;
  final List<Fixture> list;
  final bool showDay;
  @override
  State<_League> createState() => _LeagueState();
}

class _LeagueState extends State<_League> {
  bool open = true;
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
    // Une photo par championnat, pas par match : une journée peut en compter des centaines.
    Semantics(button: true, expanded: open, child: PhotoCard(widget.list.first, margin: const EdgeInsets.only(bottom: 10), onTap: () => setState(() => open = !open), (context) => Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Row(children: [
      Icon(sportIcon(widget.list.first.sport), size: 20, color: context.pv.muted), const SizedBox(width: 8), Flag(widget.list.first.country, size: 18), Expanded(child: Text(widget.name, style: context.text.titleLarge)), Text('${widget.list.length}', style: context.text.labelMedium!.copyWith(color: context.pv.muted)), Icon(open ? Icons.expand_less : Icons.expand_more, color: context.pv.muted)]))))),
    if (open) for (final f in widget.list) Padding(padding: const EdgeInsets.only(bottom: 12), child: MatchCard(f, calendar: true, showDay: widget.showDay, league: false)),
  ]);
}

// ---------------------------------------------------------------- centre de match
class MatchPage extends ConsumerWidget {
  const MatchPage(this.id, {super.key,this.timeline=false});
  final bool timeline;
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = query('get_fixture', {'p_id': id});
    final data = ref.watch(readProvider(q)).value?.data as Json?;
    final f = data == null ? null : Fixture(data);
    final timelineEnabled=f?.sport=='football';
    return DefaultTabController(key: ValueKey(timelineEnabled), length: timelineEnabled ? 5 : 4, initialIndex: timelineEnabled && timeline ? 1 : 0, child: Scaffold(
      appBar: AppBar(title: Text(f?.competition ?? ''), actions: [
        if (f != null) IconButton(tooltip: f.favorite ? tr('Ne plus suivre', 'Unfollow') : tr('Suivre ce match', 'Follow this match'), icon: Icon(f.favorite ? Icons.star_rounded : Icons.star_outline_rounded, color: f.favorite ? context.pv.gold : null),
            onPressed: () => guard(context, () => ref.send('toggle_favorite', {'p_fixture': id}))),
      ]),
      body: SafeArea(child: f == null
          ? PageList(children: [Read(q, (_, _) => const SizedBox())])
          : Column(children: [
              MatchScene(f, child: _Header(f)),
              TabBar(isScrollable:true,tabAlignment:TabAlignment.start,tabs: [Tab(text: tr('Pronostics', 'Picks')), if(timelineEnabled) Tab(text:tr('Direct & compos','Live & teams')), Tab(text: 'Stats'), Tab(text: tr('Infos', 'Info')), Tab(text: tr('Salon', 'Room'))]),
              Expanded(child: TabBarView(children: [_Markets(q), if(timelineEnabled)MatchFeed(f), _Stats(q), _Info(q), MatchRoom(id)])),
              const SlipBar(),
            ])),
    ));
  }
}

class _Header extends ConsumerWidget {
  const _Header(this.f);
  final Fixture f;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    f.watchExpiry(ref);
    final t = context.text;
    Widget team(String n, String? logo,int? id) => Expanded(child: Column(children: [Crest(n, size: 56, logo: logo), const SizedBox(height: 8), Text(n, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.titleSmall), if(id!=null)FollowTeam(id,n)]));
    final played = f.homeScore != null;
    return Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 14), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      team(f.home, f.homeLogo, f.j['home_id'] as int?),
      SizedBox(width: 112, child: Column(children: [
        const SizedBox(height: 6),
        FittedBox(fit: BoxFit.scaleDown, child: Text(played ? '${f.homeScore} – ${f.awayScore}' : f.status == 'scheduled' ? hour(f.kickoff) : 'VS', maxLines: 1, style: t.displaySmall!.copyWith(fontSize: 28, fontFeatures: tabular))),
        Text(f.status == 'scheduled' && f.kickoff.isAfter(DateTime.now()) ? dayLabel(f.kickoff) : f.statusLabel, style: t.bodySmall, textAlign: TextAlign.center),
        if (f.status == 'live' && f.liveDetail.isNotEmpty) Text(f.liveDetail, style: t.bodySmall, textAlign: TextAlign.center),
      ])),
      team(f.away, f.awayLogo, f.j['away_id'] as int?),
    ]));
  }
}

class _Markets extends StatelessWidget {
  const _Markets(this.q);
  final Query q;
  @override
  Widget build(BuildContext context) => PageList(children: [Read(q, (context, d) {
    final f = Fixture(d as Json), t = context.text;
    final totals = f.factors.keys.where((k) => k.startsWith('OU')).toList()..sort((a, b) {
      final x = double.parse(a.substring(2, a.length - 2)), y = double.parse(b.substring(2, b.length - 2));
      return x == y ? a.compareTo(b) : x.compareTo(y);
    });
    Widget group(String title, List<String> keys, {int cols = 3}) {
      final have = keys.where((k) => f.factors[k] != null).toList();
      if (have.isEmpty) return const SizedBox();
      // Deux noms de clubs ne tiennent pas dans une tuile ; le lecteur d'écran garde le libellé complet.
      final short = {'DC:1N': tr('1 ou N', '1 or X'), 'DC:12': tr('1 ou 2', '1 or 2'), 'DC:N2': tr('N ou 2', 'X or 2')};
      return Padding(padding: const EdgeInsets.only(bottom: 20), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Semantics(header: true, child: Text(title, style: t.titleMedium)), const SizedBox(height: 8),
        LayoutBuilder(builder: (context, c) {
          // Texte agrandi : une colonne de moins plutôt qu'un libellé coupé.
          final n = MediaQuery.textScalerOf(context).scale(1) > 1.4 ? (cols - 1).clamp(1, 4) : cols;
          return Column(children: [for (var i = 0; i < have.length; i += n) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 8), child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var j = i; j < i + n; j++) ...[if (j > i) const SizedBox(width: 8), Expanded(child: j < have.length ? OddsTile(f, have[j], label: short[have[j]] ?? selectionName(have[j], f.home, f.away), value: f.factors[have[j]] as num) : const SizedBox())],
          ])))]);
        }),
      ]));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (f.matchday != null) ...[ScorePicker(f), const SizedBox(height: 20)],
      if (f.status != 'scheduled' || !f.kickoff.isAfter(DateTime.now())) NoticeBar(Icons.lock_outline, tr('Les pronostics sont clos depuis le coup d’envoi.', 'Picks closed at kick-off.'))
      else if (f.factors.isEmpty) EmptyState(Icons.hourglass_empty, tr('Marchés pas encore ouverts', 'Markets not open yet'), tr('Les multiplicateurs paraissent dans les 10 jours avant le match, quand chaque équipe a joué au moins 5 fois.', 'Multipliers appear within 10 days of the match, once each team has played at least 5 times.'))
      else ...[
        if (!f.open) NoticeBar(Icons.pause_circle_outline, tr('Marché suspendu pour le moment.', 'Market paused for now.')),
        group(tr('Résultat du match', 'Match result'), const ['1N2:1', '1N2:N', '1N2:2']),
        group(tr('Vainqueur, prolongation comprise', 'Winner, overtime included'), const ['ML:1', 'ML:2'], cols: 2),
        group(f.sport == 'volleyball' ? tr('Écart de sets', 'Set handicap') : tr('Écart', 'Handicap'), f.factors.keys.where((k) => k.startsWith('HC')).toList()..sort(), cols: 2),
        group('Double chance', const ['DC:1N', 'DC:12', 'DC:N2']),
        group(f.sport == 'football' || f.sport == 'handball' || f.sport == 'hockey' ? tr('Nombre de buts', 'Total goals') : f.sport == 'volleyball' ? tr('Nombre de sets', 'Total sets') : tr('Total de points', 'Total points'), totals, cols: 2),
        group(tr('Les deux équipes marquent', 'Both teams score'), const ['BTTS:Y', 'BTTS:N'], cols: 2),
        group(tr('Score exact', 'Exact score'), [for (var h = 0; h < 5; h++) for (var a = 0; a < 5; a++) 'CS:$h-$a'], cols: 4),
        Text('${(d['has_draw'] ?? true) == true ? tr('Score au terme du temps réglementaire.', 'Score at the end of normal time.') : tr('Score final, prolongation comprise.', 'Final score, overtime included.')} ${tr('Les multiplicateurs viennent d’un calcul interne sur les scores de la saison ; ils n’ont aucune valeur réelle. Fermeture au coup d’envoi.', 'Multipliers come from our own calculation on this season’s scores and have no real value. Closes at kick-off.')}', style: t.bodySmall),
      ],
    ]);
  })]);
}

class _Stats extends StatelessWidget {
  const _Stats(this.q);
  final Query q;
  @override
  Widget build(BuildContext context) => PageList(children: [Read(q, (context, d) {
    final j = d as Json, f = Fixture(j), t = context.text;
    Widget form(String name, List l) => Padding(padding: const EdgeInsets.only(bottom: 16), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(name, style: t.titleSmall), const SizedBox(height: 6),
      if (l.isEmpty) Text(tr('Données indisponibles', 'No data available'), style: t.bodySmall)
      else for (final g in l.cast<Json>()) Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [
        _ResultDot(g['result'] as String), const SizedBox(width: 10), Expanded(child: Text('${g['home']} – ${g['away']}', style: t.bodyMedium, overflow: TextOverflow.ellipsis)), Text('${g['home_score']} – ${g['away_score']}', style: t.labelMedium!.copyWith(fontFeatures: tabular))])),
    ]));
    final table = (j['table'] as List).cast<Json>(), h2h = (j['h2h'] as List).cast<Json>();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(tr('Forme récente', 'Recent form')), form(f.home, j['home_form'] as List), form(f.away, j['away_form'] as List),
      SectionTitle(tr('Confrontations cette saison', 'Head to head this season')),
      if (h2h.isEmpty) Text(tr('Aucune rencontre jouée entre ces équipes.', 'These teams have not met yet.'), style: t.bodySmall),
      for (final g in h2h) Text('${dayMonth(localDate(g['kickoff'] as String))} · ${g['home']} ${g['home_score']} – ${g['away_score']} ${g['away']}', style: t.bodyMedium),
      const SizedBox(height: 12), SectionTitle(tr('Classement', 'League table')),
      if (table.isEmpty) Text(tr('Données indisponibles', 'No data available'), style: t.bodySmall)
      else Card(child: Column(children: [
        _TableRow('', tr('Équipe', 'Team'), tr('J', 'P'), 'Diff', 'Pts', t.bodySmall!),
        for (final (i, r) in table.indexed) ColoredBox(color: r['team'] == f.home || r['team'] == f.away ? context.pv.raised : Colors.transparent,
          child: _TableRow('${i + 1}', r['team'] as String, '${r['played']}', '${(r['diff'] as int) > 0 ? '+' : ''}${r['diff']}', '${r['points']}', t.bodyMedium!.copyWith(fontFeatures: tabular, fontWeight: r['team'] == f.home || r['team'] == f.away ? FontWeight.w700 : null))),
      ])),
    ]);
  })]);
}

class _TableRow extends StatelessWidget {
  const _TableRow(this.a, this.b, this.c, this.d, this.e, this.style);
  final String a, b, c, d, e;
  final TextStyle style;
  @override
  Widget build(BuildContext context) => Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9), child: Row(children: [
    SizedBox(width: 26, child: Text(a, style: style)), Expanded(child: Text(b, style: style, overflow: TextOverflow.ellipsis)),
    for (final (v, w) in [(c, 30.0), (d, 42.0), (e, 36.0)]) SizedBox(width: w, child: Text(v, textAlign: TextAlign.right, style: style)),
  ]));
}

class _ResultDot extends StatelessWidget {
  const _ResultDot(this.r);
  final String r;
  @override
  Widget build(BuildContext context) {
    final (fr, en, c) = switch (r) { 'V' => ('V', 'W', context.pv.good), 'D' => ('D', 'L', context.pv.bad), _ => ('N', 'D', context.pv.muted) };
    return Container(width: 24, height: 24, alignment: Alignment.center, decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: c)), child: Text(tr(fr, en), style: context.text.labelSmall!.copyWith(color: c)));
  }
}

class _Info extends StatelessWidget {
  const _Info(this.q);
  final Query q;
  @override
  Widget build(BuildContext context) => PageList(children: [Read(q, (context, d) {
    final j = d as Json, f = Fixture(j);
    final na = tr('Non communiqué', 'Not provided');
    return Column(children: [
      Read(query('match_media', {'p_id': f.id}), rows: 0, (context, m) => VideoRail(((m as Json?)?['videos'] as List? ?? const []).cast<Json>())),
      AdSlot('match', context: {'sport': f.sport, 'teams': [?f.j['home_id'], ?f.j['away_id']]}),
      Card(child: Column(children: [
      for (final (icon, k, v) in [
        (Icons.schedule, tr('Coup d’envoi (heure locale)', 'Kick-off (local time)'), '${dayLabel(f.kickoff)}, ${hour(f.kickoff)}'),
        (Icons.emoji_events_outlined, tr('Compétition', 'Competition'), j['round'] == null ? f.competition : '${f.competition}, ${tr('journée', 'round')} ${j['round']}'),
        (Icons.stadium_outlined, tr('Stade', 'Venue'), j['venue'] as String? ?? na),
        (Icons.lock_clock_outlined, tr('Fermeture des pronostics', 'Picks close'), tr('Au coup d’envoi', 'At kick-off')),
        (Icons.source_outlined, tr('Source des résultats', 'Results source'), j['source'] as String),
        if (f.live?['source'] != null) (Icons.podcasts, tr('Source du direct', 'Live source'), '${f.live!['source']}, ${f.liveDetail}'),
        (Icons.sync, tr('Dernière actualisation', 'Last update'), f.syncedAt == null ? na : dateTime(f.syncedAt!)),
      ]) ListTile(leading: Icon(icon), title: Text(k, style: context.text.bodySmall), subtitle: Text(v, style: context.text.titleSmall)),
      ListTile(leading: const Icon(Icons.gavel_outlined), title: Text(tr('Règles des marchés', 'Market rules'), style: context.text.titleSmall), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/legal/rules')),
    ]))]);
  })]);
}
