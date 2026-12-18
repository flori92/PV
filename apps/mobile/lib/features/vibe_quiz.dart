import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'rank.dart';

class VibeQuizPage extends ConsumerStatefulWidget {
  const VibeQuizPage({super.key});
  @override
  ConsumerState<VibeQuizPage> createState() => _VibeQuizPageState();
}

class _VibeQuizPageState extends ConsumerState<VibeQuizPage> {
  final Map<int, int> _answers = {};
  String? _week;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('VibeQuiz')),
    body: SafeArea(child: PageList(children: [
      Text(tr('Cinq questions sportives chaque semaine. Une seule tentative, aucun jeton ni achat : seul le score compte.', 'Five sports questions each week. One attempt, no tokens or purchases: only your score counts.'), style: context.text.bodyMedium),
      Read(query('vibe_quiz'), (context, data) {
        final quiz = data as Json;
        final week = quiz['week_start'] as String;
        if (_week != week) {
          _week = week;
          _answers.clear();
        }
        final questions = (quiz['questions'] as List).cast<Json>();
        final submitted = quiz['submitted'] == true;
        final leaderboard = (quiz['leaderboard'] as List).cast<Json>();
        if (questions.isEmpty) return EmptyState(Icons.quiz_outlined, tr('Quiz indisponible', 'Quiz unavailable'), tr('Réessaie un peu plus tard.', 'Try again later.'));
        final complete = questions.every((q) => _answers.containsKey(q['id'] as int));
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SectionTitle(tr('Semaine du ${dayMonth(DateTime.parse(week))}', 'Week of ${dayMonth(DateTime.parse(week))}')),
          for (final (index, question) in questions.indexed) _question(context, index + 1, question, submitted),
          if (submitted) ...[
            Card(child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(children: [
                Icon(Icons.emoji_events, size: 36, color: context.pv.gold),
                const SizedBox(height: 8),
                Text(tr('Ton score : ${quiz['score']} / ${questions.length}', 'Your score: ${quiz['score']} / ${questions.length}'), style: context.text.headlineSmall, textAlign: TextAlign.center),
              ]),
            )),
          ] else ...[
            const SizedBox(height: 8),
            AsyncButton(tr('Valider mes réponses', 'Submit my answers'), complete ? () async {
              await ref.send('submit_vibe_quiz', {
                'p_answers': [for (final q in questions) _answers[q['id'] as int]!],
              });
            } : null, icon: Icons.check),
            const SizedBox(height: 6),
            Text(tr('${_answers.length} / ${questions.length} réponses choisies', '${_answers.length} / ${questions.length} answers selected'), textAlign: TextAlign.center, style: context.text.bodySmall),
          ],
          SectionTitle(tr('Classement de la semaine', 'This week’s leaderboard'), action: tr('VibeRank', 'VibeRank'), onAction: () => context.push('/rank')),
          if (leaderboard.isEmpty)
            Text(tr('Tu peux ouvrir le classement en y inscrivant le premier score.', 'Be the first to post a score on the leaderboard.'), style: context.text.bodySmall)
          else
            Card(child: Column(children: [
              for (final row in leaderboard)
                PlayerRow(
                  rank: row['rank'] as int,
                  user: row['user'] as Json,
                  value: '${row['score']} / ${questions.length}',
                  detail: row['me'] == true ? tr('toi', 'you') : '',
                  me: row['me'] == true,
                ),
            ])),
        ]);
      }),
    ])),
  );

  Widget _question(BuildContext context, int number, Json question, bool submitted) {
    final options = (question['choices'] as List).cast<String>();
    final id = question['id'] as int;
    final selected = submitted ? question['selected_index'] as int : _answers[id];
    final t = context.text;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr('Question $number', 'Question $number'), style: t.labelMedium!.copyWith(color: context.pv.accent)),
          const SizedBox(height: 6),
          Text(question['question'] as String, style: t.titleMedium),
          const SizedBox(height: 10),
          for (final (index, option) in options.indexed)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: ChoiceChip(
                label: Text(option),
                selected: selected == index,
                onSelected: submitted ? null : (_) => setState(() => _answers[id] = index),
                avatar: submitted && question['correct_index'] == index ? const Icon(Icons.check_circle, size: 18) : null,
              ),
            ),
          if (submitted) ...[
            const SizedBox(height: 4),
            Text(
              question['correct'] == true ? tr('Bonne réponse', 'Correct answer') : tr('La bonne réponse était : ${options[question['correct_index'] as int]}', 'The correct answer was: ${options[question['correct_index'] as int]}'),
              style: t.labelMedium!.copyWith(color: question['correct'] == true ? context.pv.good : context.pv.muted),
            ),
            const SizedBox(height: 4),
            Text(question['explanation'] as String, style: t.bodySmall),
          ],
        ]),
      ),
    );
  }
}
