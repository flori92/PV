import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/trophy.dart';
import '../core/widgets.dart';
import 'hero.dart';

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

class HomePage extends ConsumerWidget {
  const HomePage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(profileProvider);
    final today = DateTime.now();
    final paused = me?['paused_until'] == null ? null : localDate(me!['paused_until'] as String);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 4),
          child: Row(
            children: [
              const Flexible(
                child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Logo(size: 24)),
              ),
              const Spacer(),
              const WalletChip(),
              IconButton(
                tooltip: tr('Notifications, ${me?['unread'] ?? 0} non lues', 'Notifications, ${me?['unread'] ?? 0} unread'),
                onPressed: () => context.push('/notifications'),
                icon: Badge(
                  isLabelVisible: (me?['unread'] as int? ?? 0) > 0,
                  backgroundColor: violet,
                  label: Text('${me?['unread']}', style: const TextStyle(color: Colors.white)),
                  child: const Icon(Icons.notifications_outlined),
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: PageList(
            children: [
              if (paused != null && paused.isAfter(today)) NoticeBar(Icons.pause_circle_outline, tr('Pause active jusqu’au ${dayMonth(paused)}. Le classement à points reste ouvert.', 'Break until ${dayMonth(paused)}. The points table stays open.')),
              // Bandeaux : silencieux en cas d'erreur, ils ne doivent jamais masquer l'accueil.
              Consumer(
                builder: (context, ref, _) {
                  final d = ref.watch(readProvider(query('list_announcements'))).value?.data;
                  return d is List && d.isNotEmpty ? Padding(padding: const EdgeInsets.only(bottom: 12), child: AnnouncementBar(d.cast<Json>())) : const SizedBox.shrink();
                },
              ),
              Read(query('home_hero'), rows: 2, (context, d) => HeroCarousel(((d as Json)['cards'] as List).cast<Json>())),
              Card(
                child: ListTile(leading: const Icon(Icons.quiz_outlined), title: const Text('VibeQuiz'), subtitle: Text(tr('5 questions sportives chaque semaine, sans mise.', '5 sports questions each week, no stakes.')), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/quiz')),
              ),
              Card(
                child: ListTile(leading: const Icon(Icons.auto_awesome_outlined), title: const Text('VibeWrapped'), subtitle: Text(tr('Revivez tes 12 derniers mois de pronostics.', 'Your prediction recap for the last 12 months.')), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/wrapped')),
              ),
              SectionTitle(tr('Prochains matchs', 'Next matches'), action: tr('Tout voir', 'See all'), onAction: () => context.go('/matches')),
              Read(query('list_fixtures', {'p_from': utcDay(today), 'p_to': utcDay(today.add(const Duration(days: 8)))}), rows: 2, (context, d) {
                final show = upcomingMatches(fixtures(d), (me?['fav_competitions'] as List?) ?? const []);
                if (show.isEmpty) return EmptyState(Icons.event_busy_outlined, tr('Aucun match ouvert', 'No open matches'), tr('Le calendrier se met à jour plusieurs fois par jour.', 'The calendar updates several times a day.'));
                return Column(
                  children: [for (final f in show) Padding(padding: const EdgeInsets.only(bottom: 12), child: MatchCard(f, showDay: true))],
                );
              }),
              SectionTitle(tr('Mes ligues', 'My leagues'), action: tr('Tout voir', 'See all'), onAction: () => context.go('/squads')),
              Read(query('my_squads'), rows: 1, (context, d) {
                final l = (d as List).cast<Json>().where((s) => s['state'] != 'archived' && s['state'] != 'cancelled').take(3).toList();
                if (l.isEmpty) {
                  return Card(
                    child: ListTile(leading: const Icon(Icons.group_add_outlined), title: Text(tr('Crée une ligue avec tes amis', 'Start a league with friends')), subtitle: Text(tr('Un code suffit pour les inviter.', 'One code is all they need.')), trailing: const Icon(Icons.chevron_right), onTap: () => context.push('/create-squad')),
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
              Read(query('feed'), rows: 1, (context, d) => (d as List).isEmpty ? const SizedBox() : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [SectionTitle(tr('Chez tes amis', 'From your friends')), for (final i in d.cast<Json>().take(8)) _FeedItem(i)])),
            ],
          ),
        ),
      ],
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
      'exact' => tr('$name avait le score exact : ${p['home']} ${p['home_score']} – ${p['away_score']} ${p['away']}', '$name called the exact score: ${p['home']} ${p['home_score']} – ${p['away_score']} ${p['away']}'),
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
