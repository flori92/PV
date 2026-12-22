import 'dart:async';
import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/posters.dart';
import '../core/theme.dart';
import '../core/widgets.dart';
import 'hero_kit.dart';

/// Carrousel éditorial de l'accueil, 1 à 5 cartes choisies par le serveur.
/// L'affiche du jour oppose les deux écussons devant une vraie photo du stade qui reçoit.
class HeroCarousel extends ConsumerStatefulWidget {
  const HeroCarousel(this.cards, {super.key});
  final List<Json> cards;
  @override
  ConsumerState<HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends ConsumerState<HeroCarousel> {
  final _page = PageController();
  Timer? _auto;
  int at = 0;

  void _schedule() {
    _auto?.cancel();
    final still = MediaQuery.disableAnimationsOf(context) || MediaQuery.accessibleNavigationOf(context) || !ref.read(settingsProvider).autoplay;
    if (still || widget.cards.length < 2) return;
    _auto = Timer.periodic(const Duration(seconds: 7), (_) {
      if (_page.hasClients && ModalRoute.of(context)?.isCurrent != false) _page.animateToPage((at + 1) % widget.cards.length, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(HeroCarousel old) {
    super.didUpdateWidget(old);
    if (at >= widget.cards.length) at = 0;
    _schedule();
  }

  @override
  void dispose() {
    _auto?.cancel();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(settingsProvider, (_, _) => _schedule());
    final scale = MediaQuery.textScalerOf(context).scale(1), n = widget.cards.length;
    if (n == 0) return const SizedBox.shrink();
    return Column(children: [
      SizedBox(
        height: 262 * scale.clamp(1, 2.2),
        // Un doigt posé arrête le défilement ; il reprend après l'interaction.
        child: Listener(
          onPointerDown: (_) => _auto?.cancel(), onPointerUp: (_) => _schedule(), onPointerCancel: (_) => _schedule(),
          child: PageView.builder(controller: _page, itemCount: n, onPageChanged: (i) => setState(() => at = i), itemBuilder: (context, i) => Semantics(
            label: n > 1 ? tr('Carte ${i + 1} sur $n', 'Card ${i + 1} of $n') : null, container: true, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 1), child: _HeroCard(widget.cards[i])))),
        ),
      ),
      if (n > 1) SizedBox(height: 32, child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [for (var i = 0; i < n; i++) ExcludeSemantics(child: AnimatedContainer(
        duration: const Duration(milliseconds: 200), margin: const EdgeInsets.symmetric(horizontal: 3), width: i == at ? 20 : 7, height: 7, decoration: BoxDecoration(color: i == at ? context.pv.accent : context.pv.line, borderRadius: BorderRadius.circular(4))))])),
    ]);
  }
}

class _HeroCard extends ConsumerWidget {
  const _HeroCard(this.c);
  final Json c;

  String _in(DateTime k) {
    final remaining = k.difference(DateTime.now());
    if (remaining <= Duration.zero) return tr('En attente de mise à jour', 'Scheduled start has passed');
    final m = remaining.inMinutes;
    if (m < 60) return tr('dans ${max(1, m)} min', 'in ${max(1, m)} min');
    if (m < 1440) return tr('dans ${m ~/ 60} h', 'in ${m ~/ 60} h');
    return tr('dans ${plural(m ~/ 1440, 'jour', 'jours', '', '')}', 'in ${plural(m ~/ 1440, '', '', 'day', 'days')}');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.text, f = c['fixture'] == null ? null : Fixture(c['fixture'] as Json), done = c['done'] as int? ?? 0, open = c['open'] as int? ?? 0;
    f?.watchExpiry(ref);
    final (String tag, String title, String sub, String cta) = switch (c['kind']) {
      'live' => (f!.liveLabel, '${f.home} – ${f.away}', '${f.competition}${f.liveDetail.isEmpty ? '' : ' · ${f.liveDetail}'}', tr('Suivre le match', 'Follow the match')),
      'match' => (tr('À la une · ${f!.competition}', 'Featured · ${f.competition}'), '${f.home} – ${f.away}', '${dayLabel(f.kickoff)}, ${hour(f.kickoff)} · ${_in(f.kickoff)}', tr('Voir la rencontre', 'See the match')),
      'rank' => ('VibeRank', done >= open ? tr('Tes scores sont prêts', 'Your scores are in') : tr('Donne tes scores de la semaine', 'Call this week’s scores'), tr('$done sur $open renseignés · Gratuit, sans jetons', '$done of $open filled in · Free, no tokens'), done >= open ? tr('Voir le classement', 'See the table') : tr('Pronostiquer', 'Make picks')),
      'squad' => (tr('Ta ligue', 'Your league'), c['title_$appLang'] as String, plural(c['members'] as int, 'membre', 'membres', 'member', 'members'), tr('Ouvrir la ligue', 'Open the league')),
      'custom' => ('PredVibe', c['title_$appLang'] as String, c['subtitle_$appLang'] as String? ?? '', tr('Découvrir', 'Discover')),
      _ => ('PredVibe', tr('Le sport, entre amis', 'Sport, with friends'), tr('Crée ta ligue et invite avec un simple code.', 'Start a league and invite with one code.'), tr('Créer une ligue', 'Create a league')),
    };
    final live = c['kind'] == 'live';
    if (c['kind'] == 'match' && f != null && f.open && f.oddsId != null && f.odds.isNotEmpty) {
      final home = kitFor(f.home).primary, away = kitFor(f.away).primary;
      return ClipRRect(borderRadius: BorderRadius.circular(18), child: Material(color: midnight, child: Stack(fit: StackFit.expand, children: [
        // Les couleurs des deux clubs gagnent les bords ; le stade reste visible au centre.
        MatchPoster(f, drift: true, veils: [
          LinearGradient(colors: [home.withValues(alpha: .28), home.withValues(alpha: 0), away.withValues(alpha: 0), away.withValues(alpha: .28)], stops: const [0, .35, .65, 1]),
          const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x4D0B1018), Color(0x1A0B1018), Color(0x990B1018), Color(0xE60B1018)], stops: [0, .28, .6, 1]),
        ]),
        Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(child: InkWell(onTap: () => context.push('/match/${f.id}'), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Align(alignment: Alignment.centerLeft, child: Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: const Color(0xB30B1018), borderRadius: BorderRadius.circular(8), border: Border.all(color: lime)),
              child: Text(tr('AFFICHE DU JOUR', 'MATCH OF THE DAY'), style: t.labelMedium!.copyWith(color: lime, fontWeight: FontWeight.w800, letterSpacing: .8)))),
            Expanded(child: HeroDuel(home: f.home, away: f.away, homeLogo: f.homeLogo, awayLogo: f.awayLogo)),
            Text('${f.competition} · ${dayLabel(f.kickoff)} ${hour(f.kickoff)}', textAlign: TextAlign.center, style: t.labelLarge!.copyWith(color: ice, fontStyle: FontStyle.italic), maxLines: 1, overflow: TextOverflow.ellipsis),
            _LastMeeting(f.id),
          ]))),
          const SizedBox(height: 8), MatchChoices(f, names: true),
        ])),
      ])));
    }
    return Semantics(button: true, child: ClipRRect(borderRadius: BorderRadius.circular(12), child: Material(color: midnight, child: InkWell(onTap: () => context.push(c['route'] as String), child: Stack(fit: StackFit.expand, children: [
      ExcludeSemantics(child: c['image'] is String
          ? CachedNetworkImage(imageUrl: c['image'] as String, fit: BoxFit.cover, errorWidget: (_, _, _) => Image.asset('assets/images/hero.webp', fit: BoxFit.cover))
          : f != null ? MatchPoster(f)
          : c['asset'] == 'football' || c['asset'] == 'brand'
          ? Image.asset('assets/images/hero.webp', fit: BoxFit.cover, alignment: const Alignment(1, -.3), errorBuilder: (_, _, _) => const CustomPaint(painter: FieldPainter('football')))
          : CustomPaint(painter: FieldPainter(c['asset'] as String))),
      const DecoratedBox(decoration: BoxDecoration(gradient: LinearGradient(colors: [Color(0xF50B1018), Color(0xE60B1018), Color(0x400B1018)], stops: [0, .55, 1]))),
      Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [if (live && f!.fresh) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.circle, size: 9, color: Color(0xFFFF6B5E))), if (f != null && !live) Padding(padding: const EdgeInsets.only(right: 6), child: Icon(sportIcon(f.sport), size: 15, color: lime)),
          Expanded(child: Text(tag, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.labelMedium!.copyWith(color: lime)))]),
        const SizedBox(height: 8),
        Expanded(child: LayoutBuilder(builder: (context, box) => Align(alignment: Alignment.topLeft, child: SizedBox(width: min(box.maxWidth, f == null ? 260 : 400), child: f == null
          ? Text(title, style: t.headlineSmall!.copyWith(color: ice), overflow: TextOverflow.fade)
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [for (final (n, s, logo) in [(f.home, f.homeScore, f.homeLogo), (f.away, f.awayScore, f.awayLogo)]) Flexible(child: Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(children: [
              Crest(n, size: 28, logo: logo), const SizedBox(width: 10), Expanded(child: Text(n, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleLarge!.copyWith(color: ice))), if (live) Text(s == null ? '–' : '$s', style: t.headlineSmall!.copyWith(color: ice, fontFeatures: tabular))])))]))))),
        Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodyMedium!.copyWith(color: const Color(0xFFD5DCE6))),
        const SizedBox(height: 10),
        ExcludeSemantics(child: Container(padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9), decoration: BoxDecoration(color: lime, borderRadius: BorderRadius.circular(10)), child: Text(cta, style: t.labelLarge!.copyWith(color: midnight)))),
      ])),
    ])))));
  }
}

/// Dernière confrontation de la saison, lue avec la fiche du match. Rien si elles ne se sont pas encore affrontées.
class _LastMeeting extends ConsumerWidget {
  const _LastMeeting(this.id);
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = ref.watch(readProvider(query('get_fixture', {'p_id': id}))).value?.data;
    final last = d is Json ? (d['h2h'] as List?)?.cast<Json>().firstOrNull : null;
    if (last == null) return const SizedBox.shrink();
    return Text(
      '${tr('Dernier duel', 'Last meeting')} : ${last['home']} ${last['home_score']}–${last['away_score']} ${last['away']}',
      textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis,
      style: context.text.labelMedium!.copyWith(color: const Color(0xFFD5DCE6), fontFeatures: tabular),
    );
  }
}

/// Bandeaux programmés depuis le back-office : un message à la fois, le suivant toutes les 6 secondes.
/// Avec les animations réduites, rien ne change seul : toucher le compteur passe au suivant.
class AnnouncementBar extends StatefulWidget {
  const AnnouncementBar(this.items, {super.key});
  final List<Json> items;
  @override
  State<AnnouncementBar> createState() => _AnnouncementBarState();
}

class _AnnouncementBarState extends State<AnnouncementBar> {
  int i = 0;
  Timer? timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    timer?.cancel();
    if (widget.items.length > 1 && !MediaQuery.disableAnimationsOf(context)) {
      timer = Timer.periodic(const Duration(seconds: 6), (_) => setState(() => i++));
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.items.length, a = widget.items[i % n], route = a['route'] as String?;
    final (icon, bg, fg) = switch (a['tone']) {
      'alert' => (Icons.warning_amber_rounded, const Color(0xFF5A1F1A), const Color(0xFFFFD9D3)),
      'event' => (Icons.campaign_outlined, context.pv.raised, context.pv.accent),
      _ => (Icons.info_outline, context.pv.card, context.text.bodyMedium!.color!),
    };
    return Semantics(container: true, child: Material(color: bg, borderRadius: BorderRadius.circular(12), child: InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: route == null ? null : () => context.push(route),
      child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Padding(padding: const EdgeInsets.fromLTRB(14, 8, 6, 8), child: Row(children: [
        Icon(icon, size: 20, color: fg), const SizedBox(width: 10),
        Expanded(child: AnimatedSwitcher(duration: const Duration(milliseconds: 350), child: Text(a['text_$appLang'] as String, key: ValueKey(i % n), maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.bodyMedium!.copyWith(color: fg, fontWeight: FontWeight.w600)))),
        if (n > 1) TextButton(onPressed: () => setState(() => i++), style: TextButton.styleFrom(foregroundColor: fg, minimumSize: const Size(48, 40)), child: Text('${i % n + 1}/$n', semanticsLabel: tr('Message suivant', 'Next message'))),
        if (route != null) Icon(Icons.chevron_right, color: fg),
      ]))),
    )));
  }
}

/// Terrain stylisé propre à chaque sport : aucun droit d'image, quelques octets.
class FieldPainter extends CustomPainter {
  const FieldPainter(this.sport);
  final String sport;

  @override
  void paint(Canvas c, Size s) {
    final (a, b, l) = switch (sport) {
      'basketball' => (const Color(0xFF8A4A1E), const Color(0xFF3A1D0B), const Color(0xFFFFD9B0)), 'rugby' => (const Color(0xFF1E6B3A), const Color(0xFF0B2A17), const Color(0xFFD8FFE4)),
      'volleyball' => (const Color(0xFFB8642A), const Color(0xFF3B1E0E), const Color(0xFFFFE9D2)),
      'handball' => (const Color(0xFF1F5E8C), const Color(0xFF0A2238), const Color(0xFFCFEBFF)), 'hockey' => (const Color(0xFF6FA6C9), const Color(0xFF17364D), const Color(0xFFFFFFFF)),
      'nfl' => (const Color(0xFF2A6A2F), const Color(0xFF0D2A10), const Color(0xFFFFFFFF)), 'baseball' => (const Color(0xFF8C5A2B), const Color(0xFF2A4A1D), const Color(0xFFFFF1DC)), _ => (const Color(0xFF1D7A3C), const Color(0xFF0B2A17), const Color(0xFFE2FFE9)),
    };
    final r = Offset.zero & s;
    c.drawRect(r, Paint()..shader = RadialGradient(center: const Alignment(.8, -.2), radius: 1.2, colors: [a, b]).createShader(r));
    final p = Paint()..color = l.withValues(alpha: .55)..style = PaintingStyle.stroke..strokeWidth = 3, w = s.width, h = s.height;
    c.save();
    c.clipRect(r);
    switch (sport) {
      case 'basketball':
        c.drawCircle(Offset(w, h * .5), h * .75, p);
        c.drawRect(Rect.fromLTRB(w * .78, h * .28, w + 4, h * .72), p);
        c.drawCircle(Offset(w * .78, h * .5), h * .22, p);
      case 'nfl':
        for (var x = .4; x < 1.05; x += .1) { c.drawLine(Offset(w * x, 0), Offset(w * (x - .08), h), p); }
      case 'rugby':
        c.drawLine(Offset(w * .74, h), Offset(w * .74, h * .1), p..strokeWidth = 5);
        c.drawLine(Offset(w * .92, h), Offset(w * .92, h * .1), p);
        c.drawLine(Offset(w * .74, h * .55), Offset(w * .92, h * .55), p);
      case 'baseball':
        c.drawPath(Path()..moveTo(w * .8, h * .9)..lineTo(w * .98, h * .5)..lineTo(w * .8, h * .1)..lineTo(w * .62, h * .5)..close(), p);
      case 'hockey':
        c.drawLine(Offset(w * .62, 0), Offset(w * .62, h), p..color = const Color(0x99E0483E)..strokeWidth = 6);
        c.drawCircle(Offset(w * .85, h * .5), h * .28, p..color = const Color(0x991F55A8));
      case 'volleyball':
        c.drawRect(Rect.fromLTRB(w * .56, h * .12, w * .98, h * .88), p);
        c.drawLine(Offset(w * .77, h * .04), Offset(w * .77, h * .96), p..strokeWidth = 6);
      case 'handball':
        c.drawArc(Rect.fromCircle(center: Offset(w, h * .5), radius: h * .55), pi / 2, pi, false, p);
        c.drawArc(Rect.fromCircle(center: Offset(w, h * .5), radius: h * .85), pi / 2, pi, false, p..strokeWidth = 2);
      default:
        c.drawCircle(Offset(w * .8, h * .5), h * .3, p);
        c.drawLine(Offset(w * .8, 0), Offset(w * .8, h), p);
    }
    c.restore();
  }

  @override
  bool shouldRepaint(FieldPainter o) => o.sport != sport;
}
