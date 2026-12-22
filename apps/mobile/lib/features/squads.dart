import 'package:flutter/services.dart';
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
import 'rank.dart';

String _state(String s) => switch (s) {
  'open' => tr('Inscriptions ouvertes', 'Open for entry'),
  'active' => tr('En cours', 'Running'),
  'closing' => tr('Derniers résultats', 'Final results'),
  'cancelled' => tr('Annulée', 'Cancelled'),
  _ => tr('Terminée', 'Finished'),
};
String _kind(String k) => switch (k) {
  'duel' => 'VibeDuel',
  'cup' => 'VibeCup',
  _ => 'VibeSquad',
};
Future<void> joinWithCode(BuildContext context, WidgetRef ref, [String? code]) async {
  code ??= await askText(context, tr('Rejoindre avec un code', 'Join with a code'), label: tr('Code à 8 caractères', '8-character code'), ok: tr('Rejoindre', 'Join'), max: 8);
  if (code == null || !context.mounted) return;
  Json? s;
  if (await guard(context, () async => s = await ref.send('redeem_invite', {'p_code': code}) as Json) && context.mounted) context.push('/squad/${s!['id']}');
}

Future<void> shareInvite(BuildContext context, String name, String code) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    title: Text(tr('Invite tes amis', 'Invite your friends')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(tr('Ce code est valable 7 jours. Il n’est affiché qu’une fois.', 'This code lasts 7 days. It is shown only once.')),
        const SizedBox(height: 16),
        SelectableText(code, style: c.text.headlineMedium!.copyWith(letterSpacing: 3)),
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: code));
            toast(context, tr('Code copié.', 'Code copied.'));
          },
          icon: const Icon(Icons.copy, size: 18),
          label: Text(tr('Copier', 'Copy')),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Fermer', 'Close'))),
      FilledButton(
        onPressed: () => SharePlus.instance.share(ShareParams(text: tr('Rejoins « $name » sur PredVibe avec le code $code\npredvibe://invite/$code\nJeu gratuit entre amis, 18+.', 'Join “$name” on PredVibe with code $code\npredvibe://invite/$code\nFree game with friends, 18+.'))),
        child: Text(tr('Partager', 'Share')),
      ),
    ],
  ),
);

class SquadsPage extends ConsumerStatefulWidget {
  const SquadsPage({super.key, this.code});
  final String? code;
  @override
  ConsumerState<SquadsPage> createState() => _SquadsPageState();
}

class _SquadsPageState extends ConsumerState<SquadsPage> {
  final search = TextEditingController();

  void _invite() {
    final code = widget.code;
    if (code == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !await confirm(context, tr('Rejoindre cette ligue ?', 'Join this league?'), tr('Tu as ouvert une invitation avec le code $code.', 'You opened an invitation with code $code.'), tr('Rejoindre', 'Join')) || !mounted) return;
      await joinWithCode(context, ref, code);
    });
  }

  @override
  void initState() {
    super.initState();
    _invite();
  }

  @override
  void didUpdateWidget(SquadsPage old) {
    super.didUpdateWidget(old);
    if (old.code != widget.code) _invite();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
          child: Row(
            children: [
              Expanded(
                child: Semantics(header: true, child: Text(tr('Ligues', 'Leagues'), style: context.text.headlineMedium)),
              ),
              IconButton(tooltip: tr('Mes amis', 'My friends'), icon: const Icon(Icons.person_search_outlined), onPressed: () => context.push('/friends')),
              const MobileAccountActions(),
            ],
          ),
        ),
        TabBar(
          tabs: [
            Tab(text: tr('Mes ligues', 'My leagues')),
            Tab(text: tr('Publiques', 'Public')),
          ],
        ),
        Expanded(
          child: TabBarView(
            children: [
              PageList(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(onPressed: () => context.push('/create-squad'), child: Text(tr('Créer', 'Create'))),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton(onPressed: () => joinWithCode(context, ref), child: Text(tr('J’ai un code', 'I have a code'))),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Read(query('my_squads'), (context, d) => (d as List).isEmpty ? EmptyState(Icons.groups_outlined, tr('Pas encore de ligue', 'No league yet'), tr('Crée la tienne ou entre le code d’un ami. Le classement se joue aux points, gratuitement.', 'Create one or enter a friend’s code. The table runs on points, for free.')) : Column(children: [for (final s in d.cast<Json>()) SquadCard(s)])),
                  const SizedBox(height: 8),
                  Card(
                    child: ListTile(leading: const Icon(Icons.sports_kabaddi_outlined), title: Text(tr('Défier un ami en duel', 'Challenge a friend to a duel')), subtitle: Text(tr('1 à 5 matchs en commun, sans mise.', '1 to 5 shared matches, nothing at stake.')), trailing: const Icon(Icons.chevron_right), onTap: () => _duel(context, ref)),
                  ),
                ],
              ),
              PageList(
                children: [
                  TextField(
                    controller: search,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => setState(() {}),
                    decoration: InputDecoration(hintText: tr('Chercher une ligue ou une coupe', 'Find a league or cup'), prefixIcon: const Icon(Icons.search)),
                  ),
                  const SizedBox(height: 12),
                  Read(query('public_squads', {'p_search': search.text.trim()}), (context, d) => (d as List).isEmpty ? EmptyState(Icons.public_off_outlined, tr('Aucune ligue publique', 'No public leagues'), tr('Tu peux ouvrir la première.', 'You can open the first one.'), action: tr('Créer une ligue', 'Create a league'), onAction: () => context.push('/create-squad')) : Column(children: [for (final s in d.cast<Json>()) SquadCard(s)])),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

Future<void> _duel(BuildContext context, WidgetRef ref) async {
  List<Json> friends = [];
  if (!await guard(context, () async => friends = ((await ref.read(backendProvider).rpc('social', {}) as Json)['friends'] as List).cast<Json>()) || !context.mounted) return;
  if (friends.isEmpty) {
    toast(context, tr('Ajoute d’abord un ami.', 'Add a friend first.'));
    context.push('/friends');
    return;
  }
  var n = 3;
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (sheet) => StatefulBuilder(
      builder: (sheet, set) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('VibeDuel', style: sheet.text.headlineSmall),
            const SizedBox(height: 12),
            Text(tr('Nombre de matchs', 'Number of matches'), style: sheet.text.titleSmall),
            Row(
              children: [
                for (var i = 1; i <= 5; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 8, top: 8),
                    child: ChoiceChip(label: Text('$i'), selected: n == i, onSelected: (_) => set(() => n = i)),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text(tr('Adversaire', 'Opponent'), style: sheet.text.titleSmall),
            for (final f in friends)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Avatar(f['pseudo'] as String?, cosmetic: f['cosmetic'] as String?),
                title: Text(userName(f)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  Json? s;
                  if (await guard(sheet, () async => s = await ref.send('create_duel', {'p_friend': f['id'], 'p_matches': n}) as Json) && sheet.mounted) {
                    Navigator.pop(sheet);
                    if (context.mounted) context.push('/squad/${s!['id']}');
                  }
                },
              ),
          ],
        ),
      ),
    ),
  );
}

class SquadCard extends StatelessWidget {
  const SquadCard(this.s, {super.key});
  final Json s;
  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: InkWell(
      onTap: () => context.push('/squad/${s['id']}'),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Crest(s['name'] as String, size: 42),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s['name'] as String, style: context.text.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 2),
                  Text('${_kind(s['kind'] as String)} · ${s['members']}/${s['capacity']} · ${_state(s['state'] as String)}${s['kind'] == 'cup' ? ' · ${zoneName(s)}' : ''}', style: context.text.bodySmall),
                ],
              ),
            ),
            if (s['rank'] != null) Text(ordinal(s['rank'] as int), style: context.text.titleLarge) else Icon(Icons.chevron_right, color: context.pv.muted),
          ],
        ),
      ),
    ),
  );
}

class CreateSquadPage extends ConsumerStatefulWidget {
  const CreateSquadPage({super.key});
  @override
  ConsumerState<CreateSquadPage> createState() => _CreateSquadPageState();
}

class _CreateSquadPageState extends ConsumerState<CreateSquadPage> {
  final name = TextEditingController(), desc = TextEditingController();
  String kind = 'squad', vis = 'private', zone = '';
  int weeks = 8, cap = 20;
  bool now = true, late = true;

  @override
  void dispose() {
    name.dispose();
    desc.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    final r = await ref.send('create_squad', {'p_kind': kind, 'p_name': name.text.trim(), 'p_description': desc.text.trim(), 'p_visibility': vis, 'p_capacity': cap, 'p_weeks': weeks, 'p_start_now': kind == 'squad' && now, 'p_late_join': late, if (kind == 'cup' && zone.isNotEmpty) 'p_zone': zone}) as Json;
    if (!mounted) return;
    context.pushReplacement('/squad/${r['id']}');
    await shareInvite(context, r['name'] as String, r['code'] as String);
  }

  @override
  Widget build(BuildContext context) {
    final t = context.text, cup = kind == 'cup';
    Widget title(String s) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 8),
      child: Text(s, style: t.titleSmall),
    );
    return Scaffold(
      appBar: AppBar(title: Text(tr('Nouvelle ligue', 'New league'))),
      body: SafeArea(
        child: PageList(
          children: [
            SegmentedButton(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 'squad', label: Text(tr('Ligue', 'League'))),
                ButtonSegment(value: 'cup', label: Text(tr('Coupe à élimination', 'Knockout cup'))),
              ],
              selected: {kind},
              onSelectionChanged: (v) => setState(() {
                kind = v.first;
                cap = kind == 'cup' ? 8 : 20;
              }),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: name,
              maxLength: 40,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(labelText: tr('Nom', 'Name'), hintText: tr('Les collègues', 'The office')),
            ),
            TextField(
              controller: desc,
              maxLength: 280,
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(labelText: tr('Description (facultatif)', 'Description (optional)')),
            ),
            title(tr('Qui peut la voir', 'Who can see it')),
            SegmentedButton(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: 'private', icon: const Icon(Icons.lock_outline, size: 18), label: Text(tr('Privée', 'Private'))),
                ButtonSegment(value: 'public', icon: const Icon(Icons.public, size: 18), label: Text(tr('Publique', 'Public'))),
              ],
              selected: {vis},
              onSelectionChanged: (v) => setState(() => vis = v.first),
            ),
            if (cup) ...[
              title(tr('Participants', 'Players')),
              Wrap(
                spacing: 8,
                children: [
                  for (final n in const [8, 16, 32, 64]) ChoiceChip(label: Text('$n'), selected: cap == n, onSelected: (_) => setState(() => cap = n)),
                ],
              ),
              title(tr('Zone', 'Zone')),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final (k, l) in [('', tr('Tous', 'Everyone')), ('city', tr('Ma ville', 'My city')), ('country', tr('Mon pays', 'My country')), ('continent', tr('Mon continent', 'My continent'))]) ChoiceChip(label: Text(l), selected: zone == k, onSelected: (_) => setState(() => zone = k)),
                ],
              ),
              const SizedBox(height: 8),
              Text(tr('La zone est celle de ta résidence au moment de la création, puis figée. Une coupe ouverte accepte tout le monde.', 'The zone is your residence at creation, then locked. An open cup accepts everyone.'), style: t.bodySmall),
              const SizedBox(height: 12),
              Text(tr('Un tour par semaine à partir de lundi, 4 inscrits au moins. Égalité départagée par les scores exacts, les bons résultats, puis l’inscription la plus ancienne.', 'One round a week from Monday, at least 4 players. Ties go to exact scores, right results, then earliest entry.'), style: t.bodySmall),
            ] else ...[
              title(tr('Durée : ${plural(weeks, 'semaine', 'semaines', 'week', 'weeks')}', 'Length: ${plural(weeks, '', '', 'week', 'weeks')}')),
              Slider(value: weeks.toDouble(), min: 1, max: 12, divisions: 11, label: '$weeks', semanticFormatterCallback: (v) => '${v.round()}', onChanged: (v) => setState(() => weeks = v.round())),
              title(tr('Places : $cap', 'Places: $cap')),
              Slider(value: cap.toDouble(), min: 2, max: 100, divisions: 98, label: '$cap', semanticFormatterCallback: (v) => '${v.round()}', onChanged: (v) => setState(() => cap = v.round())),
              SwitchListTile(contentPadding: EdgeInsets.zero, value: now, onChanged: (v) => setState(() => now = v), title: Text(tr('Commencer tout de suite', 'Start right away')), subtitle: Text(now ? tr('Les matchs classés à venir comptent dès maintenant.', 'Upcoming ranked matches count from now.') : tr('Début lundi, 0 h UTC.', 'Starts Monday, 00:00 UTC.'))),
              if (!now) SwitchListTile(contentPadding: EdgeInsets.zero, value: late, onChanged: (v) => setState(() => late = v), title: Text(tr('Accepter les retardataires', 'Allow late entry')), subtitle: Text(tr('Sans points rétroactifs.', 'With no retroactive points.'))),
            ],
            const SizedBox(height: 12),
            Text(tr('Classement à points : 3 pour le bon résultat, 2 de plus pour le score exact. Les règles sont figées à la création.', 'Points table: 3 for the right result, 2 more for the exact score. Rules are locked once created.'), style: t.bodySmall),
            const SizedBox(height: 16),
            AsyncButton(tr('Créer et inviter', 'Create and invite'), name.text.trim().length >= 3 ? submit : null),
          ],
        ),
      ),
    );
  }
}

class SquadPage extends ConsumerWidget {
  const SquadPage(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final q = query('get_squad', {'p_squad': id}), s = ref.watch(readProvider(q)).value?.data as Json?;
    if (s == null) {
      return Scaffold(
        appBar: AppBar(),
        body: PageList(children: [Read(q, (_, _) => const SizedBox())]),
      );
    }
    final role = s['role'] as String?, boss = role == 'owner' || role == 'admin', cup = s['kind'] == 'cup', member = role != null, live = s['state'] == 'open' || s['state'] == 'active';
    final tabs = [if (cup) (tr('Tableau', 'Bracket'), _Bracket(s)), (tr('Classement', 'Table'), _Board(s, q)), (tr('Matchs', 'Matches'), _Calendar(s, q)), if (member) (tr('Discussion', 'Chat'), _Chat(id, boss)), if (s['kind'] == 'squad') (tr('Club', 'Club'), _Club(s))];
    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Row(children: [if (s['kind'] == 'squad') Padding(padding: const EdgeInsets.only(right: 8), child: ClubEmblem(s, size: 26)), Flexible(child: Text(s['name'] as String, overflow: TextOverflow.ellipsis))]),
          actions: [
            if (boss && s['kind'] != 'duel' && (s['state'] == 'open' || s['state'] == 'active' && s['late_join'] == true))
              IconButton(
                tooltip: tr('Inviter', 'Invite'),
                icon: const Icon(Icons.person_add_alt_1_outlined),
                onPressed: () async {
                  String? code;
                  if (await guard(context, () async => code = await ref.send('create_invite', {'p_squad': id}) as String) && context.mounted) await shareInvite(context, s['name'] as String, code!);
                },
              ),
            PopupMenuButton<String>(
              tooltip: tr('Autres actions', 'More actions'),
              onSelected: (v) async {
                switch (v) {
                  case 'report':
                    await reportDialog(context, ref, 'squad', id);
                  case 'revoke':
                    if (await guard(context, () => ref.send('revoke_invites', {'p_squad': id})) && context.mounted) toast(context, tr('Codes révoqués.', 'Codes revoked.'));
                  case 'leave':
                    if (!await confirm(context, tr('Quitter la ligue ?', 'Leave the league?'), role == 'owner' ? tr('La gestion passe au membre suivant. Sans autre membre, la ligue est supprimée.', 'Control passes to the next member. With no other member, the league is deleted.') : tr('Tes points ne seront plus affichés ici.', 'Your points will no longer show here.'), tr('Quitter', 'Leave')) || !context.mounted) return;
                    if (await guard(context, () => ref.read(backendProvider).rpc('leave_squad', {'p_squad': id})) && context.mounted) {
                      context.go('/squads');
                      ref.invalidate(readProvider);
                    }
                }
              },
              itemBuilder: (_) => [if (boss) PopupMenuItem(value: 'revoke', child: Text(tr('Révoquer les codes', 'Revoke codes'))), PopupMenuItem(value: 'report', child: Text(tr('Signaler la ligue', 'Report league'))), if (member) PopupMenuItem(value: 'leave', child: Text(tr('Quitter', 'Leave')))],
            ),
          ],
          bottom: TabBar(
            isScrollable: tabs.length > 3,
            tabAlignment: tabs.length > 3 ? TabAlignment.start : null,
            tabs: [for (final (l, _) in tabs) Tab(text: l)],
          ),
        ),
        body: SafeArea(child: TabBarView(children: [for (final (_, w) in tabs) w])),
        bottomNavigationBar: !member && live && s['visibility'] == 'public'
            ? SafeArea(
                minimum: const EdgeInsets.all(16),
                child: s['requested'] == true
                    ? Text(tr('Demande envoyée. Un responsable du club va répondre.', 'Request sent. A club manager will reply.'), textAlign: TextAlign.center)
                    : AsyncButton(s['join_policy'] == 'approval' ? tr('Demander à rejoindre', 'Ask to join') : tr('Rejoindre', 'Join'), () => ref.send('join_public', {'p_squad': id})),
              )
            : null,
      ),
    );
  }
}

class _Board extends ConsumerWidget {
  const _Board(this.s, this.q);
  final Json s;
  final Query q;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = s['role'] as String?, boss = role == 'owner' || role == 'admin';
    return PageList(
      children: [
        Text('${_kind(s['kind'] as String)} · ${_state(s['state'] as String)} · ${dayMonth(localDate(s['starts_at'] as String))} – ${dayMonth(localDate(s['ends_at'] as String))}${s['kind'] == 'cup' ? ' · ${zoneName(s)}' : ''}', style: context.text.bodySmall),
        if ((s['description'] as String).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(s['description'] as String)),
        if (s['winner'] != null) Padding(padding: const EdgeInsets.only(top: 12), child: NoticeBar(Icons.emoji_events, tr('Vainqueur : ${s['winner']}', 'Winner: ${s['winner']}'))),
        const SizedBox(height: 12),
        AdSlot('squad', context: {'squad': s['id']}),
        Read(
          q,
          (context, d) => Card(
            child: Column(
              children: [
                for (final r in ((d as Json)['board'] as List).cast<Json>())
                  InkWell(
                    onTap: r['me'] == true ? null : () => openProfile(context, ref, r['user'] as Json),
                    child: ColoredBox(
                      color: r['me'] == true ? context.pv.raised : Colors.transparent,
                      child: PlayerRow(
                        rank: r['rank'] as int,
                        user: r['user'] as Json,
                        value: '${r['points']} pts',
                        me: r['me'] == true,
                        detail: [tr('${r['exacts']} exacts', '${r['exacts']} exact'), if (r['role'] == 'owner') tr('créateur', 'owner') else if (r['role'] == 'admin') 'co-admin'].join(' · '),
                        trailing: !boss || r['me'] == true || r['role'] == 'owner' || (role == 'admin' && r['role'] == 'admin')
                            ? null
                            : PopupMenuButton<String>(
                                tooltip: tr('Gérer ${userName(r['user'] as Json)}', 'Manage ${userName(r['user'] as Json)}'),
                                onSelected: (v) async {
                                  String? why;
                                  if (v == 'exclude') {
                                    why = await askText(context, tr('Exclure ce membre', 'Remove this member'), label: tr('Motif (conservé)', 'Reason (recorded)'), ok: tr('Exclure', 'Remove'));
                                    if (why == null || !context.mounted) return;
                                  }
                                  await guard(context, () => ref.send('manage_member', {'p_squad': s['id'], 'p_user': (r['user'] as Json)['id'], 'p_action': v, 'p_reason': why}));
                                },
                                itemBuilder: (_) => [if (role == 'owner') PopupMenuItem(value: r['role'] == 'admin' ? 'member' : 'admin', child: Text(r['role'] == 'admin' ? tr('Retirer co-admin', 'Remove co-admin') : tr('Nommer co-admin', 'Make co-admin'))), PopupMenuItem(value: 'exclude', child: Text(tr('Exclure', 'Remove')))],
                              ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(tr('Seuls comptent les matchs joués après ton arrivée. Égalité : scores exacts, puis précision.', 'Only matches after you joined count. Ties: exact scores, then accuracy.'), style: context.text.bodySmall),
      ],
    );
  }
}

class _Calendar extends StatelessWidget {
  const _Calendar(this.s, this.q);
  final Json s;
  final Query q;
  @override
  Widget build(BuildContext context) => PageList(
    children: [
      Read(q, (context, d) {
        final l = fixtures((d as Json)['fixtures']);
        if (l.isEmpty) return EmptyState(Icons.event_outlined, tr('Pas encore de match classé', 'No ranked match yet'), tr('Jusqu’à 5 matchs sont choisis chaque semaine, les mêmes pour tous.', 'Up to 5 matches are chosen each week, the same for everyone.'));
        return Column(
          children: [
            for (final f in l)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: s['role'] == null ? MatchCard(f, odds: false, showDay: true) : ScorePicker(f, teams: true, key: ValueKey(f.id)),
              ),
          ],
        );
      }),
    ],
  );
}

class _Bracket extends StatelessWidget {
  const _Bracket(this.s);
  final Json s;
  @override
  Widget build(BuildContext context) {
    final ties = (s['ties'] as List).cast<Json>(), rounds = <int, List<Json>>{};
    for (final t in ties) {
      (rounds[t['round'] as int] ??= []).add(t);
    }
    if (ties.isEmpty) return PageList(children: [EmptyState(Icons.account_tree_outlined, tr('Tirage au début de la coupe', 'Draw when the cup starts'), tr('Le ${dayMonth(localDate(s['starts_at'] as String))}, avec 4 inscrits au moins.', 'On ${dayMonth(localDate(s['starts_at'] as String))}, with at least 4 players.'))]);
    Widget side(String? n, bool win, bool bye) => Row(
      children: [
        Expanded(child: Text(bye ? tr('Exempté', 'Bye') : n ?? tr('Joueur privé', 'Private player'), style: win ? context.text.titleSmall : context.text.bodyMedium)),
        if (win) Icon(Icons.check, size: 18, color: context.pv.good, semanticLabel: tr('Qualifié', 'Through')),
      ],
    );
    return PageList(
      children: [
        for (final e in rounds.entries) ...[
          SectionTitle(switch (e.value.length) {
            1 => tr('Finale', 'Final'),
            2 => tr('Demi-finales', 'Semi-finals'),
            4 => tr('Quarts de finale', 'Quarter-finals'),
            _ => tr('Tour ${e.key}', 'Round ${e.key}'),
          }),
          for (final t in e.value)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [side(t['a'] as String?, t['winner'] == 'a', false), const Divider(height: 16), side(t['b'] as String?, t['winner'] == 'b', t['b'] == null && t['done'] == true && e.key == 1)]),
              ),
            ),
        ],
      ],
    );
  }
}

class _Chat extends ConsumerStatefulWidget {
  const _Chat(this.id, this.boss);
  final String id;
  final bool boss;
  @override
  ConsumerState<_Chat> createState() => _ChatState();
}

class _ChatState extends ConsumerState<_Chat> {
  final text = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  Future<void> send() async {
    if (text.text.trim().isEmpty || busy) return;
    setState(() => busy = true);
    if (await guard(context, () => ref.send('post_message', {'p_squad': widget.id, 'p_body': text.text.trim()}))) text.clear();
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: PageList(
          children: [
            Read(query('squad_messages', {'p_squad': widget.id}), (context, d) {
              final l = (d as List).cast<Json>().reversed.toList();
              if (l.isEmpty) return EmptyState(Icons.chat_bubble_outline, tr('Lance la discussion', 'Start the conversation'), tr('Reste fair-play : les messages peuvent être signalés.', 'Keep it friendly: messages can be reported.'));
              return Column(children: [for (final m in l) _Bubble(m, widget.boss)]);
            }),
          ],
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 10),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: text,
                maxLength: 500,
                minLines: 1,
                maxLines: 4,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => send(),
                decoration: InputDecoration(hintText: 'Message', counterText: '', isDense: true),
              ),
            ),
            IconButton(onPressed: busy ? null : send, icon: const Icon(Icons.send), tooltip: tr('Envoyer', 'Send')),
          ],
        ),
      ),
    ],
  );
}

class _Bubble extends ConsumerWidget {
  const _Bubble(this.m, this.boss);
  final Json m;
  final bool boss;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = m['me'] == true;
    return Align(
      alignment: me ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 340),
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
        decoration: BoxDecoration(color: me ? context.pv.raised : context.pv.card, borderRadius: BorderRadius.circular(12)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${me ? tr('Moi', 'Me') : m['pseudo']} · ${hour(localDate(m['created_at'] as String))}', style: context.text.bodySmall),
                  Text(m['body'] as String),
                ],
              ),
            ),
            PopupMenuButton<String>(
              iconSize: 18,
              tooltip: tr('Actions sur ce message', 'Message actions'),
              onSelected: (v) => v == 'delete' ? guard(context, () => ref.send('delete_message', {'p_id': m['id']})) : reportDialog(context, ref, 'message', '${m['id']}'),
              itemBuilder: (_) => [if (me || boss) PopupMenuItem(value: 'delete', child: Text(tr('Supprimer', 'Delete'))), if (!me) PopupMenuItem(value: 'report', child: Text(tr('Signaler', 'Report')))],
            ),
          ],
        ),
      ),
    );
  }
}

const _emblems = {
  'shield': Icons.shield,
  'lion': Icons.pets,
  'eagle': Icons.flight,
  'star': Icons.star,
  'crown': Icons.workspace_premium,
  'flame': Icons.local_fire_department,
  'bolt': Icons.bolt,
  'ball': Icons.sports_soccer,
};
const _colors = ['#7955FF', '#C2FF38', '#FF4D6D', '#2EC4B6', '#FFB703', '#3A86FF', '#F72585', '#FFFFFF'];

Color _hex(String? h) => Color(int.parse('FF${(h ?? '#7955FF').substring(1)}', radix: 16));

class ClubEmblem extends StatelessWidget {
  const ClubEmblem(this.s, {super.key, this.size = 40});
  final Json s;
  final double size;
  @override
  Widget build(BuildContext context) {
    final c = _hex(s['color'] as String?);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c.withValues(alpha: .18), shape: BoxShape.circle, border: Border.all(color: c, width: 1.5)),
      child: Icon(_emblems[s['emblem']] ?? Icons.shield, size: size * .58, color: c),
    );
  }
}

class _Club extends ConsumerWidget {
  const _Club(this.s);
  final Json s;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = s['id'] as String, boss = s['role'] == 'owner' || s['role'] == 'admin', t = context.text;
    Future<void> save({String? emblem, String? color, String? policy}) =>
        guard(context, () => ref.send('update_squad_identity', {'p_squad': id, 'p_emblem': emblem, 'p_color': color, 'p_join_policy': policy}));
    return PageList(children: [
      Center(child: ClubEmblem(s, size: 84)),
      const SizedBox(height: 8),
      Text(s['name'] as String, style: t.titleLarge, textAlign: TextAlign.center),
      Text(s['join_policy'] == 'approval' ? tr('Admission sur demande', 'Join on request') : tr('Ouvert à tous', 'Open to all'), style: t.bodySmall, textAlign: TextAlign.center),
      if (boss) ...[
        SectionTitle(tr('Emblème', 'Emblem')),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in _emblems.entries)
            ChoiceChip(label: Icon(e.value, size: 20), selected: s['emblem'] == e.key, onSelected: (_) => save(emblem: e.key), tooltip: e.key),
        ]),
        SectionTitle(tr('Couleur', 'Colour')),
        Wrap(spacing: 10, runSpacing: 10, children: [
          for (final c in _colors)
            Semantics(
              button: true,
              selected: (s['color'] as String?)?.toUpperCase() == c,
              label: c,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: () => save(color: c),
                child: Container(width: 36, height: 36, decoration: BoxDecoration(color: _hex(c), shape: BoxShape.circle, border: Border.all(color: (s['color'] as String?)?.toUpperCase() == c ? context.pv.accent : Colors.transparent, width: 3))),
              ),
            ),
        ]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr('Admission sur demande', 'Join on request')),
          subtitle: Text(tr('Les nouveaux membres d’un club public attendent ta validation.', 'New members of a public club wait for your approval.')),
          value: s['join_policy'] == 'approval',
          onChanged: (v) => save(policy: v ? 'approval' : 'open'),
        ),
        Read(query('squad_requests', {'p_squad': id}), (context, d) {
          final list = (d as List).cast<Json>();
          if (list.isEmpty) return const SizedBox.shrink();
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SectionTitle(tr('Demandes en attente', 'Pending requests')),
            Card(child: Column(children: [
              for (final r in list)
                ListTile(
                  title: Text(userName(r['user'] as Json)),
                  subtitle: Text(ago(localDate(r['at'] as String))),
                  trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                    IconButton(tooltip: tr('Refuser', 'Decline'), icon: const Icon(Icons.close), onPressed: () => guard(context, () => ref.send('decide_join', {'p_squad': id, 'p_user': r['id'], 'p_accept': false}))),
                    IconButton(tooltip: tr('Accepter', 'Accept'), icon: Icon(Icons.check, color: context.pv.good), onPressed: () => guard(context, () => ref.send('decide_join', {'p_squad': id, 'p_user': r['id'], 'p_accept': true}))),
                  ]),
                ),
            ])),
          ]);
        }),
        const SizedBox(height: 8),
        OutlinedButton.icon(onPressed: () => context.push('/create-challenge?squad=$id'), icon: const Icon(Icons.groups_2_outlined), label: Text(tr('Défier un autre club', 'Challenge another club'))),
      ],
      SectionTitle(tr('Palmarès', 'Honours')),
      Read(query('squad_honours', {'p_squad': id}), (context, d) {
        final h = d as Json, battles = (h['battles'] as List).cast<Json>();
        if (battles.isEmpty) return Text(tr('Aucun duel de clubs terminé pour l’instant.', 'No finished club battle yet.'), style: t.bodySmall);
        return Card(child: Column(children: [
          ListTile(leading: Icon(Icons.emoji_events, color: context.pv.gold), title: Text(tr('${h['titles']} victoire${(h['titles'] as int) > 1 ? 's' : ''}', '${h['titles']} win${(h['titles'] as int) > 1 ? 's' : ''}'))),
          for (final b in battles)
            ListTile(
              dense: true,
              title: Text(b['name'] as String),
              trailing: Text(b['draw'] == true ? tr('nul', 'draw') : b['won'] == true ? tr('victoire', 'win') : tr('défaite', 'loss')),
              onTap: () => context.push('/challenge/${b['id']}'),
            ),
        ]));
      }),
    ]);
  }
}
