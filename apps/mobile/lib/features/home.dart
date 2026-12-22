import 'dart:math' show min;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/install.dart' as install;
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/trophy.dart';
import '../core/media.dart';
import '../core/widgets.dart';
import 'journal.dart';
import 'discover.dart';
import 'hero.dart';
import 'ticket.dart';
import 'videos.dart';

String utcDay(DateTime local) => DateTime(local.year, local.month, local.day).toUtc().toIso8601String();

/// Le serveur trie déjà par coup d’envoi. Conserver cet ordre dans chaque groupe.
List<Fixture> upcomingMatches(Iterable<Fixture> matches, Iterable<Object?> competitions) {
  final favorites = competitions.toSet();
  final priority = <Fixture>[], other = <Fixture>[];
  for (final f in matches) {
    if (!f.open) continue;
    final group = f.favorite || favorites.contains(f.competitionId) ? priority : other;
    if (group.length < 4) group.add(f);
    if (priority.length == 4) break;
  }
  return [...priority, ...other.take(4 - priority.length)];
}

/// Sur téléphone, chaque onglet garde l'accès aux notifications et au profil ; sur ordinateur, la barre du haut s'en charge.
class MobileAccountActions extends StatelessWidget {
  const MobileAccountActions({super.key});
  @override
  Widget build(BuildContext context) => MediaQuery.sizeOf(context).width >= 1000 ? const SizedBox.shrink() : const AccountActions();
}

/// Pose l'app web sur l'écran d'accueil : invitation du navigateur, sinon les gestes à faire.
Future<void> installApp(BuildContext context) async {
  if (install.canPrompt) {
    if (await install.promptInstall() && context.mounted) toast(context, tr('PredVibe est sur ton écran d’accueil.', 'PredVibe is on your home screen.'));
    return;
  }
  final steps = install.isIOS
      ? [
          (Icons.ios_share, tr('Touche le bouton Partager de Safari, en bas de l’écran.', 'Tap Safari’s Share button at the bottom of the screen.')),
          (Icons.add_box_outlined, tr('Choisis « Sur l’écran d’accueil », puis « Ajouter ».', 'Choose “Add to Home Screen”, then “Add”.')),
        ]
      : [
          (Icons.more_vert, tr('Ouvre le menu du navigateur (les trois points).', 'Open the browser menu (three dots).')),
          (Icons.install_mobile, tr('Choisis « Installer l’application » ou « Ajouter à l’écran d’accueil ».', 'Choose “Install app” or “Add to Home screen”.')),
        ];
  await showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr('Installer PredVibe', 'Install PredVibe')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, (icon, text)) in steps.indexed) ListTile(contentPadding: EdgeInsets.zero, leading: CircleAvatar(child: Text('${i + 1}')), title: Text(text), trailing: Icon(icon)),
        const SizedBox(height: 8),
        Text(tr('L’app s’ouvre ensuite en plein écran, comme une app du store.', 'The app then opens full screen, like a store app.'), style: c.text.bodySmall),
      ]),
      actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(tr('Compris', 'Got it')))],
    ),
  );
}

/// Dans l'app, le symbole seul ramène à l'accueil. Le nom complet reste sur l'écran d'entrée et la connexion.
class HomeLogo extends StatelessWidget {
  const HomeLogo({super.key});
  @override
  Widget build(BuildContext context) => IconButton(tooltip: tr('PredVibe, retour à l’accueil', 'PredVibe, back to home'), onPressed: () => context.go('/home'), icon: const Logo(wordmark: false, size: 28));
}

class AccountActions extends ConsumerWidget {
  const AccountActions({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(profileProvider)?['unread'] as int? ?? 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(tooltip: tr('VibeWrapped : ton bilan de l’année', 'VibeWrapped: your year in review'), icon: const Icon(Icons.auto_awesome_outlined), onPressed: () => context.push('/wrapped')),
        IconButton(
          tooltip: tr('Notifications, $unread non lues', 'Notifications, $unread unread'),
          onPressed: () => context.push('/notifications'),
          icon: Badge(
            isLabelVisible: unread > 0,
            backgroundColor: lime,
            label: Text('$unread', style: const TextStyle(color: midnight, fontWeight: FontWeight.w700)),
            child: const Icon(Icons.notifications_outlined),
          ),
        ),
        // Sur téléphone, l'installation est dans les raccourcis de l'accueil : l'en-tête garde la place du solde.
        if (install.installable && MediaQuery.sizeOf(context).width >= 1000) IconButton(tooltip: tr('Installer l’app sur l’écran d’accueil', 'Install the app on your home screen'), icon: const Icon(Icons.install_mobile), onPressed: () => installApp(context)),
        IconButton(tooltip: tr('Profil', 'Profile'), icon: const Icon(Icons.account_circle_outlined), onPressed: () => context.go('/profile')),
      ],
    );
  }
}

enum _Period { featured, today, tomorrow, favorites }

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key, this.live = false});
  final bool live;
  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  String? sport;
  int? competition;
  _Period period = _Period.featured;
  int limit = 10;
  void apply(VoidCallback change) => setState(() {
    change();
    limit = 10;
  });
  void chooseSport(String? code) {
    if (openAgenda(context, code)) return;
    apply(() {
      sport = code;
      competition = null;
    });
  }
  void chooseLeague(int? id) => apply(() => competition = id);

  Widget leagues(BuildContext context, {bool sheet = false}) => Read(query('list_competitions'), (context, d) {
    final list = (d as List).cast<Json>().where((c) => sport == null || c['sport'] == sport);
    final favorites = ref.read(profileProvider)?['fav_competitions'] as List? ?? const [];
    final ordered = [...list.where((c) => favorites.contains(c['id'])), ...list.where((c) => !favorites.contains(c['id']))];
    Widget item(int? id, String title, IconData icon) => ListTile(
      leading: Icon(icon, size: 19),
      selected: competition == id,
      selectedTileColor: context.pv.raised,
      selectedColor: context.pv.accent,
      title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
      onTap: () {
        chooseLeague(id);
        if (sheet) Navigator.pop(context);
      },
    );
    return Column(
      children: [
        item(null, tr('Toutes les compétitions', 'All competitions'), Icons.apps),
        for (final c in ordered) item(c['id'] as int, c['name'] as String, favorites.contains(c['id']) ? Icons.star : sportIcon(c['sport'] as String)),
      ],
    );
  });

  void openLeagues() => showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    builder: (context) => SafeArea(child: ListView(children: [leagues(context, sheet: true)])),
  );

  Widget sports(bool wide) => Read(query('list_sports'), rows: 0, (context, d) {
    final all = [(null, tr('Tous', 'All')), ...sportChoices(d as List)];
    if (wide) {
      return Column(
        children: [
          for (final (code, name) in all)
            ListTile(
              selected: sport == code,
              selectedColor: context.pv.accent,
              selectedTileColor: context.pv.raised,
              leading: Icon(code == null ? Icons.apps : sportIcon(code), size: 20),
              title: Text(name, style: context.text.titleSmall),
              onTap: () => chooseSport(code),
            ),
        ],
      );
    }
    return SizedBox(
      height: 54,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final (code, name) in all)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Center(
                child: ChoiceChip(
                  showCheckmark: false,
                  avatar: Icon(code == null ? Icons.apps : sportIcon(code), size: 18, color: sport == code ? Theme.of(context).colorScheme.onPrimary : context.pv.muted),
                  label: Text(name),
                  selected: sport == code,
                  onSelected: (_) => chooseSport(code),
                ),
              ),
            ),
        ],
      ),
    );
  });

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(profileProvider);
    final today = DateTime.now();
    DateTime day(int offset) => DateTime(today.year, today.month, today.day + offset);
    final paused = me?['paused_until'] == null ? null : localDate(me!['paused_until'] as String);
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final live = widget.live;
    final start = live
        ? -1
        : period == _Period.tomorrow
        ? 1
        : 0;
    final end = live || period == _Period.today
        ? 1
        : period == _Period.tomorrow
        ? 2
        : 8;
    final q = query('list_fixtures', {
      'p_from': utcDay(day(start)),
      'p_to': utcDay(day(end)),
      'p_sport': sport,
      'p_competition': competition,
      'p_favorites': period == _Period.favorites,
    });
    final featured = !live && period == _Period.featured && sport == null && competition == null;
    final search = tr('Rechercher', 'Search'), calendar = tr('Calendrier', 'Calendar');
    final filter = IconButton(
      tooltip: tr('Compétitions', 'Competitions'),
      onPressed: openLeagues,
      icon: Icon(Icons.tune, color: competition == null ? null : context.pv.accent),
    );
    final center = Column(
      children: [
        if (!wide)
          Padding(
            padding: const EdgeInsets.only(left: 12, right: 4, top: 4),
            child: Row(
              children: [
                const HomeLogo(),
                const SizedBox(width: 4),
                const Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: FittedBox(fit: BoxFit.scaleDown, child: WalletChip()),
                  ),
                ),
                IconButton(tooltip: search, onPressed: () => context.go('/matches?search=1'), icon: const Icon(Icons.search)),
                const AccountActions(),
              ],
            ),
          ),
        Expanded(
          child: PageList(
            children: [
              if (paused != null && paused.isAfter(today))
                NoticeBar(
                  Icons.pause_circle_outline,
                  tr('Pause active jusqu’au ${dayMonth(paused)}. Le classement à points reste ouvert.', 'Break until ${dayMonth(paused)}. The points table stays open.'),
                ),
              if (!wide) sports(false),
              if (featured) ...[
                const SizedBox(height: 8),
                Read(query('live_shows'), rows: 0, (context, d) => Column(children: [for (final s in (d as List? ?? const []).cast<Json>()) LiveStage(s, key: ValueKey(s['id']))])),
                Read(query('home_hero'), rows: 2, (context, d) {
                  final cards = ((d as Json)['cards'] as List).cast<Json>();
                  // Preserve editorial campaigns, then surface playable matches before social cards.
                  return HeroCarousel([
                    for (final c in cards)
                      if (c['kind'] == 'custom' || c['kind'] == 'match') c,
                    for (final c in cards)
                      if (c['kind'] != 'custom' && c['kind'] != 'match') c,
                  ]);
                }),
              ],
              if (live)
                Row(
                  children: [
                    Expanded(child: Text(tr('En direct', 'Live'), style: context.text.headlineSmall)),
                    if (!wide) filter,
                  ],
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final (id, name) in [
                              (_Period.featured, tr('À la une', 'Featured')),
                              (_Period.today, tr('Aujourd’hui', 'Today')),
                              (_Period.tomorrow, tr('Demain', 'Tomorrow')),
                              (_Period.favorites, tr('Favoris', 'Favourites')),
                            ])
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: ChoiceChip(showCheckmark: false, label: Text(name), selected: period == id, onSelected: (_) => apply(() => period = id)),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (!wide) filter,
                    if (!wide) IconButton(tooltip: calendar, onPressed: () => context.go('/matches'), icon: const Icon(Icons.calendar_month_outlined)),
                  ],
                ),
              if (competition != null)
                Read(query('list_competitions'), rows: 0, (context, d) {
                  final league = (d as List).cast<Json>().where((c) => c['id'] == competition).firstOrNull;
                  return ListTile(
                    title: Text(league?['name'] as String? ?? tr('Compétition', 'Competition')),
                    trailing: IconButton(tooltip: tr('Effacer le filtre', 'Clear filter'), onPressed: () => chooseLeague(null), icon: const Icon(Icons.close)),
                  );
                }),
              const SizedBox(height: 8),
              if (featured)
                Consumer(
                  builder: (context, ref, _) {
                    final d = ref.watch(readProvider(query('list_announcements'))).value?.data;
                    return d is List && d.isNotEmpty ? Padding(padding: const EdgeInsets.only(bottom: 12), child: AnnouncementBar(d.cast<Json>())) : const SizedBox.shrink();
                  },
                ),
              if (featured) const Padding(padding: EdgeInsets.only(bottom: 12), child: DiscoverStrip()),
              if (featured && deskEnabled) const JournalTile(),
              if (sport != null && competition == null) AgendaLink(sport),
              Read(q, (context, d) {
                final all = fixtures(d);
                final shown = live
                    ? all.where((f) => f.status == 'live').toList()
                    : period == _Period.featured
                    ? upcomingMatches(all, me?['fav_competitions'] as List? ?? const [])
                    : all;
                if (shown.isEmpty) {
                  return EmptyState(
                    live ? Icons.sensors_off : Icons.event_busy_outlined,
                    live ? tr('Aucun match en direct', 'No live matches') : tr('Aucun match pour ce choix', 'No matching fixtures'),
                    period == _Period.favorites
                        ? tr('Suis un match ou une compétition pour le retrouver ici.', 'Follow a match or competition to see it here.')
                        : tr('Explore les prochaines rencontres dans le calendrier.', 'Browse the calendar for upcoming matches.'),
                    action: calendar,
                    onAction: () => context.go('/matches'),
                  );
                }
                return Column(
                  children: [
                    for (final (i, f) in shown.take(limit).indexed) ...[
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: MatchCard(f, showDay: !live, odds: !live, arena: true),
                      ),
                      if (!live && i == min(shown.length, 3) - 1) VideoHub(sport: sport, key: ValueKey('videos$sport')),
                    ],
                    if (shown.length > limit) OutlinedButton(onPressed: () => setState(() => limit += 10), child: Text(tr('Afficher plus', 'Show more'))),
                  ],
                );
              }),
              if (!live)
                OutlinedButton.icon(onPressed: () => context.go('/matches'), icon: const Icon(Icons.calendar_month_outlined), label: Text(tr('Tous les matchs', 'All matches'))),
              if (featured || sport != null) AdSlot('home', context: {'sport': ?sport}),
              if (featured) ...[
                SectionTitle(tr('Mes ligues', 'My leagues'), action: tr('Tout voir', 'See all'), onAction: () => context.go('/squads')),
                Read(query('my_squads'), rows: 1, (context, d) {
                  final l = (d as List).cast<Json>().where((s) => s['state'] != 'archived' && s['state'] != 'cancelled').take(3).toList();
                  if (l.isEmpty) {
                    return Card(
                      child: ListTile(
                        leading: const Icon(Icons.group_add_outlined),
                        title: Text(tr('Crée une ligue avec tes amis', 'Start a league with friends')),
                        subtitle: Text(tr('Un code suffit pour les inviter.', 'One code is all they need.')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => context.push('/create-squad'),
                      ),
                    );
                  }
                  return Card(
                    child: Column(
                      children: [
                        for (final s in l)
                          ListTile(
                            leading: Crest(s['name'] as String, size: 34),
                            title: Text(s['name'] as String, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(plural(s['members'] as int, 'membre', 'membres', 'member', 'members')),
                            trailing: s['rank'] == null ? null : Text(ordinal(s['rank'] as int), style: context.text.titleLarge),
                            onTap: () => context.push('/squad/${s['id']}'),
                          ),
                      ],
                    ),
                  );
                }),
                Read(
                  query('feed'),
                  rows: 1,
                  (context, d) => (d as List).isEmpty
                      ? const SizedBox()
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [SectionTitle(tr('Chez tes amis', 'From your friends')), for (final i in d.cast<Json>().take(8)) _FeedItem(i)],
                        ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    if (!wide) return center;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1440),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: 224,
              child: ListView(
                primary: false,
                padding: const EdgeInsets.fromLTRB(12, 12, 0, 24),
                children: [
                  Card(
                    child: Column(
                      children: [
                        ListTile(leading: const Icon(Icons.search), title: Text(search), onTap: () => context.go('/matches?search=1')),
                        ListTile(leading: const Icon(Icons.calendar_month_outlined), title: Text(calendar), onTap: () => context.go('/matches')),
                      ],
                    ),
                  ),
                  Card(
                    child: ExpansionTile(title: Text(tr('Compétitions', 'Competitions')), tilePadding: const EdgeInsets.symmetric(horizontal: 12), children: [leagues(context)]),
                  ),
                  SectionTitle(tr('Sports', 'Sports')),
                  Card(child: sports(true)),
                ],
              ),
            ),
            Expanded(child: center),
            const SizedBox(width: 304, child: TicketPanel()),
          ],
        ),
      ),
    );
  }
}

class _FeedItem extends ConsumerWidget {
  const _FeedItem(this.i);
  final Json i;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = i['payload'] as Json, u = i['user'] as Json, name = userName(u);
    final text = switch (i['kind']) {
      'trophy' => tr('$name décroche le trophée ${trophyName(p['code'] as String)}', '$name earned the ${trophyName(p['code'] as String)} trophy'),
      'exact' => tr(
        '$name avait le score exact : ${p['home']} ${p['home_score']} – ${p['away_score']} ${p['away']}',
        '$name called the exact score: ${p['home']} ${p['home_score']} – ${p['away_score']} ${p['away']}',
      ),
      _ => tr('$name remporte la ligue ${p['name']}', '$name won the ${p['name']} league'),
    };
    final on = i['clapped'] == true;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: i['kind'] == 'trophy' ? TrophyIcon(p['code'] as String, size: 40) : Avatar(u['pseudo'] as String?, cosmetic: u['cosmetic'] as String?),
        title: Text(text, style: context.text.bodyMedium),
        subtitle: Text(ago(localDate(i['at'] as String))),
        trailing: TextButton.icon(
          onPressed: () => guard(context, () => ref.send('clap', {'p_item': i['key']})),
          icon: Icon(on ? Icons.thumb_up : Icons.thumb_up_outlined, size: 18, semanticLabel: tr('Applaudir', 'Applaud')),
          label: Text('${i['claps']}'),
        ),
      ),
    );
  }
}
