import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'home.dart';

/// Prochaine échéance de recharge, heure locale. Le serveur verse le lundi 0 h UTC.
String topUpHint(Json? me) {
  final now = DateTime.now().toUtc();
  var monday = DateTime.utc(now.year, now.month, now.day - (now.weekday - DateTime.monday));
  if (!now.isBefore(monday)) monday = monday.add(const Duration(days: 7));
  final created = DateTime.tryParse('${me?['created_at']}')?.toUtc();
  final week = monday.subtract(const Duration(days: 7));
  final when = '${dayMonth(monday.toLocal())} ${hour(monday.toLocal())}';
  if ((me?['balance'] as int? ?? 0) >= 20000) {
    return tr('Pas de recharge tant que le solde est à 20 000 VC ou plus. Prochaine échéance : $when.', 'No top-up while the balance is 20,000 VC or more. Next date: $when.');
  }
  if (created != null && !created.isBefore(week)) {
    return tr('Compte créé cette semaine : première recharge le $when, 1 000 VC, sans dépasser 20 000. Rien n’est versé les autres jours.', 'Account created this week: first top-up on $when, 1,000 VC, capped at 20,000. Nothing is paid on the other days.');
  }
  return tr('Recharge de 1 000 VC le $when, sans dépasser 20 000. Rien n’est versé les autres jours. Un solde entre 19 001 et 19 999 reçoit seulement ce qui manque.', 'Top-up of 1,000 VC on $when, capped at 20,000. Nothing is paid on the other days. A balance between 19,001 and 19,999 only receives what is missing.');
}

class HistoryPage extends ConsumerWidget {
  const HistoryPage({super.key, this.tab = 0});
  final int tab;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(profileProvider);
    return DefaultTabController(length: 3, initialIndex: tab.clamp(0, 2), child: Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 8, 12, 0), child: Row(children: [Expanded(child: Semantics(header: true, child: Text(tr('Historique', 'History'), style: context.text.headlineMedium))), const Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: WalletChip())), const MobileAccountActions()])),
      TabBar(tabs: [Tab(text: tr('En cours', 'Open')), Tab(text: tr('Terminés', 'Settled')), Tab(text: tr('Portefeuille', 'Wallet'))]),
      Expanded(child: TabBarView(children: [
        _Paged('my_tickets', {'p_open': true}, (t) => TicketCard(t), cursor: 'created_at',
          empty: EmptyState(Icons.receipt_long_outlined, tr('Aucun pronostic en cours', 'No open picks'), tr('Choisis un match et tente ta chance, sans argent réel.', 'Pick a match and have a go, no real money.'), action: tr('Voir les matchs', 'See matches'), onAction: () => context.go('/matches')),
          footer: isDemo ? AsyncButton(tr('Simuler les résultats', 'Simulate results'), () => ref.send('demo_settle'), outlined: true, icon: Icons.fast_forward) : null),
        _Paged('my_tickets', {'p_open': false}, (t) => TicketCard(t), cursor: 'created_at',
          empty: EmptyState(Icons.history, tr('Rien de terminé', 'Nothing settled'), tr('Tes résultats s’afficheront ici après les matchs.', 'Your results will show here after the matches.'))),
        _Paged('my_ledger', const {}, (l) => _Move(l), cursor: 'id',
          header: Card(child: Padding(padding: const EdgeInsets.all(16), child: Row(children: [const Coin(size: 44), const SizedBox(width: 14), Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(vc(me?['balance'] as int? ?? 0), style: context.text.headlineMedium!.copyWith(fontFeatures: tabular)),
            Text(topUpHint(me), style: context.text.bodySmall)]))]))),
          empty: EmptyState(Icons.account_balance_wallet_outlined, tr('Aucun mouvement', 'No activity'), '')),
      ])),
    ]));
  }
}

/// Première page réactive, pages suivantes à la demande.
class _Paged extends ConsumerStatefulWidget {
  const _Paged(this.fn, this.args, this.item, {required this.cursor, required this.empty, this.header, this.footer});
  final String fn, cursor;
  final Json args;
  final Widget Function(Json) item;
  final Widget empty;
  final Widget? header, footer;
  @override
  ConsumerState<_Paged> createState() => _PagedState();
}

class _PagedState extends ConsumerState<_Paged> {
  final more = <Json>[];
  bool end = false;

  @override
  Widget build(BuildContext context) => PageList(children: [
    if (widget.header != null) ...[widget.header!, const SizedBox(height: 12)],
    Read(query(widget.fn, widget.args), (context, d) {
      final first = (d as List).cast<Json>(), ids = {for (final x in first) x['id']};
      final all = [...first, ...more.where((x) => !ids.contains(x['id']))];
      if (all.isEmpty) return widget.empty;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final x in all) widget.item(x), ?widget.footer,
        if (!end && first.length >= 30) AsyncButton(tr('Afficher la suite', 'Show more'), () async {
          final next = (await ref.read(backendProvider).rpc(widget.fn, {...widget.args, 'p_before': all.last[widget.cursor]}) as List).cast<Json>();
          if (mounted) setState(() { more.addAll(next); end = next.isEmpty; });
        }, outlined: true),
      ]);
    }),
  ]);
}

(IconData, String, Color) ticketStatus(BuildContext c, String s) => switch (s) {
  'won' => (Icons.check_circle, tr('Réussi', 'Correct'), c.pv.good),
  'lost' => (Icons.cancel_outlined, tr('Non réussi', 'Missed'), c.pv.bad),
  'void' => (Icons.undo, tr('Annulé', 'Void'), c.pv.muted),
  _ => (Icons.schedule, tr('En attente', 'Pending'), c.pv.gold),
};

/// Un combiné avec une seule erreur rend une partie des jetons : ce n'est ni gagné ni tout à fait perdu.
bool almost(Json t) => t['status'] == 'lost' && ((t['payout'] as int?) ?? 0) > 0;

class TicketCard extends StatelessWidget {
  const TicketCard(this.t, {super.key});
  final Json t;
  @override
  Widget build(BuildContext context) {
    final x = context.text, sels = (t['selections'] as List).cast<Json>(), stake = t['stake'] as int, pending = t['status'] == 'pending';
    final (icon, label, color) = almost(t) ? (Icons.shield_outlined, tr('Presque réussi', 'So close'), context.pv.gold) : ticketStatus(context, t['status'] as String);
    final rescue = t['rescue'] as int? ?? 0, missed = sels.where((s) => s['status'] == 'lost').length;
    return Card(margin: const EdgeInsets.only(bottom: 12), child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [Icon(icon, size: 18, color: color), const SizedBox(width: 6), Expanded(child: Text('$label${t['corrected'] == true ? tr(', corrigé', ', corrected') : ''}', style: x.labelMedium!.copyWith(color: color))),
        Text(dateTime(localDate(t['created_at'] as String)), style: x.bodySmall)]),
      for (final s in sels) Semantics(button: true, child: InkWell(onTap: () => context.push('/match/${s['fixture']}'), child: Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Row(children: [
        if (sels.length > 1) ...[Icon(ticketStatus(context, s['status'] as String).$1, size: 16, color: ticketStatus(context, s['status'] as String).$3, semanticLabel: ticketStatus(context, s['status'] as String).$2), const SizedBox(width: 8)],
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${marketName(s['key'] as String)} : ${selectionName(s['key'] as String, s['home'] as String, s['away'] as String)}', style: x.titleSmall),
          Text('${s['home']} – ${s['away']}${s['home_score'] != null ? ' (${s['home_score']} – ${s['away_score']})' : ', ${dateTime(localDate(s['kickoff'] as String))}'}', style: x.bodySmall)])),
        Text(factor(s['factor'] as num), style: x.labelMedium!.copyWith(fontFeatures: tabular)),
      ])))),
      const Divider(height: 16),
      Row(children: [
        Expanded(child: Wrap(alignment: WrapAlignment.spaceBetween, spacing: 12, runSpacing: 4, children: [
        Text(tr('${vc(stake)} engagés', '${vc(stake)} played'), style: x.bodyMedium),
        if (pending && missed > 0) Text(missed == 1 && rescue > 0 ? tr('Une erreur déjà : ${vc(rescue)} rendus si le reste passe', 'One miss already: ${vc(rescue)} returned if the rest is right') : tr('Déjà perdu', 'Already lost'), style: x.titleSmall)
        else if (pending) Text(tr('Retour potentiel ${vc(t['potential'] as num)}', 'Potential return ${vc(t['potential'] as num)}'), style: x.titleSmall)
        else if (t['status'] == 'void') Text(tr('${vc(stake)} rendus', '${vc(stake)} returned'), style: x.titleSmall)
        else if (almost(t)) Text(tr('Une seule erreur : ${vc(t['payout'] as int)} rendus', 'One miss: ${vc(t['payout'] as int)} returned'), style: x.titleSmall!.copyWith(color: color))
        else Text(signedVc((t['payout'] as int) - stake), style: x.titleSmall!.copyWith(color: color)),
        if (pending && rescue > 0 && missed == 0) Text(tr('Si une seule erreur : ${vc(rescue)} rendus', 'If only one miss: ${vc(rescue)} returned'), style: x.bodySmall),
        ])),
        if (t['status'] == 'won') IconButton(icon: const Icon(Icons.share_outlined, size: 20), tooltip: tr('Partager', 'Share'), onPressed: () => SharePlus.instance.share(ShareParams(
            // Ni solde ni montant dans le texte partagé.
            text: tr('Pronostic réussi sur PredVibe : ${sels.map((s) => '${s['home']} – ${s['away']}').join(', ')}. Jeu gratuit, 18+.', 'Correct pick on PredVibe: ${sels.map((s) => '${s['home']} – ${s['away']}').join(', ')}. Free game, 18+.')))),
      ]),
    ])));
  }
}

class _Move extends StatelessWidget {
  const _Move(this.l);
  final Json l;
  @override
  Widget build(BuildContext context) {
    final d = l['delta'] as int;
    return Container(decoration: BoxDecoration(border: Border(bottom: BorderSide(color: context.pv.line))), padding: const EdgeInsets.symmetric(vertical: 12), child: Row(children: [
      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(ledgerName(l['kind'] as String), style: context.text.titleSmall), Text(dateTime(localDate(l['created_at'] as String)), style: context.text.bodySmall)])),
      Text(signedVc(d), style: context.text.titleSmall!.copyWith(fontFeatures: tabular, color: d > 0 ? context.pv.good : null)),
    ]));
  }
}
