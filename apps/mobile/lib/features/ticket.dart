import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import '../core/media.dart';
import 'history.dart';

/// Barre persistante : le brouillon suit le joueur d'un écran à l'autre.
class SlipBar extends ConsumerWidget {
  const SlipBar({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(slipProvider);
    if (s.picks.isEmpty) return const SizedBox();
    final cs = Theme.of(context).colorScheme;
    return Padding(padding: const EdgeInsets.fromLTRB(12, 6, 12, 8), child: Semantics(button: true, child: Material(color: cs.primary, borderRadius: BorderRadius.circular(12), child: InkWell(
      borderRadius: BorderRadius.circular(12), onTap: () => showTicket(context),
      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14), child: Row(children: [
        Icon(Icons.receipt_long, color: cs.onPrimary, size: 20), const SizedBox(width: 10),
        Expanded(child: Text(tr('Voir mon ticket (${s.picks.length})', 'View my ticket (${s.picks.length})'), style: context.text.labelLarge!.copyWith(color: cs.onPrimary))),
        Text(factor(s.factor), style: context.text.labelLarge!.copyWith(color: cs.onPrimary, fontFeatures: tabular)),
      ])),
    ))));
  }
}

/// Lien d'aide : la question revient souvent, et la réponse tient en un exemple.
class MultiplierHelp extends StatelessWidget {
  const MultiplierHelp({super.key});
  @override
  Widget build(BuildContext context) => TextButton.icon(
    icon: const Icon(Icons.help_outline, size: 18),
    label: Text(tr('C’est quoi un multiplicateur ?', 'What is a multiplier?')),
    onPressed: () => showDialog<void>(context: context, builder: (c) => AlertDialog(
      title: Text(tr('Le multiplicateur', 'The multiplier')),
      content: SingleChildScrollView(child: Text(tr(
        'Si ton pronostic est bon, tes jetons sont multipliés par ce nombre. Plus le résultat est difficile à deviner, plus il est grand.\n\n'
        'Exemple : 100 VC à ×1,56 rendent 156 VC si tu as raison, 0 sinon.\n\n'
        'Dans un combiné, les multiplicateurs se multiplient entre eux : ×1,50 et ×2,00 donnent ×3,00. Il faut tout réussir.\n\n'
        'Une seule erreur ? Une partie de tes jetons revient : 50 % sur 5 matchs, 40 % sur 4, 25 % sur 3.',
        'If your pick is right, your tokens are multiplied by this number. The harder the result is to guess, the bigger it is.\n\n'
        'Example: 100 VC at ×1.56 returns 156 VC if you are right, 0 if not.\n\n'
        'In a combo, multipliers are multiplied together: ×1.50 and ×2.00 make ×3.00. Every pick must be right.\n\n'
        'Only one miss? Part of your tokens comes back: 50% on 5 matches, 40% on 4, 25% on 3.'))),
      actions: [FilledButton(onPressed: () => Navigator.pop(c), child: Text(tr('Compris', 'Got it')))],
    )),
  );
}

Future<void> showTicket(BuildContext context) => showModalBottomSheet<void>(context: context, isScrollControlled: true, useSafeArea: true, constraints: const BoxConstraints(maxWidth: 640), builder: (_) => const _TicketSheet());

class _TicketSheet extends ConsumerStatefulWidget {
  const _TicketSheet();
  @override
  ConsumerState<_TicketSheet> createState() => _TicketSheetState();
}

class _TicketSheetState extends ConsumerState<_TicketSheet> {
  Json? receipt;
  ApiError? error;
  String mode = 'combo';

  Future<void> send() async {
    final s = ref.read(slipProvider), slip = ref.read(slipProvider.notifier);
    final kind = s.picks.length == 1 ? 'single' : s.picks.length > SlipNotifier.maxCombo ? 'multiple' : mode;
    setState(() => error = null);
    try {
      final r = await ref.send('place_slip', {'p_mode': kind, 'p_stake': s.stake, 'p_idempotency_key': s.key,
        'p_selections': [for (final p in s.picks) {'fixture': p.fixture, 'key': p.key, 'odds_id': p.oddsId}]}) as Json;
      slip.clearIfUnchanged(s);
      if (mounted) setState(() => receipt = r);
    } on ApiError catch (e) {
      // Le brouillon reste en place ; on ne prétend jamais que le ticket est enregistré.
      if (mounted) setState(() => error = e);
      if (mounted && (e.code == 'COEFFICIENT_CHANGED' || e.code == 'MARKET_CLOSED')) await guard(context, slip.refresh);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = context.text, s = ref.watch(slipProvider), me = ref.watch(profileProvider), balance = me?['balance'] as int? ?? 0;
    final pad = EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom);
    if (receipt != null) {
      return SingleChildScrollView(padding: pad, child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.check_circle, size: 52, color: context.pv.good), const SizedBox(height: 10),
        Semantics(liveRegion: true, child: Text(tr('Pronostic enregistré', 'Pick saved'), style: t.headlineSmall)), const SizedBox(height: 6),
        Text(tr('${vc(receipt!['stake'] as int)} engagés. Retour potentiel : ${vc(receipt!['potential'] as num)}.', '${vc(receipt!['stake'] as int)} played. Potential return: ${vc(receipt!['potential'] as num)}.'), textAlign: TextAlign.center, style: t.bodyLarge),
        const SizedBox(height: 4), Text(receipt!['mode'] == 'multiple'
            ? tr('${(receipt!['tickets'] as List).length} tickets simples. Chacun se règle à part.', '${(receipt!['tickets'] as List).length} single tickets. Each one settles on its own.')
            : tr('Reçu ${((receipt!['tickets'] as List).first as Json)['id'].toString().substring(0, 8)}', 'Receipt ${((receipt!['tickets'] as List).first as Json)['id'].toString().substring(0, 8)}'), style: t.bodySmall), const SizedBox(height: 20),
        SizedBox(width: double.infinity, child: FilledButton(onPressed: () => Navigator.pop(context), child: Text(tr('Terminé', 'Done')))),
        TextButton(onPressed: () { final r = GoRouter.of(context); Navigator.pop(context); r.go('/history'); }, child: Text(tr('Voir l’historique', 'See history'))),
      ]));
    }
    if (s.picks.isEmpty) {
      return Padding(padding: pad, child: EmptyState(Icons.receipt_long_outlined, tr('Ticket vide', 'Empty ticket'), error?.toString() ?? tr('Touche un multiplicateur pour commencer.', 'Tap a multiplier to begin.')));
    }
    final kind = s.picks.length == 1 ? 'single' : s.picks.length > SlipNotifier.maxCombo ? 'multiple' : mode;
    final total = kind == 'multiple' ? s.stake * s.picks.length : s.stake;
    final potential = kind == 'multiple' ? s.picks.fold<int>(0, (n, p) => n + payoutFor(s.stake, [p.factor])) : s.payout;
    final over = kind == 'combo' && s.factor > 20, left = (me?['daily_limit'] as int? ?? 2000) - (me?['staked_today'] as int? ?? 0);
    final cached = ref.watch(meProvider).value?.offline == true;
    final paused = DateTime.tryParse('${me?['paused_until']}')?.isAfter(DateTime.now()) ?? false;
    final why = cached ? const ApiError('OFFLINE') : paused ? const ApiError('PAUSED') : over ? const ApiError('LIMIT_REACHED', 'factor') : balance < total ? const ApiError('INSUFFICIENT_COINS') : left < total ? const ApiError('LIMIT_REACHED') : null;
    Widget line(String k, String v, {bool strong = false}) => Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(children: [Expanded(child: Text(k, style: t.bodyMedium!.copyWith(color: context.pv.muted))), Text(v, style: (strong ? t.titleLarge : t.titleSmall)!.copyWith(fontFeatures: tabular))]));
    return SingleChildScrollView(padding: pad, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Semantics(header: true, child: Text(kind == 'single' ? tr('Pronostic simple', 'Single pick') : kind == 'multiple' ? tr('${s.picks.length} pronostics simples', '${s.picks.length} single picks') : tr('Combiné de ${s.picks.length} matchs', '${s.picks.length}-match combo'), style: t.headlineSmall)), const SizedBox(height: 8),
      if (s.picks.length > 1) Padding(padding: const EdgeInsets.only(bottom: 8), child: SegmentedButton<String>(showSelectedIcon: false, segments: [
        ButtonSegment(value: 'multiple', label: Text(tr('Simples', 'Singles'))),
        ButtonSegment(value: 'combo', enabled: s.picks.length <= SlipNotifier.maxCombo, label: Text(tr('Combiné', 'Combo'))),
      ], selected: {kind}, onSelectionChanged: (v) => setState(() => mode = v.first))),
      if (kind == 'multiple') Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(tr('Un ticket par match, avec les mêmes jetons. Un échec ne fait pas perdre les autres. Le bulletin compte pour un ticket dans ta limite du jour${s.picks.length > SlipNotifier.maxCombo ? ' ; le combiné va jusqu’à 5 matchs' : ''}.', 'One ticket per match, with the same tokens. One miss does not lose the others. The slip counts as one ticket in your daily limit${s.picks.length > SlipNotifier.maxCombo ? '; combos go up to 5 matches' : ''}.'), style: t.bodySmall))
      else if (kind == 'combo') Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(tr('Un seul ticket. Les multiplicateurs se multiplient entre eux. Une seule erreur rend une partie des jetons à partir de 3 matchs ; deux erreurs font tout perdre.', 'One ticket. Multipliers are multiplied together. From 3 matches, a single miss returns part of your tokens; two misses lose it all.'), style: t.bodySmall)),
      Text(plural(s.picks.length, 'sélection', 'sélections', 'selection', 'selections'), style: t.titleMedium), const SizedBox(height: 8),
      // Une carte par sélection, multiplicateur en pastille, comme sur la maquette mobile.
      for (final p in s.picks) Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.fromLTRB(12, 8, 0, 8),
        decoration: BoxDecoration(color: context.pv.raised, borderRadius: BorderRadius.circular(14), border: Border.all(color: context.pv.line)),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${p.home} – ${p.away} · ${dayLabel(p.kickoff, short: true)} ${hour(p.kickoff)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall),
            Text(selectionName(p.key, p.home, p.away), maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleMedium!.copyWith(fontStyle: FontStyle.italic, fontWeight: FontWeight.w700)),
            if (marketName(p.key).isNotEmpty) Text(marketName(p.key), style: t.bodySmall),
          ])),
          const SizedBox(width: 8),
          Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6), decoration: BoxDecoration(color: lime, borderRadius: BorderRadius.circular(8)),
            child: Text(factor(p.factor), style: t.titleSmall!.copyWith(color: midnight, fontWeight: FontWeight.w800, fontFeatures: tabular))),
          IconButton(icon: const Icon(Icons.close, size: 20), tooltip: tr('Retirer', 'Remove'), onPressed: () => ref.read(slipProvider.notifier).remove(p.fixture)),
        ]),
      ),
      const SizedBox(height: 12),
      Text(kind == 'multiple' ? tr('Jetons par ticket', 'Tokens per ticket') : tr('Jetons engagés', 'Tokens to play'), style: t.titleSmall), const SizedBox(height: 8),
      Row(children: [
        IconButton.outlined(icon: const Icon(Icons.remove), tooltip: tr('Retirer 50 jetons', 'Remove 50 tokens'), onPressed: s.stake <= 100 ? null : () => ref.read(slipProvider.notifier).stake(s.stake - 50)),
        Expanded(child: Center(child: Semantics(liveRegion: true, child: Text(vc(s.stake), style: t.headlineMedium!.copyWith(fontFeatures: tabular))))),
        IconButton.outlined(icon: const Icon(Icons.add), tooltip: tr('Ajouter 50 jetons', 'Add 50 tokens'), onPressed: s.stake >= 1000 ? null : () => ref.read(slipProvider.notifier).stake(s.stake + 50)),
      ]),
      const SizedBox(height: 8),
      Row(children: [for (final (i, v) in const [100, 250, 500, 1000].indexed) ...[if (i > 0) const SizedBox(width: 8), Expanded(child: ChoiceChip(label: SizedBox(width: double.infinity, child: Text(num0(v), textAlign: TextAlign.center)), selected: s.stake == v, onSelected: (_) => ref.read(slipProvider.notifier).stake(v)))]]),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: context.pv.line)),
        child: Column(children: [
      if (kind == 'combo') line(tr('Multiplicateur total', 'Total multiplier'), factor(s.factor)),
      if (kind == 'multiple') line(tr('Total engagé', 'Total tokens'), vc(total)),
      line(tr('Retour potentiel', 'Potential return'), vc(potential), strong: true),
      line(tr('dont bénéfice', 'of which profit'), signedVc(potential - total)),
      if (kind == 'combo' && rescueFor(s.stake, s.picks.length) > 0) line(tr('Rendu si une seule erreur', 'Returned if only one miss'), vc(rescueFor(s.stake, s.picks.length))),
      if (balance >= total) line(tr('Solde après', 'Balance after'), vc(balance - total))
      else line(tr('Jetons manquants', 'Tokens needed'), vc(total - balance)),
        ]),
      ),
      const SizedBox(height: 12),
      if (error ?? why case final e?) NoticeBar(Icons.info_outline, e.code == 'INSUFFICIENT_COINS' ? '${e.toString()} ${topUpHint(me)}' : '$e'),
      if (me != null && balance < 100 && !paused) ...[
        Text(tr('Minimum de 100 VC par ticket. Joue gratuitement sur VibeRank. Chaque nouveau niveau de 250 XP rapporte 100 VC, dans la limite de 500 VC par semaine.',
          'Minimum of 100 VC per ticket. Play VibeRank for free. Each new level of 250 XP earns 100 VC, up to 500 VC per week.'), style: t.bodyMedium),
        TextButton.icon(icon: const Icon(Icons.emoji_events_outlined), label: Text(tr('Jouer gratuitement', 'Play for free')), onPressed: () {
          final router = GoRouter.of(context);
          Navigator.pop(context);
          router.go('/rank');
        }),
      ],
      AsyncButton(tr('Confirmer le pronostic', 'Confirm pick'), why == null ? send : null),
      const MultiplierHelp(),
      const SizedBox(height: 8), Text(tr('Jetons virtuels, sans valeur réelle.', 'Virtual tokens with no real value.'), textAlign: TextAlign.center, style: t.bodySmall),
    ]));
  }
}

/// The desktop summary opens the same confirmation form as the phone.
class TicketPanel extends ConsumerWidget {
  const TicketPanel({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slip = ref.watch(slipProvider), t=context.text;
    final multiple = slip.picks.length > SlipNotifier.maxCombo;
    return ListView(primary:false,padding:const EdgeInsets.fromLTRB(0,12,12,20),children:[
      Card(child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Icon(Icons.receipt_long_outlined,color:context.pv.accent),const SizedBox(width:8),
          Expanded(child:Text(tr('Mon ticket','My ticket'),style:t.titleLarge)),
          Text('${slip.picks.length}',style:t.titleLarge!.copyWith(color:context.pv.accent)),
        ]),
        if(slip.picks.isEmpty) ...[
          const SizedBox(height:32),Icon(Icons.touch_app_outlined,size:44,color:context.pv.muted),
          const SizedBox(height:12),Text(tr('Choisis un multiplicateur sur un match à venir.','Pick a multiplier on an upcoming match.'),textAlign:TextAlign.center,style:t.bodyMedium),
          const SizedBox(height:8),const MultiplierHelp(),const SizedBox(height:8),
        ] else ...[
          for(final p in slip.picks) ...[
            const Divider(height:24),
            Text('${p.home} – ${p.away}',style:t.bodySmall),
            Row(children:[
              Expanded(child:Text(selectionName(p.key,p.home,p.away),style:t.titleSmall)),
              Text(factor(p.factor),style:t.titleMedium!.copyWith(color:context.pv.accent)),
              IconButton(tooltip:tr('Retirer','Remove'),onPressed:()=>ref.read(slipProvider.notifier).remove(p.fixture),icon:const Icon(Icons.close,size:18)),
            ]),
          ],
          if(!multiple && slip.picks.length>1) Text(tr('Combiné · ${factor(slip.factor)}','Combo · ${factor(slip.factor)}'),style:t.titleMedium),
          const SizedBox(height:12),
          FilledButton(onPressed:()=>showTicket(context),child:Text(tr('Voir mon ticket','View my ticket'))),
        ],
      ]))),
      const SizedBox(height:12),
      // Bloc secondaire : une erreur ou un quota atteint ne doit jamais masquer le ticket.
      Consumer(builder:(context,ref,_){
        final d=ref.watch(readProvider(query('my_division'))).value?.data;
        if(d is! Json)return const SizedBox.shrink();
        final division=d;
        return Material(color:midnight,borderRadius:BorderRadius.circular(16),child:InkWell(
          borderRadius:BorderRadius.circular(16),onTap:()=>context.go('/standings'),
          child:Ink(decoration:BoxDecoration(borderRadius:BorderRadius.circular(16),color:carbon,border:Border.all(color:const Color(0xFF2A384A))),
          padding:const EdgeInsets.all(18),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(tr('Ma division','My division'),style:t.titleMedium!.copyWith(color:ice)),
            const SizedBox(height:10),
            Text('${division['tier']}',style:t.headlineMedium!.copyWith(color:lime)),
            if(division['rank']!=null)Text('${ordinal(division['rank'] as int)} · ${division['points']} pts',style:t.titleSmall!.copyWith(color:ice)),
            const SizedBox(height:12),Text(tr('Voir le classement →','View standings →'),style:t.labelLarge!.copyWith(color:ice)),
          ])),
        ));
      }),
      TextButton.icon(onPressed:()=>context.push('/rank'),icon:const Icon(Icons.emoji_events_outlined),label:Text(tr('Jouer gratuitement','Play for free'))),
      const SizedBox(height:8),
      const AdSlot('sidebar'),
    ]);
  }
}
