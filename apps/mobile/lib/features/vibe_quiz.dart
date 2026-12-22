import 'dart:async';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'rank.dart';

/// Quinze questions, trois jokers, deux paliers. Le serveur tient le temps et garde les réponses : l'écran ne fait qu'afficher.
class VibeQuizPage extends ConsumerStatefulWidget {
  const VibeQuizPage({super.key});
  @override
  ConsumerState<VibeQuizPage> createState() => _VibeQuizPageState();
}

class _VibeQuizPageState extends ConsumerState<VibeQuizPage> {
  Json? _s;
  Object? _error;
  int? _picked;
  DateTime? _end;
  Timer? _tick;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _play('state');
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  Future<void> _play(String action, [int? choice]) async {
    if (_busy) return;
    _tick?.cancel();
    setState(() => _busy = true);
    try {
      final s = await ref.read(backendProvider).rpc('quiz_play', {'p_action': action, 'p_choice': choice}) as Json;
      if (!mounted) return;
      final q = (s['game'] as Json?)?['question'] as Json?;
      setState(() {
        _s = s;
        _error = null;
        _busy = false;
        _picked = null;
        _end = q == null ? null : DateTime.now().add(Duration(milliseconds: q['ms_left'] as int));
      });
      if (action == 'answer') unawaited(HapticFeedback.mediumImpact());
      if (_end != null) _tick = Timer.periodic(const Duration(milliseconds: 200), (_) => _onTick());
      // Points et XP affichés ailleurs dans l'app.
      if ((s['game'] as Json?)?['status'] case 'won' || 'lost' || 'left' when action != 'state') ref.invalidate(readProvider);
    } on ApiError catch (e) {
      if (!mounted) return;
      // Le temps court toujours sur le serveur : on propose de reprendre, jamais une question figée.
      setState(() {
        _error = e;
        _busy = false;
      });
    }
  }

  void _onTick() {
    if (_end!.isAfter(DateTime.now())) return setState(() {});
    // Temps écoulé : le choix déjà touché part, sinon la question est perdue.
    _play('answer', _picked);
  }

  @override
  Widget build(BuildContext context) {
    final game = _s?['game'] as Json?;
    return Scaffold(
      appBar: AppBar(title: const Text('VibeQuiz')),
      body: SafeArea(child: PageList(children: [
        if (_error != null)
          EmptyState(Icons.wifi_off, tr('Partie interrompue', 'Game interrupted'), '$_error', action: tr('Reprendre', 'Resume'), onAction: () => _play('state'))
        else if (_s == null)
          const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))
        else if (game == null)
          ..._lobby(context)
        else if (game['question'] != null)
          ..._question(context, game)
        else if (game['status'] == 'waiting')
          ..._between(context, game)
        else
          ..._over(context, game),
      ])),
    );
  }

  List<int> get _ladder => (_s!['ladder'] as List).cast<int>();
  String _points(int n) => tr('${num0(n)} points', '${num0(n)} points');
  int _safe(int step) => step >= 10 ? _ladder[9] : step >= 5 ? _ladder[4] : 0;

  // ------------------------------------------------------------ accueil du jeu
  List<Widget> _lobby(BuildContext context) => [
    Text(tr('Objectif : 1 000 000 de points', 'Goal: 1,000,000 points'), style: context.text.headlineSmall),
    const SizedBox(height: 6),
    Text(tr('Quinze questions de plus en plus dures. Une partie par jour, ton meilleur score de la semaine compte au classement.', 'Fifteen questions, harder and harder. One game a day; your best score of the week counts on the leaderboard.'), style: context.text.bodyMedium),
    const SizedBox(height: 14),
    Card(child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
      _rule(context, Icons.timer_outlined, tr('20, 30 puis 45 secondes par question. Le temps continue si tu quittes l’écran.', '20, 30 then 45 seconds per question. The clock keeps running if you leave the screen.')),
      _rule(context, Icons.flag_outlined, tr('Deux paliers : après la 5e et la 10e question, tes points sont assurés.', 'Two safe levels: after questions 5 and 10, your points are secured.')),
      _rule(context, Icons.close, tr('Une erreur ou le temps dépassé : tu redescends au dernier palier.', 'A mistake or time out: you drop to the last safe level.')),
      _rule(context, Icons.logout, tr('Tu peux partir à tout moment avec tes points.', 'You can leave at any time with your points.')),
      _rule(context, Icons.lightbulb_outline, tr('Trois jokers, une fois chacun : 50/50, 2e chance, autre question.', 'Three lifelines, once each: 50/50, second chance, new question.')),
    ]))),
    const SizedBox(height: 12),
    AsyncButton(tr('Commencer la partie', 'Start the game'), () async {
      await _play('start');
      if (_error == null) await _play('next');
    }, icon: Icons.play_arrow),
    const SizedBox(height: 8),
    Text(tr('Des points pour le classement et un peu d’XP. Ni argent, ni jetons.', 'Points for the leaderboard and a little XP. No money, no tokens.'), textAlign: TextAlign.center, style: context.text.bodySmall),
    ..._board(context),
  ];

  Widget _rule(BuildContext context, IconData icon, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, size: 20, color: context.pv.accent), const SizedBox(width: 12), Expanded(child: Text(text, style: context.text.bodyMedium))]),
  );

  // ------------------------------------------------------------ question
  List<Widget> _question(BuildContext context, Json game) {
    final q = game['question'] as Json, step = game['step'] as int, hidden = (q['hidden'] as List).cast<int>(), choices = (q['choices'] as List).cast<String>();
    final left = max(0, _end!.difference(DateTime.now()).inMilliseconds), total = (game['seconds'] as int) * 1000, seconds = (left / 1000).ceil(), hurry = seconds <= 5;
    final color = hurry ? context.pv.bad : context.pv.accent, used = (game['jokers'] as List).cast<String>();
    return [
      _progress(context, step),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr('Question ${step + 1} sur 15', 'Question ${step + 1} of 15'), style: context.text.bodySmall),
          Text(_points(_ladder[step]), style: context.text.headlineSmall),
        ])),
        Semantics(
          label: tr('$seconds secondes restantes', '$seconds seconds left'),
          excludeSemantics: true,
          child: SizedBox.square(dimension: 60, child: Stack(fit: StackFit.expand, children: [
            CircularProgressIndicator(value: min(1, left / total), strokeWidth: 5, color: color),
            Center(child: Text('$seconds', style: context.text.titleLarge!.copyWith(color: color))),
          ])),
        ),
      ]),
      const SizedBox(height: 12),
      Card(child: Padding(padding: const EdgeInsets.all(18), child: Text(q['text'] as String, style: context.text.titleLarge, textAlign: TextAlign.center))),
      const SizedBox(height: 10),
      for (final (i, c) in choices.indexed) _choice(context, i, c, state: hidden.contains(i) ? _Choice.off : i == _picked ? _Choice.picked : _Choice.open, onTap: _busy || hidden.contains(i) ? null : () => setState(() => _picked = i)),
      if (q['twice'] == true) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(tr('2e chance active : une erreur est pardonnée sur cette question.', 'Second chance on: one mistake is forgiven on this question.'), textAlign: TextAlign.center, style: context.text.bodySmall)),
      const SizedBox(height: 4),
      FilledButton(onPressed: _picked == null || _busy ? null : () => _play('answer', _picked), child: Text(_picked == null ? tr('Choisis une réponse', 'Pick an answer') : tr('C’est mon dernier choix', 'That is my final choice'))),
      const SizedBox(height: 12),
      Row(children: [
        for (final (code, icon, name) in [('fifty', Icons.filter_2, '50/50'), ('twice', Icons.replay, tr('2e chance', '2nd chance')), ('swap', Icons.swap_horiz, tr('Autre question', 'New question'))]) ...[
          if (code != 'fifty') const SizedBox(width: 8),
          Expanded(child: OutlinedButton(
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10)),
            onPressed: _busy || used.contains(code) ? null : () => _play(code),
            child: Column(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 20), const SizedBox(height: 4), Text(name, style: context.text.bodySmall!.copyWith(color: used.contains(code) ? context.pv.muted : null, decoration: used.contains(code) ? TextDecoration.lineThrough : null), textAlign: TextAlign.center)]),
          )),
        ],
      ]),
      const SizedBox(height: 4),
      if (step > 0) TextButton(onPressed: _busy ? null : () => _play('leave'), child: Text(tr('Partir avec ${_points(_ladder[step - 1])}', 'Leave with ${_points(_ladder[step - 1])}'))),
    ];
  }

  // Quinze marches ; les paliers sont dorés.
  Widget _progress(BuildContext context, int step) => Semantics(
    label: tr('$step bonnes réponses sur 15', '$step correct answers out of 15'),
    child: Row(children: [
      for (var i = 0; i < 15; i++) Expanded(child: Container(
        height: i == 4 || i == 9 || i == 14 ? 10 : 6,
        margin: const EdgeInsets.symmetric(horizontal: 1.5),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(3), color: i < step ? context.pv.accent : i == 4 || i == 9 || i == 14 ? context.pv.gold : context.pv.raised, border: i == step ? Border.all(color: context.pv.accent) : null),
      )),
    ]),
  );

  Widget _choice(BuildContext context, int i, String text, {required _Choice state, VoidCallback? onTap}) {
    final (Color border, IconData? icon) = switch (state) {
      _Choice.right => (context.pv.good, Icons.check_circle),
      _Choice.wrong => (context.pv.bad, Icons.cancel),
      _Choice.picked => (context.pv.accent, null),
      _ => (context.pv.line, null),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        button: onTap != null, selected: state == _Choice.picked,
        child: Opacity(
          opacity: state == _Choice.off ? .3 : 1,
          child: Material(
            color: state == _Choice.picked ? context.pv.raised : context.pv.card,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: border, width: state == _Choice.open || state == _Choice.off ? 1 : 2)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onTap, child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(children: [
                Text('ABCD'[i], style: context.text.titleMedium!.copyWith(color: context.pv.accent)),
                const SizedBox(width: 14),
                Expanded(child: Text(text, style: context.text.titleMedium)),
                if (icon != null) Icon(icon, color: border),
              ]),
            )),
          ),
        ),
      ),
    );
  }

  // ------------------------------------------------------------ entre deux questions, et fin
  List<Widget> _between(BuildContext context, Json game) {
    final step = game['step'] as int, last = game['last'] as Json?;
    return [
      _progress(context, step),
      const SizedBox(height: 16),
      if (step > 0) Text(tr('Bonne réponse : ${_points(_ladder[step - 1])}', 'Correct: ${_points(_ladder[step - 1])}'), style: context.text.headlineSmall, textAlign: TextAlign.center),
      if (step == 5 || step == 10) Text(tr('Palier atteint : ces points sont assurés.', 'Safe level reached: these points are secured.'), textAlign: TextAlign.center, style: context.text.titleMedium!.copyWith(color: context.pv.gold)),
      if (last != null) ..._review(context, last),
      const SizedBox(height: 8),
      AsyncButton(tr('Question ${step + 1} pour ${_points(_ladder[step])}', 'Question ${step + 1} for ${_points(_ladder[step])}'), () => _play('next'), icon: Icons.arrow_forward),
      const SizedBox(height: 8),
      if (step > 0) ...[
        AsyncButton(tr('Partir avec ${_points(_ladder[step - 1])}', 'Leave with ${_points(_ladder[step - 1])}'), () => _play('leave'), outlined: true),
        const SizedBox(height: 8),
        Text(tr('En cas d’erreur, tu garderais ${_points(_safe(step))}.', 'If you miss, you would keep ${_points(_safe(step))}.'), textAlign: TextAlign.center, style: context.text.bodySmall),
      ],
    ];
  }

  List<Widget> _review(BuildContext context, Json last) => [
    const SizedBox(height: 12),
    for (final (i, c) in (last['choices'] as List).cast<String>().indexed)
      if (i == last['answer'] || i == last['picked']) _choice(context, i, c, state: i == last['answer'] ? _Choice.right : _Choice.wrong),
    Text(last['explanation'] as String, textAlign: TextAlign.center, style: context.text.bodyMedium),
    const SizedBox(height: 8),
  ];

  List<Widget> _over(BuildContext context, Json game) {
    final points = game['points'] as int, step = game['step'] as int, last = game['last'] as Json?;
    return [
      _progress(context, step),
      const SizedBox(height: 16),
      Icon(points > 0 ? Icons.emoji_events : Icons.quiz_outlined, size: 44, color: points > 0 ? context.pv.gold : context.pv.muted),
      const SizedBox(height: 8),
      Text(_points(points), style: context.text.headlineMedium, textAlign: TextAlign.center),
      Text(switch (game['status']) {
        'won' => tr('Quinze sur quinze. Le million est à toi !', 'Fifteen out of fifteen. The million is yours!'),
        'left' => tr('Tu es parti avec tes points après $step bonnes réponses.', 'You left with your points after $step correct answers.'),
        _ when last?['picked'] == null => tr('Temps écoulé à la question ${step + 1}.', 'Time ran out on question ${step + 1}.'),
        _ => tr('Partie terminée à la question ${step + 1}.', 'Game over on question ${step + 1}.'),
      }, textAlign: TextAlign.center, style: context.text.bodyMedium),
      if (game['status'] == 'lost' && last != null) ..._review(context, last),
      const SizedBox(height: 12),
      if (points > 0) AsyncButton(tr('Partager mon score', 'Share my score'), () async {
        await SharePlus.instance.share(ShareParams(text: tr('J’ai fait ${_points(points)} au VibeQuiz de PredVibe. Tu fais mieux ? https://predvibe.app', 'I scored ${_points(points)} on the PredVibe VibeQuiz. Can you beat that? https://predvibe.app')));
      }, icon: Icons.share_outlined, outlined: true),
      const SizedBox(height: 8),
      Text(tr('Prochaine partie : ${dateTime(DateTime.parse(_s!['next_at'] as String).toLocal())}', 'Next game: ${dateTime(DateTime.parse(_s!['next_at'] as String).toLocal())}'), textAlign: TextAlign.center, style: context.text.bodySmall),
      ..._board(context),
    ];
  }

  List<Widget> _board(BuildContext context) {
    final rows = (_s!['leaderboard'] as List).cast<Json>();
    return [
      SectionTitle(tr('Meilleurs scores de la semaine', 'Best scores this week')),
      if (rows.isEmpty)
        Text(tr('Personne n’a encore marqué cette semaine. La première place est libre.', 'Nobody has scored yet this week. First place is open.'), style: context.text.bodySmall)
      else
        Card(child: Column(children: [
          for (final r in rows) PlayerRow(rank: r['rank'] as int, user: r['user'] as Json, value: num0(r['points'] as int), detail: r['me'] == true ? tr('toi', 'you') : '', me: r['me'] == true),
        ])),
    ];
  }
}

enum _Choice { open, picked, off, right, wrong }
