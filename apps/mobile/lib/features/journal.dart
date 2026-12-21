import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Supabase;
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';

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

bool openAgenda(BuildContext context, String? code) {
  if (!calendarOnlySports.contains(code)) return false;
  context.push('/agenda/$code');
  return true;
}

class JournalTile extends StatelessWidget {
  const JournalTile({super.key});
  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      leading: Icon(Icons.newspaper_outlined, color: context.pv.accent),
      title: Text(tr('Le journal de PredVibe AI', 'PredVibe AI news')),
      subtitle: Text(tr('Le monde en 24h  ·  Le débrief du soir', 'Morning and evening editions in French')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.push('/journal'),
    ),
  );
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
  const DeskPage({super.key, this.slug, this.sport});
  final String? slug;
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
    final result = await Supabase.instance.client.functions.invoke('vibe-desk', body:
      _feed != null ? {'action': 'sport', 'feed': _feed} :
      widget.slug == null ? {'action': 'list'} : {'action': 'article', 'slug': widget.slug},
    ).timeout(const Duration(seconds: 15));
    return result.data as Json;
  }

  void _refresh() => setState(() => _data = _load());

  String get _url {
    const site = String.fromEnvironment('PV_APP_URL', defaultValue: 'https://app.predvibe.app');
    final base = kIsWeb ? Uri.base.origin : site;
    return '$base/#/journal/${Uri.encodeComponent(widget.slug!)}';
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

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return;
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } on Exception {
      // Give the reader an alternative if no external browser is available.
    }
    await Clipboard.setData(ClipboardData(text: url));
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Adresse de la source copiée', 'Source URL copied'))));
  }

  List<Widget> _archive(Json data) {
    final ids = (data['editions'] as List? ?? []).cast<String>();
    return [
      Text(tr('La presse sportive en moins de 5 minutes', 'Sports headlines in under 5 minutes'), style: context.text.headlineSmall),
      const SizedBox(height: 8),
      Text(tr('Deux rendez-vous en français à 7 h et 18 h, heure de Douala.', 'French editions at 07:00 and 18:00 Douala time.')),
      const SizedBox(height: 18),
      if (ids.isEmpty) Text(tr('Aucune édition publiée pour le moment.', 'No published editions yet.')),
      for (final id in ids)
        Card(child: ListTile(
          leading: Icon(id.endsWith('matin') ? Icons.wb_sunny_outlined : Icons.dark_mode_outlined, color: context.pv.accent),
          title: Text(id.endsWith('matin') ? 'Le monde en 24h' : 'Le débrief du soir'),
          subtitle: Text(id.substring(0, 10).split('-').reversed.join('/')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/journal/$id'),
        )),
    ];
  }

  List<Widget> _article(Json data) {
    final title = data['title'] as String;
    return [
      Text('PREDVIBE AI   /   FR', style: context.text.labelLarge!.copyWith(color: context.pv.accent)),
      const SizedBox(height: 12),
      Text(title, style: context.text.headlineMedium),
      const SizedBox(height: 8),
      Text('${dateTime(localDate(data['publishedAt']))}   ·   ${data['minutes']} min'),
      Wrap(spacing: 12, children: [
        TextButton.icon(onPressed: () => _share(title), icon: const Icon(Icons.share_outlined), label: Text(tr('Partager', 'Share'))),
        TextButton.icon(onPressed: _copy, icon: const Icon(Icons.link), label: Text(tr('Copier le lien', 'Copy link'))),
      ]),
      Text(tr('Synthèse générée par IA. Consulte les sources pour les détails et les mises à jour.',
          'AI-generated summary. Check the original sources for details and updates.'), style: context.text.bodySmall),
      for (final story in (data['stories'] as List).cast<Json>()) ...[
        const Divider(height: 36),
        Text(story['sport'] as String, style: context.text.labelLarge!.copyWith(color: context.pv.accent)),
        const SizedBox(height: 6),
        Text(story['title'] as String, style: context.text.titleLarge),
        const SizedBox(height: 10),
        SelectableText(story['body'] as String, style: context.text.bodyLarge!.copyWith(height: 1.55)),
        Wrap(children: [
          for (final source in (story['sources'] as List).cast<Json>())
            TextButton.icon(
              icon: const Icon(Icons.open_in_new, size: 15),
              onPressed: () => _open(source['url'] as String),
              label: Text([source['publisher'], (source['date'] as String).split('T').first].join(' · ')),
            ),
        ]),
      ],
      OutlinedButton(onPressed: () => context.go('/journal'), child: Text(tr('Toutes les éditions', 'All editions'))),
    ];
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
      title: Text(sportNames()[widget.sport] ?? 'PredVibe AI'),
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
          else if (widget.slug == null) ..._archive(data)
          else if (data.isNotEmpty) ..._article(data),
        ]);
      }),
    ))),
  );
}
