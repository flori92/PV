import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/media.dart';
import '../core/widgets.dart';

class TrendsPage extends ConsumerWidget {
  const TrendsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    appBar: AppBar(title: Text(tr('Tendances', 'Trends'))),
    body: SafeArea(
      child: PageList(
        children: [
          Text(
            tr(
              'Tendances des scores VibeRank à venir. Seuls les joueurs ayant activé le partage contribuent, et les tendances ne paraissent qu’à partir de 10 joueurs.',
              'Upcoming VibeRank score trends. Only players who enabled sharing contribute, and trends appear only when at least 10 players participate.',
            ),
            style: context.text.bodyMedium,
          ),
          Read(query('pick_trends'), (context, data) {
            final trends = (data as List).cast<Json>();
            if (trends.isEmpty) {
              return Padding(
                padding: const EdgeInsets.only(top: 24),
                child: EmptyState(
                  Icons.trending_up,
                  tr('Pas encore assez de données', 'Not enough data yet'),
                  tr(
                    'Une tendance s’affiche quand au moins 10 joueurs partagent leur activité sur un même match.',
                    'A trend appears when at least 10 players share activity on the same match.',
                  ),
                ),
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(
                  tr('Pronostics de la communauté', 'Community picks'),
                ),
                for (final trend in trends)
                  PhotoCard(
                    Fixture({...trend, 'id': trend['fixture']}),
                    margin: const EdgeInsets.only(bottom: 10),
                    onTap: () => context.push('/match/${trend['fixture']}'),
                    (context) => Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Icon(sportIcon(trend['sport'] as String)),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    trend['competition'] as String,
                                    style: context.text.titleSmall,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Text(
                                  tr(
                                    '${trend['sample_size']} joueurs',
                                    '${trend['sample_size']} players',
                                  ),
                                  style: context.text.bodySmall,
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              '${trend['home']} – ${trend['away']}',
                              style: context.text.titleMedium,
                            ),
                            Text(
                              dateTime(localDate(trend['kickoff'] as String)),
                              style: context.text.bodySmall,
                            ),
                            const SizedBox(height: 12),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: SizedBox(
                                height: 8,
                                child: Row(
                                  children: [
                                    for (final (pct, color) in [
                                      (
                                        trend['home_pct'] as int,
                                        context.pv.accent,
                                      ),
                                      (
                                        trend['draw_pct'] as int,
                                        context.pv.gold,
                                      ),
                                      (
                                        trend['away_pct'] as int,
                                        context.pv.good,
                                      ),
                                    ])
                                      if (pct > 0)
                                        Expanded(
                                          flex: pct,
                                          child: ColoredBox(color: color),
                                        ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              tr(
                                'Domicile ${trend['home_pct']} % · Nul ${trend['draw_pct']} % · Extérieur ${trend['away_pct']} %',
                                'Home ${trend['home_pct']}% · Draw ${trend['draw_pct']}% · Away ${trend['away_pct']}%',
                              ),
                              style: context.text.bodySmall,
                            ),
                          ],
                        ),
                      ),
                  ),
                const AdSlot('trends'),
              ],
            );
          }),
        ],
      ),
    ),
  );
}
