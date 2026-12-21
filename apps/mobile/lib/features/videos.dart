import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/media.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

List<(String, String, IconData)> videoKinds() => [
  ('resume', tr('Résumés', 'Highlights'), Icons.sports_score),
  ('buts', tr('Buts et actions', 'Goals and plays'), Icons.bolt),
  ('emission', tr('Émissions', 'Shows'), Icons.mic_none),
];

/// Vidéos du jour sur l'accueil : une rubrique à la fois, rechargée toutes les dix minutes.
class VideoHub extends ConsumerStatefulWidget {
  const VideoHub({super.key, this.sport});
  final String? sport;
  @override
  ConsumerState<VideoHub> createState() => _VideoHubState();
}

class _VideoHubState extends ConsumerState<VideoHub> {
  Timer? _fresh;
  String? kind;

  @override
  void initState() {
    super.initState();
    _fresh = Timer.periodic(const Duration(minutes: 10), (_) => ref.invalidate(readProvider(query('video_feed', {'p_sport': widget.sport}))));
  }

  @override
  void dispose() {
    _fresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Read(query('video_feed', {'p_sport': widget.sport}), rows: 0, (context, d) {
    final feed = d as Json? ?? const {};
    List<Json> of(String k) => (feed[k] as List? ?? const []).cast<Json>();
    final kinds = videoKinds().where((k) => of(k.$1).isNotEmpty).toList();
    if (kinds.isEmpty) return const SizedBox.shrink();
    final shown = kinds.any((k) => k.$1 == kind) ? kind! : kinds.first.$1;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SectionTitle(tr('Vidéos du jour', 'Today’s videos'), action: tr('Tout voir', 'See all'), onAction: () => context.push('/videos')),
      SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
        for (final (k, label, icon) in kinds) Padding(
          padding: const EdgeInsets.only(right: 8, bottom: 10),
          child: ChoiceChip(showCheckmark: false, avatar: Icon(icon, size: 18), label: Text(label), selected: k == shown, onSelected: (_) => setState(() => kind = k)),
        ),
      ])),
      VideoRail(of(shown), key: ValueKey(shown), title: null),
    ]);
  });
}

/// Toutes les rubriques, filtrables par sport.
class VideosPage extends StatefulWidget {
  const VideosPage({super.key});
  @override
  State<VideosPage> createState() => _VideosPageState();
}

class _VideosPageState extends State<VideosPage> {
  String? sport;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Vidéos du jour', 'Today’s videos'))),
    body: SafeArea(child: PageList(children: [
      Read(query('list_sports'), rows: 0, (context, d) => SingleChildScrollView(scrollDirection: Axis.horizontal, child: Row(children: [
        for (final (code, name) in [(null, tr('Tous', 'All')), ...sportChoices(d as List)]) Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(showCheckmark: false, avatar: Icon(code == null ? Icons.apps : sportIcon(code), size: 18), label: Text(name), selected: sport == code, onSelected: (_) => setState(() => sport = code)),
        ),
      ]))),
      Read(query('video_feed', {'p_sport': sport}), (context, d) {
        final feed = d as Json? ?? const {}, kinds = videoKinds();
        if (kinds.every((k) => (feed[k.$1] as List? ?? const []).isEmpty)) {
          return EmptyState(Icons.ondemand_video, tr('Pas de vidéo cette semaine', 'No videos this week'), tr('Les chaînes officielles sont relevées toute la journée.', 'Official channels are checked all day.'));
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (k, label, _) in kinds) VideoRail((feed[k] as List? ?? const []).cast<Json>(), key: ValueKey('$sport$k'), title: label),
        ]);
      }),
      Text(tr('Vidéos publiées par les chaînes officielles des compétitions, des clubs et des diffuseurs.', 'Videos published by the official channels of competitions, clubs and broadcasters.'), style: context.text.bodySmall),
    ])),
  );
}
