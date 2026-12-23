import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'press.dart';

const _feeds = {
  'tennis': ['tennis'],
  'cricket': ['cricket'],
  'motorsport': ['motorsport'],
  'fighting': ['ufc'],
  'boxing': ['boxing'],
  'athletics': ['athletics'],
  'cycling': ['cycling'],
  'golf': ['golf'],
  'esports': ['esports'],
};

Future<Json> _desk(Json body) async =>
  (await Supabase.instance.client.functions.invoke('vibe-desk', body: body).timeout(const Duration(seconds: 15))).data as Json;

bool openAgenda(BuildContext context, String? code) {
  if (!calendarOnlySports.contains(code)) return false;
  context.push('/agenda/$code');
  return true;
}

/// Accueil : la une du jour. En panne ou avant la première édition, une simple entrée vers le journal.
class JournalTile extends StatefulWidget {
  const JournalTile({super.key});
  @override
  State<JournalTile> createState() => _JournalTileState();
}

class _JournalTileState extends State<JournalTile> {
  late final Future<Json> _data = _desk({'action': 'list'});
  @override
  Widget build(BuildContext context) => FutureBuilder<Json>(future: _data, builder: (context, snap) {
    final latest = snap.data?['latest'] as Json?, lead = (latest?['stories'] as List?)?.first as Json?;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => context.push('/journal'),
        child: Padding(padding: const EdgeInsets.all(12), child: Row(children: [
          if (lead == null) Icon(Icons.newspaper_outlined, color: context.pv.accent) else SizedBox(width: 108, child: PressImage(lead, ratio: 4 / 3)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(latest == null ? tr('Le journal PredVibe', 'PredVibe news') : '${tr('Le journal', 'News')} · ${editionName(latest['slug'] as String)}', style: context.text.labelSmall!.copyWith(color: context.pv.accent)),
            const SizedBox(height: 4),
            Text(lead?['title'] as String? ?? tr('Articles et brèves, matin et soir', 'Morning and evening editions in French'), maxLines: 3, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
          ])),
          const Icon(Icons.chevron_right),
        ])),
      ),
    );
  });
}

class AgendaLink extends StatelessWidget {
  const AgendaLink(this.code, {super.key});
  final String? code;
  @override
  Widget build(BuildContext context) => !agendaEnabled || !_feeds.containsKey(code) ? const SizedBox.shrink() :
    TextButton.icon(
      onPressed: () => context.push('/agenda/$code'),
      icon: const Icon(Icons.calendar_month_outlined),
      label: Text(tr('Voir aussi le programme international', 'International schedule')),
    );
}

class DeskPage extends StatefulWidget {
  const DeskPage({super.key, this.slug, this.story, this.sport});
  final String? slug;
  final int? story;
  final String? sport;
  @override
  State<DeskPage> createState() => _DeskPageState();
}

class _DeskPageState extends State<DeskPage> {
  late Future<Json> _data;
  Timer? _timer;
  String? _feed;
  int _limit = 12;

  @override
  void initState() {
    super.initState();
    _feed = _feeds[widget.sport]?.first;
    _data = _load();
    if (widget.sport != null) {
      _timer = Timer.periodic(const Duration(minutes: 1), (_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) {
          if (_feed == 'tennis') {
            _refresh();
          } else {
            setState(() {});
          }
        }
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<Json> _load() async {
    if (isDemo || (widget.sport != null && _feed == null)) return {};
    return _desk(_feed != null ? {'action': 'sport', 'feed': _feed} : widget.slug == null ? {'action': 'list'} : {'action': 'article', 'slug': widget.slug});
  }

  void _refresh() => setState(() => _data = _load());

  String get _url {
    const site = String.fromEnvironment('PV_APP_URL', defaultValue: 'https://app.predvibe.app');
    final base = kIsWeb ? Uri.base.origin : site;
    return '$base/#/journal/${[?widget.slug, ?widget.story].join('/')}';
  }

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _url));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Lien copié', 'Link copied'))));
  }

  Future<void> _share(String title) async {
    try {
      final result = await SharePlus.instance.share(ShareParams(
        text: '$title · PredVibe AI\n$_url',
        sharePositionOrigin: Offset.zero & MediaQuery.sizeOf(context),
      ));
      if (result.status == ShareResultStatus.unavailable) await _copy();
    } on Exception {
      await _copy();
    }
  }

  List<Widget> _journal(Json data) {
    final ids = (data['editions'] as List? ?? []).cast<String>(), edition = widget.slug == null ? data['latest'] as Json? : data, story = widget.story;
    if (edition == null || edition['stories'] == null) return [EmptyState(Icons.newspaper_outlined, tr('Première édition en préparation', 'First edition coming'), tr('Le journal paraît à 7 h et à 18 h, heure de Douala.', 'Published in French at 07:00 and 18:00 Douala time.'))];
    if (story != null && story >= 0 && story < (edition['stories'] as List).length) return [StoryPage(edition, story, onShare: _share)];
    return [FrontPage(edition, others: ids.skip(1).toList())];
  }

  String _feedName(String f) => switch (f) {
    'formula1' => 'F1 · API-Sports',
    'mma' => 'MMA · API-Sports',
    'ufc' => 'UFC · TheSportsDB',
    'motorsport' => 'F1 & MotoGP · TheSportsDB',
    'esports' => 'PandaScore',
    'tennis' => 'Live Tennis API',
    _ => 'TheSportsDB',
  };

  List<Widget> _agenda(Json data) {
    final at = DateTime.tryParse(data['updatedAt'] as String? ?? '')?.toLocal();
    final now = DateTime.now();
    final fresh = at != null && !at.isAfter(now) && now.difference(at).inMinutes < 7;
    final events = (data['events'] as List? ?? []).cast<Json>().where((e) {
      if (e['live'] == true) return fresh;
      final start = e['start'] as String;
      return start.length == 10 ? start.compareTo(now.toUtc().toIso8601String().substring(0, 10)) >= 0 : localDate(start).isAfter(now);
    }).toList();
    String when(Json event) {
      if (event['live'] == true) return [tr('En cours', 'In play'), event['score']].join('  ');
      final start = event['start'] as String;
      return start.length == 10 ? start : dateTime(localDate(start));
    }
    return [
      if(widget.sport!=null) ClipRRect(borderRadius:BorderRadius.circular(18),child:AspectRatio(aspectRatio:2.4,child:Image.asset('assets/images/poster-${widget.sport}.webp',fit:BoxFit.cover,alignment:Alignment.topCenter,errorBuilder:(_,_,_)=>const SizedBox.shrink()))),
      const SizedBox(height:12),
      Text(tr('Calendrier indicatif · Horaires locaux', 'Information only · Local times'), style: context.text.titleMedium),
      Wrap(spacing: 6, children: [
        for (final f in _feeds[widget.sport] ?? const <String>[])
          ChoiceChip(label: Text(data['provider']=='TheSportsDB' ? 'TheSportsDB' : _feedName(f)), selected: f == _feed, onSelected: (_) {
            _feed = f;
            _limit = 12;
            _refresh();
          }),
      ]),
      if (at != null) Text('${tr('Relevé du ', 'Updated ')}${dateTime(at)}', style: context.text.bodySmall),
      if (events.isEmpty) Padding(padding: const EdgeInsets.symmetric(vertical: 24),
        child: Text(data['disabled'] == true ? tr('Flux en attente d’activation.', 'Feed awaiting activation.') :
          data.isEmpty ? tr('Flux indisponible.', 'Feed unavailable.') :
          tr('Aucun événement confirmé sur ce flux.', 'No confirmed event in this feed.'))),
      for (final e in events.take(_limit))
        Card(child: ListTile(title: Text(e['title'] as String),
          subtitle: Text([e['league'], when(e)].where((s) => s != '').join('\n')))),
      if (events.length > _limit) OutlinedButton(onPressed: () => setState(() => _limit += 12), child: Text(tr('Afficher plus', 'Show more'))),
    ];
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(icon: const Icon(Icons.arrow_back), tooltip: tr('Retour', 'Back'), onPressed: () {
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(widget.slug != null ? '/journal' : '/home');
        }
      }),
      title: Text(sportNames()[widget.sport] ?? tr('Le journal', 'News')),
      actions: [IconButton(onPressed: _refresh, icon: const Icon(Icons.refresh), tooltip: tr('Actualiser', 'Refresh'))],
    ),
    body: SafeArea(child: Center(child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 720),
      child: FutureBuilder<Json>(future: _data, builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
        if (snap.hasError && _feed == null) {
          return Center(child: TextButton(onPressed: _refresh, child: Text(tr('Édition indisponible · Réessayer', 'Unavailable · Retry'))));
        }
        final data = snap.data ?? <String, dynamic>{};
        return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 48), children: [
          if (isDemo) Text(tr('Mode démo · les flux externes sont désactivés.', 'Demo mode · external feeds are off.')),
          if (_feed != null) ..._agenda(data)
          else ..._journal(data),
        ]);
      }),
    ))),
  );
}
