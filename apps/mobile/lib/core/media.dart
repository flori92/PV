import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'embed.dart';
import 'l10n.dart';
import 'posters.dart';
import 'state.dart';
import 'theme.dart';
import 'widgets.dart';

/// Carte dont le fond est la photo du match. Toujours en thème sombre : le texte reste lisible sur l'image.
class PhotoCard extends StatelessWidget {
  const PhotoCard(this.f, this.builder, {super.key, this.margin, this.onTap});
  final Fixture f;
  final WidgetBuilder builder;
  final EdgeInsets? margin;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Theme(
    data: buildTheme(Brightness.dark),
    child: Card(
      color: midnight,
      margin: margin,
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Positioned.fill(child: MatchPoster(f, caption: false, veils: const [LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xA60B1018), Color(0xD90B1018)])])),
        Material(type: MaterialType.transparency, child: InkWell(onTap: onTap, child: Builder(builder: builder))),
      ]),
    ),
  );
}

/// Décor de la page match : les photos du lieu et du duel se succèdent, un joueur de chaque club sur les côtés.
class MatchScene extends ConsumerStatefulWidget {
  const MatchScene(this.f, {super.key, required this.child});
  final Fixture f;
  final Widget child;
  @override
  ConsumerState<MatchScene> createState() => _MatchSceneState();
}

class _MatchSceneState extends ConsumerState<MatchScene> {
  int shown = 0;
  Timer? _next;

  @override
  void dispose() {
    _next?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.f, m = ref.watch(readProvider(query('match_media', {'p_id': f.id}))).value?.data as Json?;
    final photos = (m?['photos'] as List? ?? const []).cast<Json>(), still = MediaQuery.disableAnimationsOf(context);
    if (photos.length > 1 && !still) {
      _next ??= Timer.periodic(const Duration(seconds: 7), (_) => setState(() => shown++));
    } else {
      _next?.cancel();
      _next = null;
    }
    final photo = photos.isEmpty ? f.j['photo'] as Json? : photos[shown % photos.length];
    final home = m?['home_star'] as Json?, away = m?['away_star'] as Json?;
    // Un joueur seul en fond ferait doublon avec celui posé sur le côté.
    final scene = Fixture({...f.j, 'photo': photo?['kind'] == 'player' && home != null ? null : photo});
    final names = [if (photo?['kind'] != 'player') photo?['caption'], home?['caption'], away?['caption']].whereType<String>().where((s) => s.isNotEmpty).join(' · ');
    return Theme(
      data: buildTheme(Brightness.dark),
      child: ColoredBox(
        color: midnight,
        child: Stack(children: [
          Positioned.fill(child: AnimatedSwitcher(
            duration: still ? Duration.zero : const Duration(milliseconds: 900),
            child: MatchPoster(scene, key: ValueKey(photo?['url']), caption: false, drift: true),
          )),
          if (home != null) _Star(home, left: true),
          if (away != null) _Star(away, left: false),
          const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x330B1018), Color(0x4D0B1018), Color(0xCC0B1018), midnight], stops: [0, .35, .68, 1])))),
          Column(children: [
            // De la place au-dessus des écussons pour les visages ; rien sur les très petits écrans.
            SizedBox(height: (MediaQuery.sizeOf(context).height * (home == null && away == null ? .15 : .2) - 40).clamp(0, 140)),
            Material(type: MaterialType.transparency, child: Builder(builder: (_) => widget.child)),
            if (names.isNotEmpty) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 8), child: Text(names, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xCCF5F7FA), fontSize: 11))),
          ]),
        ]),
      ),
    );
  }
}

/// Portrait fondu dans le décor : opaque au bord, transparent vers le centre.
class _Star extends StatelessWidget {
  const _Star(this.star, {required this.left});
  final Json star;
  final bool left;
  @override
  Widget build(BuildContext context) => Positioned.fill(child: ExcludeSemantics(child: Align(
    alignment: left ? Alignment.centerLeft : Alignment.centerRight,
    child: SizedBox(
      width: (MediaQuery.sizeOf(context).width * .42).clamp(0, 260),
      height: double.infinity,
      child: ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => LinearGradient(begin: left ? Alignment.centerLeft : Alignment.centerRight, end: left ? Alignment.centerRight : Alignment.centerLeft, colors: const [Colors.white, Colors.white, Colors.transparent], stops: const [0, .55, 1]).createShader(r),
        child: CachedNetworkImage(imageUrl: photoUrl(star['url'] as String), fit: BoxFit.cover, alignment: Alignment.topCenter, placeholder: (_, _) => const SizedBox.expand(), errorWidget: (_, _, _) => const SizedBox.expand()),
      ),
    ),
  )));
}

/// [inApp] : la page s'ouvre par-dessus PredVibe sur Android et iOS, et se ferme d'un geste. Nouvel onglet sur le web.
Future<void> openLink(BuildContext context, String url, {bool inApp = false}) async {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return;
  try {
    if (await launchUrl(uri, mode: inApp ? LaunchMode.inAppBrowserView : LaunchMode.externalApplication)) return;
  } on Exception {
    // Message ci-dessous.
  }
  if (context.mounted) toast(context, tr('Ouverture impossible sur cet appareil.', 'Could not open this on your device.'));
}

/// Vidéo lue dans PredVibe. Certaines chaînes interdisent la lecture hors de YouTube : le bouton reste toujours là.
Future<void> playVideo(BuildContext context, String id, String title, {String? fixture}) => showDialog<void>(
  context: context,
  builder: (c) => Dialog(
    insetPadding: const EdgeInsets.all(12),
    clipBehavior: Clip.antiAlias,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 900),
      child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AspectRatio(aspectRatio: 16 / 9, child: YouTubeFrame(id)),
        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: c.text.titleSmall)),
        Padding(padding: const EdgeInsets.all(8), child: OverflowBar(alignment: MainAxisAlignment.end, children: [
          if (fixture != null) TextButton.icon(onPressed: () { Navigator.pop(c); context.push('/match/$fixture'); }, icon: const Icon(Icons.scoreboard_outlined, size: 16), label: Text(tr('Voir le match', 'See the match'))),
          TextButton.icon(onPressed: () => openLink(c, 'https://www.youtube.com/watch?v=$id', inApp: true), icon: const Icon(Icons.open_in_new, size: 16), label: Text(tr('Ouvrir dans YouTube', 'Open in YouTube'))),
          TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Fermer', 'Close'))),
        ])),
      ])),
    ),
  ),
);

/// Émission PredVibe en tête de l'accueil : annoncée 24 h avant, en direct à l'heure dite, retirée à la fin.
class LiveStage extends StatefulWidget {
  const LiveStage(this.show, {super.key});
  final Json show;
  @override
  State<LiveStage> createState() => _LiveStageState();
}

class _LiveStageState extends State<LiveStage> {
  Timer? _tick;
  bool playing = false;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 20), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.show, video = s['video'] as String?, title = s['title_$appLang'] as String;
    final start = localDate(s['starts_at'] as String), now = DateTime.now(), live = !start.isAfter(now);
    if (!localDate(s['ends_at'] as String).isAfter(now)) return const SizedBox.shrink();
    if (playing && live && video != null) {
      return Padding(padding: const EdgeInsets.only(bottom: 12), child: ClipRRect(borderRadius: BorderRadius.circular(18), child: AspectRatio(aspectRatio: 16 / 9, child: YouTubeFrame(video))));
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        button: live,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: Material(
            color: midnight,
            child: InkWell(
              onTap: !live ? null : () => video == null ? openLink(context, s['link'] as String, inApp: true) : setState(() => playing = true),
              child: AspectRatio(
                aspectRatio: 16 / 9,
                child: Stack(fit: StackFit.expand, children: [
                  if (video == null) Image.asset('assets/images/hero.webp', fit: BoxFit.cover)
                  else CachedNetworkImage(imageUrl: 'https://i.ytimg.com/vi/$video/hqdefault.jpg', fit: BoxFit.cover, errorWidget: (_, _, _) => Image.asset('assets/images/hero.webp', fit: BoxFit.cover)),
                  const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x330B1018), Color(0xE60B1018)]))),
                  if (live) const Center(child: DecoratedBox(decoration: BoxDecoration(color: lime, shape: BoxShape.circle), child: Padding(padding: EdgeInsets.all(10), child: Icon(Icons.play_arrow_rounded, color: midnight, size: 34)))),
                  Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    DecoratedBox(
                      decoration: BoxDecoration(color: live ? const Color(0xFFE5484D) : const Color(0xCC0B1018), borderRadius: BorderRadius.circular(8)),
                      child: Padding(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), child: Text(live ? tr('EN DIRECT', 'LIVE') : '${tr('Bientôt en direct', 'Live soon')} · ${dayLabel(start, short: true)} ${hour(start)}', style: context.text.labelMedium!.copyWith(color: Colors.white, fontWeight: FontWeight.w800))),
                    ),
                    const Spacer(),
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleLarge!.copyWith(color: Colors.white)),
                    if (video == null) Text(tr('À suivre sur TikTok', 'Watch on TikTok'), style: context.text.bodySmall!.copyWith(color: Colors.white)),
                  ])),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Vidéos des chaînes officielles. Rien si le serveur n'en a pas.
class VideoRail extends StatefulWidget {
  const VideoRail(this.videos, {super.key, this.title = ''});
  final List<Json> videos;

  /// Vide : titre par défaut. Null : aucun titre, la rubrique est déjà nommée au-dessus.
  final String? title;
  @override
  State<VideoRail> createState() => _VideoRailState();
}

class _VideoRailState extends State<VideoRail> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _move(int way) {
    final p = _scroll.position;
    _scroll.animateTo((p.pixels + way * p.viewportDimension * .8).clamp(0.0, p.maxScrollExtent), duration: const Duration(milliseconds: 280), curve: Curves.easeOut);
  }

  @override
  Widget build(BuildContext context) {
    final videos = widget.videos;
    if (videos.isEmpty) return const SizedBox.shrink();
    final wide = MediaQuery.sizeOf(context).width >= 700;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.title != null || wide) Row(children: [
        Expanded(child: widget.title == null ? const SizedBox() : SectionTitle(widget.title!.isEmpty ? tr('Vidéos officielles', 'Official videos') : widget.title!)),
        if (wide) ...[
          IconButton(tooltip: tr('Vidéos précédentes', 'Previous videos'), onPressed: () => _move(-1), icon: const Icon(Icons.chevron_left)),
          IconButton(tooltip: tr('Vidéos suivantes', 'More videos'), onPressed: () => _move(1), icon: const Icon(Icons.chevron_right)),
        ],
      ]),
      SizedBox(
        height: 136 + MediaQuery.textScalerOf(context).scale(58),
        child: ListView.separated(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          itemCount: videos.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (context, i) {
            final v = videos[i];
            return SizedBox(
              width: 226,
              child: Semantics(
                button: true,
                label: v['embed'] == false ? tr('Ouvrir dans YouTube', 'Open in YouTube') : tr('Lire la vidéo', 'Play video'),
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  margin: EdgeInsets.zero,
                  child: InkWell(
                    onTap: () => v['embed'] == false ? openLink(context, 'https://www.youtube.com/watch?v=${v['id']}', inApp: true) : playVideo(context, v['id'] as String, v['title'] as String, fixture: v['fixture'] as String?),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      SizedBox(height: 126, width: 226, child: Stack(fit: StackFit.expand, children: [
                        CachedNetworkImage(imageUrl: 'https://i.ytimg.com/vi/${v['id']}/mqdefault.jpg', fit: BoxFit.cover, errorWidget: (_, _, _) => const ColoredBox(color: midnight)),
                        Center(child: DecoratedBox(decoration: const BoxDecoration(color: Color(0xB30B1018), shape: BoxShape.circle), child: Padding(padding: const EdgeInsets.all(8), child: Icon(v['embed'] == false ? Icons.open_in_new : Icons.play_arrow_rounded, color: Colors.white, size: v['embed'] == false ? 22 : 28)))),
                      ])),
                      Expanded(child: Padding(padding: const EdgeInsets.fromLTRB(10, 6, 10, 2), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Flexible(child: Text(v['title'] as String, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.labelMedium)),
                        Text('${v['channel']} · ${ago(localDate(v['at'] as String))}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.text.bodySmall!.copyWith(fontSize: 11)),
                      ]))),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      const SizedBox(height: 12),
    ]);
  }
}

/// Explique la cible de l'annonce, critère par critère, et donne la main sur les annonces selon les habitudes.
Future<void> whyThisAd(BuildContext context, Json ad) => showDialog<void>(context: context, builder: (c) => AlertDialog(
  title: Text(tr('Pourquoi cette annonce ?', 'Why this ad?')),
  content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
    Text((ad['why'] as List? ?? const []).isEmpty ? tr('Elle s’adresse à tous les joueurs.', 'It is shown to every player.') : tr('L’annonceur a choisi :', 'The advertiser chose:')),
    for (final w in (ad['why'] as List? ?? const []).cast<String>()) Padding(padding: const EdgeInsets.only(top: 6), child: Text('• ${switch (w) {
      'country' => tr('ton pays déclaré', 'your stated country'),
      'city' => tr('ta ville déclarée', 'your stated city'),
      'sport' => tr('le sport affiché à l’écran', 'the sport on screen'),
      'team' => tr('une équipe du match affiché', 'a team in the match on screen'),
      'squad' => tr('cette ligue', 'this league'),
      'habit_sport' => tr('les sports que tu joues', 'sports you play'),
      'habit_team' => tr('les équipes que tu suis', 'teams you follow'),
      _ => tr('tes ligues', 'your leagues'),
    }}')),
    const SizedBox(height: 12),
    const AdConsentTile(),
  ])),
  actions: [TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Fermer', 'Close')))],
));

/// Accord pour les annonces selon les habitudes. Désactivé tant que le joueur n'a rien choisi.
class AdConsentTile extends ConsumerWidget {
  const AdConsentTile({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = (ref.watch(readProvider(query('ad_consent'))).value?.data as Json?)?['personal'] == true;
    final hide = (ref.watch(readProvider(query('ad_consent'))).value?.data as Json?)?['hide_gambling'] == true;
    return Column(mainAxisSize: MainAxisSize.min, children: [SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: on,
      onChanged: (v) => guard(context, () => ref.send('set_ad_consent', {'p_personal': v})),
      title: Text(tr('Annonces selon mes habitudes', 'Ads based on my activity')),
      subtitle: Text(tr('Sports joués, équipes suivies et ligues, dans PredVibe seulement. Rien n’est transmis aux annonceurs.', 'Sports you play, teams you follow and your leagues, inside PredVibe only. Nothing is passed on to advertisers.')),
    ), SwitchListTile(
      contentPadding: EdgeInsets.zero,
      value: hide,
      onChanged: (v) => guard(context, () => ref.send('set_hide_gambling', {'p_hide': v})),
      title: Text(tr('Masquer les annonces de paris', 'Hide betting ads')),
      subtitle: Text(tr('Jamais affichées non plus pendant une pause.', 'Never shown during a break either.')),
    )]);
  }
}

/// Emplacement publicitaire : vide tant que la régie du back-office est éteinte.
/// Jamais à côté d'un choix de pronostic ni d'un bulletin ; toujours marqué « Publicité ».
class AdSlot extends ConsumerStatefulWidget {
  const AdSlot(this.placement, {super.key, this.context = const {}});
  final String placement;

  /// Ce que montre l'écran : sport, équipes, ligue. Sert au ciblage sans rien savoir du joueur.
  final Json context;
  @override
  ConsumerState<AdSlot> createState() => _AdSlotState();
}

class _AdSlotState extends ConsumerState<AdSlot> {
  Json? ad;

  @override
  void initState() {
    super.initState();
    _load();
  }

  // Appel direct : un envoi ordinaire rechargerait toute la page, donc une autre annonce.
  Future<dynamic> _rpc(String fn, Json args) async {
    try {
      return await ref.read(backendProvider).rpc(fn, args);
    } on Exception {
      return null; // Une annonce absente ne doit jamais gêner le jeu.
    }
  }

  Future<void> _load() async {
    final a = await _rpc('pick_ad', {'p_placement': widget.placement, 'p_context': widget.context});
    if (a is! Json || !mounted) return;
    setState(() => ad = a);
    unawaited(_rpc('ad_event', {'p_id': a['id'], 'p_click': false}));
  }

  @override
  Widget build(BuildContext context) {
    final a = ad;
    if (a == null) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          unawaited(_rpc('ad_event', {'p_id': a['id'], 'p_click': true}));
          openLink(context, a['link'] as String);
        },
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(padding: const EdgeInsets.fromLTRB(12, 2, 0, 0), child: Row(children: [
            Expanded(child: Text('${tr('Publicité', 'Advertisement')} · ${a['advertiser']}${a['gambling'] == true ? tr(' · 18+ · Jouer comporte des risques', ' · 18+ · Gambling involves risks') : ''}', style: context.text.bodySmall)),
            IconButton(tooltip: tr('Pourquoi cette annonce ?', 'Why this ad?'), icon: const Icon(Icons.info_outline, size: 18), onPressed: () => whyThisAd(context, a)),
          ])),
          if (a['image'] is String) AspectRatio(aspectRatio: 2, child: CachedNetworkImage(imageUrl: a['image'] as String, fit: BoxFit.cover, errorWidget: (_, _, _) => const SizedBox())),
          ListTile(title: Text(a['title_$appLang'] as String), subtitle: (a['body_$appLang'] as String).isEmpty ? null : Text(a['body_$appLang'] as String), trailing: const Icon(Icons.open_in_new, size: 18)),
        ]),
      ),
    );
  }
}
