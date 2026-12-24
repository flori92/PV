import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/install.dart' as install;
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/trophy.dart';
import '../core/widgets.dart';
import 'home.dart';
import 'settings.dart';
import 'team_alerts.dart';
import 'squads.dart';

class ProfilePage extends ConsumerWidget {
  const ProfilePage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(profileProvider), t = context.text;
    if (me == null) return const Padding(padding: EdgeInsets.all(16), child: Skeleton());
    final xp = me['xp'] as int, next = me['next_grade'] as Json?, trophies = (me['trophies'] as List).cast<String>();
    Widget stat(String v, String l) => Expanded(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          child: Column(
            children: [
              FittedBox(
                child: Text(v, style: t.titleLarge!.copyWith(fontFeatures: tabular)),
              ),
              const SizedBox(height: 2),
              Text(l, style: t.bodySmall, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
    return PageList(
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(header: true, child: Text(tr('Profil', 'Profile'), style: t.headlineMedium)),
            ),
            IconButton(tooltip: tr('Réglages', 'Settings'), icon: const Icon(Icons.settings_outlined), onPressed: () => context.push('/settings')),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            IconButton(padding: EdgeInsets.zero, constraints: const BoxConstraints.tightFor(width:72,height:72), tooltip: tr('Modifier ma photo ou mon avatar', 'Change my photo or avatar'),
              onPressed: () => context.push('/cosmetics'), icon: Stack(children: [
                MyAvatar(me,size:72),
                Positioned(bottom:0,right:0,child:CircleAvatar(radius:12,backgroundColor:context.pv.accent,
                  child:Icon(Icons.edit,size:14,color:Theme.of(context).colorScheme.onPrimary))),
              ])),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(me['pseudo'] as String, style: t.headlineSmall, overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 10,
                    children: [
                      RankBadge(me['grade'] as String),
                      Text(tr('Niveau ${me['level']}', 'Level ${me['level']}'), style: t.labelMedium),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: xp % 250 / 250, minHeight: 8, semanticsLabel: tr('Progression du niveau', 'Level progress')),
        ),
        const SizedBox(height: 6),
        Text(tr('${num0(xp % 250)} XP sur 250 avant le niveau ${(me['level'] as int) + 1}${next == null ? '' : '. Grade ${next['name']} à ${num0(next['xp'] as int)} XP'}', '${num0(xp % 250)} of 250 XP to level ${(me['level'] as int) + 1}${next == null ? '' : '. ${next['name']} grade at ${num0(next['xp'] as int)} XP'}'), style: t.bodySmall),
        const SizedBox(height: 16),
        Row(children: [stat(percent(me['picks_hit'] as int, me['picks_played'] as int), tr('Précision', 'Accuracy')), const SizedBox(width: 10), stat(num0(me['picks_played'] as int), tr('Scores joués', 'Scores played')), const SizedBox(width: 10), stat(num0(me['balance'] as int), 'VC')]),
        SectionTitle(tr('Trophées', 'Trophies')),
        TrophyGrid(trophies),
        const SizedBox(height: 16),
        Card(
          child: Column(
            children: [
              for (final (icon, label, path) in [(Icons.badge_outlined, tr('Carte joueur partageable', 'Shareable player card'), '/player-card'), (Icons.auto_awesome, tr('Boutique · avatars et cadres', 'Shop · avatars & frames'), '/cosmetics'), (Icons.auto_awesome_outlined, 'VibeWrapped', '/wrapped'), (Icons.star_outline, tr('Mes équipes', 'My teams'), '/teams'), (Icons.trending_up, tr('Tendances VibeRank', 'VibeRank trends'), '/trends'), (Icons.shield_outlined, tr('Ma division', 'My division'), '/division'), (Icons.emoji_events_outlined, 'Hall of Fame', '/hall-of-fame'), (Icons.auto_awesome, 'VibeAI', '/vibe-ai'), (Icons.leaderboard_outlined, tr('Classement VibeRank', 'VibeRank table'), '/rank'), (Icons.insights_outlined, tr('Mes statistiques', 'My statistics'), '/stats'), (Icons.group_outlined, tr('Mes amis', 'My friends'), '/friends'), (Icons.settings_outlined, tr('Réglages', 'Settings'), '/settings'), (Icons.help_outline, tr('Règles et aide', 'Rules and help'), '/legal/rules')]) ListTile(leading: Icon(icon), title: Text(label), trailing: const Icon(Icons.chevron_right), onTap: () => context.push(path)),
              if (install.installable) ListTile(leading: const Icon(Icons.install_mobile), title: Text(tr('Installer l’app sur l’écran d’accueil', 'Install the app on your home screen')), trailing: const Icon(Icons.chevron_right), onTap: () => installApp(context)),
            ],
          ),
        ),
      ],
    );
  }
}

class StatsPage extends ConsumerStatefulWidget {
  const StatsPage({super.key});
  @override
  ConsumerState<StatsPage> createState() => _StatsPageState();
}

class _StatsPageState extends ConsumerState<StatsPage> {
  int days = 30;
  @override
  Widget build(BuildContext context) {
    final t = context.text;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Mes statistiques', 'My statistics'))),
      body: SafeArea(
        child: PageList(
          children: [
            SegmentedButton(
              showSelectedIcon: false,
              segments: [
                for (final d in const [7, 30, 90, 365]) ButtonSegment(value: d, label: Text(d == 365 ? tr('1 an', '1 year') : tr('$d jours', '$d days'))),
              ],
              selected: {days},
              onSelectionChanged: (v) => setState(() => days = v.first),
            ),
            const SizedBox(height: 8),
            Read(query('my_stats', {'p_days': days}), (context, d) {
              final s = d as Json, p = s['picks'] as Json, k = s['tickets'] as Json, bal = (s['balance'] as List).cast<Json>(), staked = k['staked'] as int, net = (k['returned'] as int) - staked;
              Widget line(String a, String b, [String? help]) => ListTile(
                title: Text(a),
                subtitle: help == null ? null : Text(help),
                trailing: Text(b, style: t.titleSmall!.copyWith(fontFeatures: tabular)),
              );
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SectionTitle(tr('Scores classés', 'Ranked scores')),
                  Card(child: Column(children: [line(tr('Précision 1N2', 'Result accuracy'), percent(p['hits'] as int, p['played'] as int), tr('${p['hits']} bons résultats sur ${p['played']} matchs résolus', '${p['hits']} right out of ${p['played']} settled matches')), line(tr('Scores exacts', 'Exact scores'), percent(p['exacts'] as int, p['played'] as int), '${p['exacts']} / ${p['played']}'), line('Points', '${p['points']}')])),
                  SectionTitle(tr('Jetons', 'Tokens')),
                  Card(child: Column(children: [line(tr('Performance', 'Performance'), staked == 0 ? '–' : '${net > 0 ? '+' : ''}${(100 * net / staked).toStringAsFixed(1).replaceAll('.', tr(',', '.'))}${tr(' ', '')}%', tr('(Retours − jetons engagés) / jetons engagés, hors tickets annulés et crédits gratuits', '(Returns − tokens played) / tokens played, excluding void tickets and free credits')), line(tr('Tickets réussis', 'Correct tickets'), '${k['won']} / ${k['settled']}')])),
                  SectionTitle(tr('Évolution du solde', 'Balance over time')),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: bal.isEmpty
                          ? Text(tr('Pas de mouvement sur la période.', 'No activity in this period.'))
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(vc(bal.last['balance'] as int), style: t.titleLarge),
                                const SizedBox(height: 12),
                                LineChart([for (final b in bal) b['balance'] as int], label: tr('Solde de ${vc(bal.first['balance'] as int)} à ${vc(bal.last['balance'] as int)}', 'Balance from ${vc(bal.first['balance'] as int)} to ${vc(bal.last['balance'] as int)}')),
                                const SizedBox(height: 8),
                                Text('${dayMonth(DateTime.parse(bal.first['day'] as String))} – ${dayMonth(DateTime.parse(bal.last['day'] as String))} · min ${num0(bal.map((b) => b['balance'] as int).reduce((a, b) => a < b ? a : b))} · max ${num0(bal.map((b) => b['balance'] as int).reduce((a, b) => a > b ? a : b))}', style: t.bodySmall),
                              ],
                            ),
                    ),
                  ),
                  if ((s['sports'] as List? ?? const []).isNotEmpty) ...[
                    SectionTitle(tr('Choix de tes tickets, par sport', 'Ticket selections by sport')),
                    Card(child: Column(children: [for (final m in (s['sports'] as List).cast<Json>()) line(m[appLang] as String, percent(m['won'] as int, m['played'] as int), '${m['won']} / ${m['played']}')])),
                  ],
                  SectionTitle(tr('Choix de tes tickets, par marché', 'Ticket selections by market')),
                  if ((s['markets'] as List).isEmpty) Text(tr('Aucun ticket résolu sur la période.', 'No settled ticket in this period.'), style: t.bodySmall) else Card(child: Column(children: [for (final m in (s['markets'] as List).cast<Json>()) line(marketName('${m['market']}:'), percent(m['won'] as int, m['played'] as int), '${m['won']} / ${m['played']}')])),
                  const SizedBox(height: 10),
                  Text(tr('Toi seul vois cette page.', 'Only you can see this page.'), style: t.bodySmall),
                ],
              );
            }),
          ],
        ),
      ),
    );
  }
}

class FriendsPage extends ConsumerWidget {
  const FriendsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(
      title: Text(tr('Mes amis', 'My friends')),
      actions: [IconButton(tooltip: tr('Ajouter un ami', 'Add a friend'), icon: const Icon(Icons.person_add_alt_1_outlined), onPressed: () => _add(context, ref))],
    ),
    body: SafeArea(
      child: PageList(
        children: [
          Read(query('social'), (context, d) {
            final s = d as Json;
            List<Json> l(String k) => (s[k] as List).cast<Json>();
            Widget row(Json u, List<Widget> actions) => ListTile(
              leading: Avatar(u['pseudo'] as String?, cosmetic: u['cosmetic'] as String?),
              title: Text(userName(u)),
              subtitle: u['grade'] == null ? null : Text('${u['grade']} · ${tr('niveau', 'level')} ${u['level']}'),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: actions),
            );
            Widget act(IconData i, String tip, String fn, Json a) => IconButton(icon: Icon(i), tooltip: tip, onPressed: () => guard(context, () => ref.send(fn, a)));
            if (['friends', 'received', 'sent', 'blocked'].every((k) => l(k).isEmpty)) return EmptyState(Icons.group_add_outlined, tr('Ajoute tes amis', 'Add your friends'), tr('Il faut leur pseudo exact. PredVibe ne lit jamais ton carnet d’adresses.', 'You need their exact username. PredVibe never reads your contacts.'), action: tr('Ajouter un ami', 'Add a friend'), onAction: () => _add(context, ref));
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (l('received').isNotEmpty) ...[
                  SectionTitle(tr('Demandes reçues', 'Requests')),
                  Card(
                    child: Column(
                      children: [
                        for (final u in l('received'))
                          row(u, [
                            act(Icons.close, tr('Refuser', 'Decline'), 'respond_friend', {'p_user': u['id'], 'p_accept': false}),
                            act(Icons.check, tr('Accepter', 'Accept'), 'respond_friend', {'p_user': u['id'], 'p_accept': true}),
                          ]),
                      ],
                    ),
                  ),
                ],
                if (l('friends').isNotEmpty) ...[
                  SectionTitle(tr('Amis', 'Friends')),
                  Card(
                    child: Column(
                      children: [
                        for (final u in l('friends'))
                          row(u, [
                            PopupMenuButton<String>(
                              tooltip: tr('Gérer', 'Manage'),
                              onSelected: (v) => v == 'report' ? reportDialog(context, ref, 'user', u['id'] as String) : guard(context, () => ref.send(v, {'p_user': u['id']})),
                              itemBuilder: (_) => [PopupMenuItem(value: 'remove_friend', child: Text(tr('Retirer', 'Remove'))), PopupMenuItem(value: 'block_user', child: Text(tr('Bloquer', 'Block'))), PopupMenuItem(value: 'report', child: Text(tr('Signaler', 'Report')))],
                            ),
                          ]),
                      ],
                    ),
                  ),
                ],
                if (l('sent').isNotEmpty) ...[
                  SectionTitle(tr('Demandes envoyées', 'Sent')),
                  Card(
                    child: Column(
                      children: [
                        for (final u in l('sent'))
                          row(u, [
                            act(Icons.close, tr('Annuler', 'Cancel'), 'remove_friend', {'p_user': u['id']}),
                          ]),
                      ],
                    ),
                  ),
                ],
                if (l('blocked').isNotEmpty) ...[
                  SectionTitle(tr('Joueurs bloqués', 'Blocked players')),
                  Card(
                    child: Column(
                      children: [
                        for (final u in l('blocked'))
                          row(u, [
                            TextButton(onPressed: () => guard(context, () => ref.send('block_user', {'p_user': u['id'], 'p_block': false})), child: Text(tr('Débloquer', 'Unblock'))),
                          ]),
                      ],
                    ),
                  ),
                ],
              ],
            );
          }),
        ],
      ),
    ),
  );

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final p = await askText(context, tr('Ajouter un ami', 'Add a friend'), label: tr('Pseudo exact', 'Exact username'), ok: tr('Envoyer', 'Send'), max: 20);
    if (p != null && context.mounted && await guard(context, () => ref.send('request_friend', {'p_pseudo': p})) && context.mounted) toast(context, tr('Demande envoyée.', 'Request sent.'));
  }
}

class NotificationsPage extends ConsumerWidget {
  const NotificationsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(readProvider(query('my_notifications')), (_, next) {
      if (!next.isLoading && next.hasValue && !next.requireValue.offline) {
        ref.invalidate(readProvider(query('me')));
      }
    });
    return Scaffold(
      appBar: AppBar(title: const Text('Notifications')),
      body: SafeArea(
        child: PageList(
          children: [
            const DevicePush(),
            Read(query('my_notifications'), (context, d) {
              if ((d as List).isEmpty) return EmptyState(Icons.notifications_none, tr('Rien de neuf', 'Nothing new'), tr('Invitations, résultats et classements arriveront ici.', 'Invitations, results and tables will show here.'));
              return Card(child: Column(children: [for (final n in d.cast<Json>()) _tile(context, ref, n)]));
            }),
          ],
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, WidgetRef ref, Json n) {
    final p = n['payload'] as Json;
    final (IconData icon, String text, VoidCallback? tap) = switch (n['kind']) {
      'invite' => (Icons.sports_kabaddi, tr('${p['from']} te défie en duel', '${p['from']} challenged you to a duel'), () => joinWithCode(context, ref, p['code'] as String)),
      'friend' => (Icons.person_add_alt, tr('${p['pseudo']} veut t’ajouter en ami', '${p['pseudo']} wants to be friends'), () => context.push('/friends')),
      'lineups' || 'started' || 'halftime' || 'score' || 'final' || 'postponed' || 'cancelled' || 'incident' => (
        n['kind']=='lineups'?Icons.groups_outlined:Icons.sensors,
        matchAlert(n['kind'] as String,p),
        () => context.push('/match/${p['fixture']}?live=1')),
      'journal' => (Icons.newspaper_outlined, tr('${p['title']} · ${p['lead']} · ${p['stories']} articles et ${p['briefs']} brèves', '${p['title']} · ${p['lead']} · ${p['stories']} stories and ${p['briefs']} briefs'), () => context.push('/journal/${p['slug']}')),
      'kickoff' => (Icons.notifications_active_outlined, tr('${p['home']} – ${p['away']} commence dans moins d’une heure', '${p['home']} – ${p['away']} starts within an hour'), () => context.push('/match/${p['fixture']}')),
      'challenge' => (Icons.emoji_events_outlined, p['won'] == true ? tr('Tu remportes le défi ${p['name']} !', 'You won the ${p['name']} challenge!') : tr('Le défi ${p['name']} est terminé', 'The ${p['name']} challenge has ended'), () => context.push('/challenge/${p['id']}')),
      'join_request' => (Icons.how_to_reg_outlined, tr('Nouvelle demande pour rejoindre ${p['squad']}', 'New request to join ${p['squad']}'), () => context.push('/squad/${p['id']}')),
      'join_decision' => (Icons.groups_outlined, p['accepted'] == true ? tr('Bienvenue dans ${p['squad']}', 'Welcome to ${p['squad']}') : tr('Ta demande pour ${p['squad']} n’a pas été retenue', 'Your request to join ${p['squad']} was declined'), p['accepted'] == true ? () => context.push('/squad/${p['id']}') : null),
      'trophy' => (Icons.emoji_events, tr('Trophée obtenu : ${trophyName(p['code'] as String)}', 'Trophy earned: ${trophyName(p['code'] as String)}'), null),
      'result' => (
        Icons.receipt_long,
        p['corrected'] == true
            ? tr('Un résultat a été corrigé, ton ticket est à jour', 'A result was corrected, your ticket is up to date')
            : p['status'] == 'void'
            ? tr('Match annulé : ${vc(p['payout'] as int)} rendus', 'Match void: ${vc(p['payout'] as int)} returned')
            : p['status'] == 'lost'
            ? tr('Combiné presque réussi : ${vc(p['payout'] as int)} rendus', 'Combo so close: ${vc(p['payout'] as int)} returned')
            : tr('Pronostic réussi : ${vc(p['payout'] as int)} crédités', 'Correct pick: ${vc(p['payout'] as int)} credited'),
        () => context.go('/history?tab=1'),
      ),
      'weekly' => (Icons.leaderboard, p['name'] != null ? tr('${p['name']} : tu termines ${ordinal(p['rank'] as int)}', '${p['name']}: you finished ${ordinal(p['rank'] as int)}') : tr('Bilan : ${ordinal(p['rank'] as int)} avec ${p['points']} points', 'Summary: ${ordinal(p['rank'] as int)} with ${p['points']} points'), () => context.push(p['squad'] != null ? '/squad/${p['squad']}' : '/rank')),
      _ => (
        Icons.info_outline,
        p['closed'] != null
            ? tr('La ligue ${p['closed']} a été fermée. Motif : ${p['reason']}', 'The ${p['closed']} league was closed. Reason: ${p['reason']}')
            : p['pseudo'] != null
            ? tr('Ton pseudo est devenu ${p['pseudo']}. Motif : ${p['reason']}', 'Your username is now ${p['pseudo']}. Reason: ${p['reason']}')
            : p['excluded'] != null
            ? tr('Tu as été retiré de ${p['excluded']}. Motif : ${p['reason']}', 'You were removed from ${p['excluded']}. Reason: ${p['reason']}')
            : tr('Ajustement de ton solde : ${signedVc(p['adjustment'] as int? ?? 0)}', 'Balance adjustment: ${signedVc(p['adjustment'] as int? ?? 0)}'),
        null,
      ),
    };
    return ListTile(
      leading: n['kind'] == 'trophy' ? TrophyIcon(p['code'] as String, size: 36) : Icon(icon, color: n['read_at'] == null ? context.pv.accent : null),
      title: Text(text),
      subtitle: Text(ago(localDate(n['created_at'] as String))),
      onTap: tap,
    );
  }
}
