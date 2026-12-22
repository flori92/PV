import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import 'api.dart' show Json;
import 'state.dart';
import 'photo_catalog.dart';

const posterSports = {
  'football',
  'basketball',
  'tennis',
  'cricket',
  'motorsport',
  'fighting',
  'boxing',
  'rugby',
  'nfl',
  'baseball',
  'athletics',
  'cycling',
  'handball',
  'volleyball',
  'hockey',
  'golf',
  'esports',
};

// Neutral editorial illustrations, or reviewed archive photography for the home club.
String posterName(Fixture f) {
  if (f.sport != 'football') {
    return posterSports.contains(f.sport) ? f.sport : 'football-alt';
  }
  final team = f.home.trim().toLowerCase();
  if (clubPhotos.containsKey(team)) return clubPhotos[team]!;
  if ([
    'chelsea',
    'chelsea fc',
    'al-hilal',
    'al hilal',
    'everton',
    'fc porto',
    'porto',
  ].contains(team)) {
    return 'football';
  }
  if ([
    'athletic club',
    'athletic bilbao',
    'rio ave',
    'arsenal',
    'liverpool',
  ].contains(team)) {
    return 'football-alt';
  }
  final sum = f.id.codeUnits.fold<int>(17, (h, c) => (h * 31 + c) % 65521);
  return sum.isEven ? 'football' : 'football-alt';
}

Color competitionAccent(Fixture f) {
  const league = {
    'Premier League': 0xff8a94a6,
    'La Liga': 0xffff724c,
    'Ligue 1': 0xff48abff,
    'Bundesliga': 0xffff556b,
    'Serie A': 0xff438bff,
    'Primeira Liga': 0xff2edcb8,
    'Süper Lig': 0xffe14656,
    'Saudi Pro League': 0xff37da87,
  };
  return Color(
    league[f.competition] ??
        switch (f.sport) {
          'basketball' => 0xffff833f,
          'tennis' => 0xffc7ef40,
          'hockey' => 0xff58c1ff,
          'fighting' || 'boxing' => 0xffff596c,
          'rugby' || 'cricket' => 0xff36dca3,
          'nfl' || 'esports' => 0xff8a94a6,
          _ => 0xff96c2ff,
        },
  );
}

/// Photo choisie par le serveur : un duel passé, un joueur ou le stade qui reçoit.
/// Nos fichiers sont servis par notre site : même origine sur le web, adresse publique dans les apps.
String photoUrl(String url) {
  const site = String.fromEnvironment('PV_APP_URL', defaultValue: 'https://app.predvibe.app');
  if (!url.startsWith('/')) return url;
  return kIsWeb ? Uri.base.resolve(url).toString() : '$site$url';
}

class MatchPoster extends StatelessWidget {
  const MatchPoster(this.fixture, {super.key, this.drift = false, this.veils = const [], this.caption = true});
  final Fixture fixture;

  /// Nom du lieu en haut à droite ; inutile sur les cartes compactes.
  final bool caption;

  /// Voiles posés sur la photo mais sous la légende, qui reste nette.
  final List<Gradient> veils;

  /// Lent travelling avant, pour l'affiche du jour. Coupé si les animations sont réduites.
  final bool drift;

  @override
  Widget build(BuildContext context) {
    final name = posterName(fixture), photo = fixture.j['photo'] as Json?;
    final place = photo == null ? clubPlaces[name] : photo['caption'] as String?;
    final icon = switch (photo?['kind']) { 'match' => Icons.history, 'player' => Icons.person_outline, _ => Icons.stadium_outlined };
    Widget drawn() => Image.asset(
      'assets/images/poster-$name.webp',
      fit: BoxFit.cover,
      alignment: Alignment.topCenter,
      gaplessPlayback: false,
      errorBuilder: (_, _, _) => ColoredBox(color: Color.alphaBlend(competitionAccent(fixture).withValues(alpha: .28), const Color(0xff08101b))),
    );
    // Hors ligne ou en attendant la photo : l'affiche embarquée du sport.
    Widget image = photo == null
        ? drawn()
        : photo['kind'] == 'player'
        // Un portrait en hauteur, fondu dans l'affiche du sport plutôt que coupé au milieu du visage.
        ? Stack(fit: StackFit.expand, children: [
            drawn(),
            // Sur le bord droit, fondu, sans jamais dépasser 260 px : le portrait ne doit pas couvrir les écussons.
            Align(alignment: Alignment.centerRight, child: LayoutBuilder(builder: (context, box) => SizedBox(width: (box.maxWidth * .42).clamp(0, 260), height: double.infinity, child: Opacity(opacity: .7, child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(colors: [Colors.transparent, Colors.white], stops: [0, .45]).createShader(r),
              child: CachedNetworkImage(imageUrl: photoUrl(photo['url'] as String), fit: BoxFit.cover, alignment: Alignment.topCenter, placeholder: (_, _) => const SizedBox.expand(), errorWidget: (_, _, _) => const SizedBox.expand()),
            ))))),
          ])
        : CachedNetworkImage(imageUrl: photoUrl(photo['url'] as String), fit: BoxFit.cover, placeholder: (_, _) => drawn(), errorWidget: (_, _, _) => drawn());
    if (drift && !MediaQuery.disableAnimationsOf(context)) {
      image = TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 1.12),
        duration: const Duration(seconds: 14),
        curve: Curves.easeInOut,
        builder: (_, zoom, child) => Transform.scale(scale: zoom, child: child),
        child: image,
      );
    }
    return ExcludeSemantics(
      child: ClipRect(child: Stack(fit: StackFit.expand, children: [
        image,
        for (final g in veils) DecoratedBox(decoration: BoxDecoration(gradient: g)),
        if (caption && place != null && place.isNotEmpty)
          Positioned(
            top: 8,
            right: 8,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 170),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), color: const Color(0xB30B1018)),
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 7),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 12, color: Colors.white),
                const SizedBox(width: 4),
                Flexible(child: Text(place, textScaler: TextScaler.noScaling, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w600))),
              ]),
            ),
          ),
      ])),
    );
  }
}

const clubPlaces = {
  'stamford-3': 'Stamford Bridge',
  'emirates-6': 'Emirates Stadium',
  'estadio-1': 'Estádio da Luz',
  'san-6': 'San Mamés',
  'anfield-4': 'Anfield',
  'santiago-1': 'Santiago-Bernabéu',
  'paris-4': 'Parc des Princes',
  'old-0': 'Old Trafford',
  'fc-5': 'Estádio do Dragão',
};

// Simplified club colours. No sponsor, badge or claim about the kit worn today.
const shirtColours = <String, (int, int)>{
  'stamford-3': (0xff194bcd, 0xffffffff),
  'emirates-6': (0xffd51d35, 0xffffffff),
  'estadio-1': (0xffd82332, 0xffffffff),
  'san-6': (0xffe2293b, 0xffffffff),
  'anfield-4': (0xffb71630, 0xfff0d7b1),
  'santiago-1': (0xfff9f8ff, 0xffc39942),
  'paris-4': (0xff16265b, 0xffe51b42),
  'old-0': (0xffd31e2a, 0xff14151e),
  'fc-5': (0xff1849b4, 0xffffffff),
};

class ClubShirt extends StatelessWidget {
  const ClubShirt(this.name, {super.key});
  final String name;
  @override
  Widget build(BuildContext context) {
    final code = clubPhotos[name.toLowerCase().trim()];
    final kit = shirtColours[code];
    if (kit == null) return const SizedBox.shrink();
    return CustomPaint(size: const Size(46, 42), painter: _Shirt(kit, code!));
  }
}

class _Shirt extends CustomPainter {
  const _Shirt(this.colours, this.code);
  final (int, int) colours;
  final String code;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48, size.height / 44);
    final path = Path()
      ..moveTo(16, 3)
      ..lineTo(6, 7)
      ..lineTo(1, 18)
      ..lineTo(9, 22)
      ..lineTo(12, 17)
      ..lineTo(12, 41)
      ..lineTo(36, 41)
      ..lineTo(36, 17)
      ..lineTo(39, 22)
      ..lineTo(47, 18)
      ..lineTo(42, 7)
      ..lineTo(32, 3)
      ..quadraticBezierTo(24, 12, 16, 3)
      ..close();
    canvas.drawShadow(path, Colors.black, 5, true);
    canvas.drawPath(path, Paint()..color = Color(colours.$1));
    canvas.save();
    canvas.clipPath(path);
    final trim = Paint()..color = Color(colours.$2);
    if (code == 'san-6' || code == 'fc-5') {
      for (final x in [14.0, 22.0, 30.0]) {
        canvas.drawRect(Rect.fromLTWH(x, 0, 4, 42), trim);
      }
    } else if (code == 'paris-4') {
      canvas.drawRect(const Rect.fromLTWH(21, 2, 6, 40), trim);
    } else if (code == 'emirates-6') {
      canvas.drawRect(const Rect.fromLTWH(0, 0, 12, 24), trim);
      canvas.drawRect(const Rect.fromLTWH(36, 0, 12, 24), trim);
    }
    canvas.drawPath(
      Path()
        ..moveTo(16, 3)
        ..quadraticBezierTo(24, 15, 32, 3),
      trim
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 48, 44),
      Paint()
        ..shader = const LinearGradient(
          colors: [
            Colors.black38,
            Colors.transparent,
            Colors.white12,
            Colors.black26,
          ],
        ).createShader(const Rect.fromLTWH(0, 0, 48, 44)),
    );
    canvas.restore();
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white70
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.1
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Shirt old) => old.code != code || old.colours != colours;
}
