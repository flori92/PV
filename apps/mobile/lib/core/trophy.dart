import 'dart:math';

import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'theme.dart';

const trophyCodes = ['analyst', 'sniper', 'captain', 'champion', 'fairplay', 'explorer'];

/// Médaille dessinée pour chaque trophée : forme, teinte et symbole propres. Grisée tant qu'elle n'est pas gagnée.
class TrophyIcon extends StatelessWidget {
  const TrophyIcon(this.code, {super.key, this.earned = true, this.size = 72});
  final String code;
  final bool earned;
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    image: true, label: '${trophyName(code)}, ${earned ? tr('obtenu', 'earned') : tr('à débloquer', 'locked')}',
    child: CustomPaint(size: Size.square(size), painter: _TrophyPainter(code, earned, context.pv)),
  );
}

class _TrophyPainter extends CustomPainter {
  _TrophyPainter(this.code, this.earned, this.pv);
  final String code;
  final bool earned;
  final Pv pv;

  static const _tints = {
    'analyst': (Color(0xFF8DBBFF), Color(0xFF1E4FA3)), 'sniper': (Color(0xFFFFA08C), Color(0xFFA62B22)), 'captain': (Color(0xFFBBA6FF), Color(0xFF5733E0)),
    'champion': (Color(0xFFFFE08A), Color(0xFFB07A17)), 'fairplay': (Color(0xFF8CE8B0), Color(0xFF12703A)), 'explorer': (Color(0xFF8FE3EA), Color(0xFF12656D)),
  };

  static Path _poly(int n, double r, {double turn = -pi / 2, double? inner}) {
    final p = Path(), k = inner == null ? n : n * 2;
    for (var i = 0; i < k; i++) {
      final a = turn + 2 * pi * i / k, q = inner != null && i.isOdd ? inner : r;
      i == 0 ? p.moveTo(q * cos(a), q * sin(a)) : p.lineTo(q * cos(a), q * sin(a));
    }
    return p..close();
  }

  @override
  void paint(Canvas c, Size s) {
    c.translate(s.width / 2, s.height / 2);
    c.scale(s.width / 100);
    var (hi, lo) = _tints[code] ?? (pv.raised, pv.muted);
    if (!earned) (hi, lo) = (pv.raised, pv.line);
    final ink = earned ? Colors.white : pv.muted;

    // Rubans, derrière la médaille
    if (code != 'champion') {
      for (final x in const [-1.0, 1.0]) {
        c.drawPath(Path()..moveTo(x * 8, 22)..lineTo(x * 30, 18)..lineTo(x * 34, 48)..lineTo(x * 22, 41)..lineTo(x * 13, 48)..close(), Paint()..color = earned ? Color.lerp(lo, Colors.black, .25)! : pv.line);
      }
    }
    final shape = switch (code) {
      'analyst' => _poly(6, 40), 'sniper' => Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: 37)),
      'captain' => Path()..moveTo(-33, -32)..quadraticBezierTo(0, -44, 33, -32)..lineTo(33, 4)..quadraticBezierTo(30, 28, 0, 40)..quadraticBezierTo(-30, 28, -33, 4)..close(),
      'champion' => _poly(12, 44, inner: 37), 'fairplay' => _poly(8, 40, turn: pi / 8), _ => _poly(4, 45),
    };
    final rect = Rect.fromCircle(center: Offset.zero, radius: 45);
    c.drawPath(shape, Paint()..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [hi, lo]).createShader(rect));
    c.save();
    c.scale(.82);
    c.drawPath(shape, Paint()..color = earned ? Color.lerp(lo, Colors.black, .18)! : pv.card);
    c.restore();

    final fill = Paint()..color = ink, line = Paint()..color = ink..style = PaintingStyle.stroke..strokeWidth = 4.5..strokeCap = StrokeCap.round..strokeJoin = StrokeJoin.round;
    switch (code) {
      case 'analyst': // barres et tendance
        for (final (x, h) in const [(-17.0, 10.0), (-5.0, 17.0), (7.0, 25.0)]) {
          c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 17 - h, 8, h), const Radius.circular(1.5)), fill);
        }
        c.drawPath(Path()..moveTo(-18, -5)..lineTo(-4, -12)..lineTo(4, -9)..lineTo(19, -20), line..strokeWidth = 3.5);
      case 'sniper': // cible
        c.drawCircle(Offset.zero, 17, line);
        c.drawCircle(Offset.zero, 5, fill);
        for (var i = 0; i < 4; i++) {
          final d = Offset.fromDirection(i * pi / 2);
          c.drawLine(d * 13, d * 24, line);
        }
      case 'captain': // brassard
        c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-21, -17, 42, 30), const Radius.circular(6)), line);
        c.drawArc(Rect.fromCircle(center: const Offset(0, -2), radius: 8.5), pi * .28, pi * 1.44, false, line);
      case 'champion': // coupe
        c.drawPath(Path()..moveTo(-13, -21)..lineTo(13, -21)..quadraticBezierTo(13, 5, 0, 7)..quadraticBezierTo(-13, 5, -13, -21)..close(), fill);
        c.drawArc(const Rect.fromLTWH(-22, -18, 18, 17), pi * .5, pi, false, line..strokeWidth = 3.5);
        c.drawArc(const Rect.fromLTWH(4, -18, 18, 17), -pi * .5, pi, false, line);
        c.drawRect(const Rect.fromLTWH(-2.5, 5, 5, 9), fill);
        c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-12, 14, 24, 6), const Radius.circular(2)), fill);
      case 'fairplay': // main levée
        for (final (x, y) in const [(-13.0, -9.0), (-5.0, -17.0), (3.0, -17.0), (11.0, -11.0)]) {
          c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTRB(x, y, x + 6.2, 8), const Radius.circular(3.1)), fill);
        }
        c.drawPath(Path()..moveTo(-13, 2)..lineTo(17.2, 2)..lineTo(17.2, 7)..quadraticBezierTo(16, 20, 3, 21)..quadraticBezierTo(-6, 20, -11, 14)..lineTo(-21, 3)..quadraticBezierTo(-19, -2, -13, 2)..close(), fill);
      default: // boussole
        c.drawCircle(Offset.zero, 19, line..strokeWidth = 4);
        c.drawPath(Path()..moveTo(9, -9)..lineTo(3, 4)..lineTo(-9, 9)..lineTo(-3, -4)..close(), fill);
    }
    if (!earned) {
      c.drawCircle(const Offset(29, 29), 14, Paint()..color = pv.card);
      c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(21.5, 27, 15, 11), const Radius.circular(2.5)), fill);
      c.drawArc(const Rect.fromLTWH(24.5, 19, 9, 14), pi, pi, false, line..strokeWidth = 3);
    }
  }

  @override
  bool shouldRepaint(_TrophyPainter o) => o.code != code || o.earned != earned || o.pv != pv;
}

class TrophyGrid extends StatelessWidget {
  const TrophyGrid(this.earned, {super.key});
  final List<String> earned;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
    final big = MediaQuery.textScalerOf(context).scale(1) > 1.3, n = big ? 2 : box.maxWidth > 560 ? 6 : 3;
    final sorted = [...trophyCodes.where(earned.contains), ...trophyCodes.where((c) => !earned.contains(c))];
    return Column(children: [for (var i = 0; i < sorted.length; i += n) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 10), child: IntrinsicHeight(child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var j = i; j < i + n; j++) ...[if (j > i) const SizedBox(width: 10), Expanded(child: j < sorted.length ? _tile(context, sorted[j], earned.contains(sorted[j])) : const SizedBox())],
    ])))]);
  });

  Widget _tile(BuildContext context, String c, bool on) => Card(child: InkWell(
    onTap: () => showDialog<void>(context: context, builder: (d) => AlertDialog(content: Column(mainAxisSize: MainAxisSize.min, children: [
      TrophyIcon(c, earned: on, size: 128), const SizedBox(height: 16), Text(trophyName(c), style: d.text.headlineSmall), const SizedBox(height: 6), Text(trophyRule(c), textAlign: TextAlign.center),
      const SizedBox(height: 8), Text(on ? tr('Obtenu', 'Earned') : tr('À débloquer', 'Locked'), style: d.text.labelLarge!.copyWith(color: on ? d.pv.good : d.pv.muted))]), actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('Fermer', 'Close')))])),
    child: Padding(padding: const EdgeInsets.fromLTRB(6, 14, 6, 12), child: Column(children: [TrophyIcon(c, earned: on), const SizedBox(height: 8), ExcludeSemantics(child: Text(trophyName(c), textAlign: TextAlign.center, style: context.text.labelMedium!.copyWith(color: on ? null : context.pv.muted)))])),
  ));
}
