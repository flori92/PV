import 'package:material_ui/material_ui.dart';

import '../core/widgets.dart';

/// Couleurs de maillot. Les clubs connus ont leurs teintes ; les autres, une paire stable tirée du nom.
class KitLook {
  const KitLook(this.primary, this.trim);
  final Color primary, trim;
}

KitLook kitFor(String name) {
  final n = _fold(name);
  for (final key in _kitKeys) {
    if (_hit(n, key)) return _readable(_kits[key]!);
  }
  final h = name.codeUnits.fold(7, (a, b) => (a * 31 + b) & 0xFFFFFF);
  final hue = (h % 360).toDouble();
  return KitLook(HSVColor.fromAHSV(1, hue, .68, .58).toColor(), HSVColor.fromAHSV(1, (hue + 38) % 360, .28, .94).toColor());
}

String _fold(String s) {
  const from = 'àáâäãåéèêëíìîïóòôöõúùûüçñ';
  const to = 'aaaaaaeeeeiiiiooooouuuucn';
  var o = s.toLowerCase();
  for (var i = 0; i < from.length; i++) {
    o = o.replaceAll(from[i], to[i]);
  }
  return o;
}

bool _hit(String name, String key) {
  final i = name.indexOf(key);
  if (i < 0) return false;
  final letter = RegExp(r'[a-z0-9]');
  final before = i == 0 || !letter.hasMatch(name[i - 1]);
  final end = i + key.length;
  final after = end == name.length || !letter.hasMatch(name[end]);
  return before && after;
}

/// Un maillot très sombre reste dans sa teinte. Le bordeaux est relevé vers le liseré, le noir vers le blanc.
KitLook _readable(KitLook k) {
  if (k.primary.computeLuminance() >= .08) return k;
  final towardTrim = k.primary.computeLuminance() >= .025 && k.trim.computeLuminance() > .25;
  return KitLook(Color.lerp(k.primary, towardTrim ? k.trim : Colors.white, towardTrim ? .22 : .38)!, k.trim);
}

/// Clés les plus longues d'abord, pour que « inter miami » ne tombe pas sur « inter ».
final _kitKeys = _kits.keys.toList()..sort((a, b) => b.length.compareTo(a.length));

const _kits = <String, KitLook>{
  'cleveland': KitLook(Color(0xFF860038), Color(0xFFFDBB30)),
  'cavaliers': KitLook(Color(0xFF860038), Color(0xFFFDBB30)),
  'knicks': KitLook(Color(0xFF006BB6), Color(0xFFF58426)),
  'lakers': KitLook(Color(0xFF552583), Color(0xFFFDB927)),
  'celtics': KitLook(Color(0xFF007A33), Color(0xFFBA9653)),
  'warriors': KitLook(Color(0xFF1D428A), Color(0xFFFFC72C)),
  'bulls': KitLook(Color(0xFFCE1141), Color(0xFF000000)),
  'heat': KitLook(Color(0xFF98002E), Color(0xFFF9A01B)),
  'bucks': KitLook(Color(0xFF00471B), Color(0xFFEEE1C6)),
  'nets': KitLook(Color(0xFF000000), Color(0xFFFFFFFF)),
  '76ers': KitLook(Color(0xFF006BB6), Color(0xFFED174C)),
  'sixers': KitLook(Color(0xFF006BB6), Color(0xFFED174C)),
  'suns': KitLook(Color(0xFF1D1160), Color(0xFFE56020)),
  'mavericks': KitLook(Color(0xFF00538C), Color(0xFFB8C4CA)),
  'nuggets': KitLook(Color(0xFF0E2240), Color(0xFFFEC524)),
  'thunder': KitLook(Color(0xFF007AC1), Color(0xFFEF3B24)),
  'timberwolves': KitLook(Color(0xFF0C2340), Color(0xFF236192)),
  'pelicans': KitLook(Color(0xFF0C2340), Color(0xFFC8102E)),
  'grizzlies': KitLook(Color(0xFF5D76A9), Color(0xFF12173F)),
  'rockets': KitLook(Color(0xFFCE1141), Color(0xFF000000)),
  'spurs': KitLook(Color(0xFF000000), Color(0xFFC4CED4)),
  'raptors': KitLook(Color(0xFFCE1141), Color(0xFF000000)),
  'jazz': KitLook(Color(0xFF002B5C), Color(0xFFF9A01B)),
  'wizards': KitLook(Color(0xFF002B5C), Color(0xFFE31837)),
  'hawks': KitLook(Color(0xFFE03A3E), Color(0xFFC1D32F)),
  'hornets': KitLook(Color(0xFF1D1160), Color(0xFF00788C)),
  'pistons': KitLook(Color(0xFFC8102E), Color(0xFF1D42BA)),
  'pacers': KitLook(Color(0xFF002D62), Color(0xFFFDBB30)),
  'magic': KitLook(Color(0xFF0077C0), Color(0xFFC4CED4)),
  'clippers': KitLook(Color(0xFFC8102E), Color(0xFF1D428A)),
  'blazers': KitLook(Color(0xFFE03A3E), Color(0xFF000000)),
  'trail blazers': KitLook(Color(0xFFE03A3E), Color(0xFF000000)),
  'kings': KitLook(Color(0xFF5A2D81), Color(0xFF63727A)),
  'real madrid': KitLook(Color(0xFFF4F4F4), Color(0xFFFEBE10)),
  'barcelona': KitLook(Color(0xFFA50044), Color(0xFF004D98)),
  'manchester city': KitLook(Color(0xFF6CABDD), Color(0xFF1C2C5B)),
  'manchester united': KitLook(Color(0xFFDA291C), Color(0xFFFBE122)),
  'liverpool': KitLook(Color(0xFFC8102E), Color(0xFF00B2A9)),
  'arsenal': KitLook(Color(0xFFEF0107), Color(0xFFFFFFFF)),
  'chelsea': KitLook(Color(0xFF034694), Color(0xFFFFFFFF)),
  'tottenham': KitLook(Color(0xFFFFFFFF), Color(0xFF132257)),
  'bayern': KitLook(Color(0xFFDC052D), Color(0xFF0066B2)),
  'dortmund': KitLook(Color(0xFFFDE100), Color(0xFF000000)),
  'paris saint': KitLook(Color(0xFF004170), Color(0xFFDA291C)),
  'psg': KitLook(Color(0xFF004170), Color(0xFFDA291C)),
  'marseille': KitLook(Color(0xFF2FAEE0), Color(0xFFFFFFFF)),
  'lyon': KitLook(Color(0xFFFFFFFF), Color(0xFFDA291C)),
  'monaco': KitLook(Color(0xFFE30613), Color(0xFFFFFFFF)),
  'juventus': KitLook(Color(0xFFFFFFFF), Color(0xFF000000)),
  'inter milan': KitLook(Color(0xFF010E80), Color(0xFF000000)),
  'internazionale': KitLook(Color(0xFF010E80), Color(0xFF000000)),
  'ac milan': KitLook(Color(0xFFFB090B), Color(0xFF000000)),
  'napoli': KitLook(Color(0xFF12A0D7), Color(0xFFFFFFFF)),
  'roma': KitLook(Color(0xFF8E1F2F), Color(0xFFF0BC42)),
  'atletico': KitLook(Color(0xFFCB3524), Color(0xFFFFFFFF)),
  'sevilla': KitLook(Color(0xFFFFFFFF), Color(0xFFD4001F)),
  'benfica': KitLook(Color(0xFFE30613), Color(0xFFFFFFFF)),
  'porto': KitLook(Color(0xFF003893), Color(0xFFFFFFFF)),
  'ajax': KitLook(Color(0xFFFFFFFF), Color(0xFFD2122E)),
  'lille': KitLook(Color(0xFFE01E13), Color(0xFF1B3C8C)),
  'lens': KitLook(Color(0xFFFFD100), Color(0xFFE30613)),
  'rennes': KitLook(Color(0xFFE30613), Color(0xFF000000)),
  'nice': KitLook(Color(0xFFE30613), Color(0xFF000000)),
  'newcastle': KitLook(Color(0xFF241F20), Color(0xFFFFFFFF)),
  'aston villa': KitLook(Color(0xFF670E36), Color(0xFF95BFE5)),
  'west ham': KitLook(Color(0xFF7A263A), Color(0xFF1BB1E7)),
  'everton': KitLook(Color(0xFF003399), Color(0xFFFFFFFF)),
  'leicester': KitLook(Color(0xFF003090), Color(0xFFFDBE11)),
  'bayer leverkusen': KitLook(Color(0xFFE32221), Color(0xFF000000)),
  'leipzig': KitLook(Color(0xFFFFFFFF), Color(0xFFDD0741)),
  'galatasaray': KitLook(Color(0xFFA90432), Color(0xFFFDB912)),
  'fenerbahce': KitLook(Color(0xFFFFED00), Color(0xFF002D72)),
  'besiktas': KitLook(Color(0xFF000000), Color(0xFFFFFFFF)),
  'celtic': KitLook(Color(0xFF018749), Color(0xFFFFFFFF)),
  'rangers': KitLook(Color(0xFF1B458F), Color(0xFFFFFFFF)),
  'inter miami': KitLook(Color(0xFFF7B5CD), Color(0xFF231F20)),
  'la galaxy': KitLook(Color(0xFF00245D), Color(0xFFFDB924)),
  'los angeles fc': KitLook(Color(0xFF000000), Color(0xFFC39E6D)),
  'canadiens': KitLook(Color(0xFFAF1E2D), Color(0xFF192168)),
  'maple leafs': KitLook(Color(0xFF00205B), Color(0xFFFFFFFF)),
  'bruins': KitLook(Color(0xFFFFB81C), Color(0xFF000000)),
  'oilers': KitLook(Color(0xFF041E42), Color(0xFFFF4C00)),
  'penguins': KitLook(Color(0xFFFCB514), Color(0xFF000000)),
  'blackhawks': KitLook(Color(0xFFCF0A2C), Color(0xFF000000)),
  'red wings': KitLook(Color(0xFFCE1126), Color(0xFFFFFFFF)),
  'avalanche': KitLook(Color(0xFF6F263D), Color(0xFF236192)),
  'golden knights': KitLook(Color(0xFFB4975A), Color(0xFF333F42)),
  'chiefs': KitLook(Color(0xFFE31837), Color(0xFFFFB81C)),
  'eagles': KitLook(Color(0xFF004C54), Color(0xFFA5ACAF)),
  'cowboys': KitLook(Color(0xFF003594), Color(0xFF869397)),
  '49ers': KitLook(Color(0xFFAA0000), Color(0xFFB3995D)),
  'packers': KitLook(Color(0xFF203731), Color(0xFFFFB612)),
  'patriots': KitLook(Color(0xFF002244), Color(0xFFC60C30)),
  'steelers': KitLook(Color(0xFFFFB612), Color(0xFF101820)),
  'ravens': KitLook(Color(0xFF241773), Color(0xFF9E7C0C)),
  'bills': KitLook(Color(0xFF00338D), Color(0xFFC60C30)),
  'cameroun': KitLook(Color(0xFF007A5E), Color(0xFFFCD116)),
  'cameroon': KitLook(Color(0xFF007A5E), Color(0xFFFCD116)),
  'france': KitLook(Color(0xFF002654), Color(0xFFED2939)),
  'bresil': KitLook(Color(0xFFF7D117), Color(0xFF009739)),
  'brazil': KitLook(Color(0xFFF7D117), Color(0xFF009739)),
  'argentine': KitLook(Color(0xFF75AADB), Color(0xFFFFFFFF)),
  'argentina': KitLook(Color(0xFF75AADB), Color(0xFFFFFFFF)),
  'senegal': KitLook(Color(0xFF00853F), Color(0xFFFDEF42)),
  'maroc': KitLook(Color(0xFFC1272D), Color(0xFF006233)),
  'morocco': KitLook(Color(0xFFC1272D), Color(0xFF006233)),
  'espagne': KitLook(Color(0xFFAA151B), Color(0xFFF1BF00)),
  'spain': KitLook(Color(0xFFAA151B), Color(0xFFF1BF00)),
  'allemagne': KitLook(Color(0xFFFFFFFF), Color(0xFF000000)),
  'germany': KitLook(Color(0xFFFFFFFF), Color(0xFF000000)),
  'angleterre': KitLook(Color(0xFFFFFFFF), Color(0xFFCF081F)),
  'england': KitLook(Color(0xFFFFFFFF), Color(0xFFCF081F)),
  'portugal': KitLook(Color(0xFF006600), Color(0xFFFF0000)),
  'italie': KitLook(Color(0xFF0066B2), Color(0xFFFFFFFF)),
  'italy': KitLook(Color(0xFF0066B2), Color(0xFFFFFFFF)),
  'belgique': KitLook(Color(0xFFE30613), Color(0xFFFDDA24)),
  'belgium': KitLook(Color(0xFFE30613), Color(0xFFFDDA24)),
  'pays-bas': KitLook(Color(0xFFFF6C00), Color(0xFFFFFFFF)),
  'netherlands': KitLook(Color(0xFFFF6C00), Color(0xFFFFFFFF)),
};


/// Affiche du jour : les deux écussons, agrandis, avec VS au centre. Aucun personnage.
class HeroDuel extends StatefulWidget {
  const HeroDuel({super.key, required this.home, required this.away, this.homeLogo, this.awayLogo});
  final String home, away;
  final String? homeLogo, awayLogo;

  @override
  State<HeroDuel> createState() => _HeroDuelState();
}

class _HeroDuelState extends State<HeroDuel> with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context) || MediaQuery.accessibleNavigationOf(context);
    if (still) {
      _motion.stop();
      _motion.value = .5;
    } else if (!_motion.isAnimating) {
      _motion.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final home = kitFor(widget.home), away = kitFor(widget.away);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _motion,
        builder: (context, _) {
          final wave = (_motion.value - .5) * 2;
          return LayoutBuilder(builder: (context, box) {
            final crest = (box.maxHeight * .58).clamp(48.0, scale >= 1.6 ? 60.0 : 84.0);
            return Row(children: [
              Expanded(child: _Side(name: widget.home, logo: widget.homeLogo, kit: home, size: crest, lift: wave * 5, pulse: 1 + wave.abs() * .045)),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 4),
                child: Text('VS', textScaler: TextScaler.noScaling, style: TextStyle(fontFamily: 'Montserrat', fontSize: 22, fontWeight: FontWeight.w800, fontStyle: FontStyle.italic, color: Color(0xFFC2FF38), letterSpacing: 1)),
              ),
              Expanded(child: _Side(name: widget.away, logo: widget.awayLogo, kit: away, size: crest, lift: -wave * 5, pulse: 1 + (1 - wave.abs()) * .045)),
            ]);
          });
        },
      ),
    );
  }
}

class _Side extends StatelessWidget {
  const _Side({required this.name, required this.kit, required this.size, required this.lift, required this.pulse, this.logo});
  final String name;
  final String? logo;
  final KitLook kit;
  final double size, lift, pulse;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) => FittedBox(
    fit: BoxFit.scaleDown,
    child: SizedBox(width: box.maxWidth, child: Column(mainAxisSize: MainAxisSize.min, children: [
    Transform.translate(
      offset: Offset(0, lift),
      child: Transform.scale(
        scale: pulse,
        child: Container(
          padding: EdgeInsets.all(size * .08),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: RadialGradient(colors: [kit.primary.withValues(alpha: .95), kit.primary.withValues(alpha: .2)]),
            border: Border.all(color: kit.trim.withValues(alpha: .95), width: 2),
            boxShadow: [BoxShadow(color: kit.primary.withValues(alpha: .55), blurRadius: 18, spreadRadius: 1)],
          ),
          child: Crest(name, size: size, logo: logo),
        ),
      ),
    ),
    const SizedBox(height: 6),
    Text(name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.titleSmall!.copyWith(color: const Color(0xFFF5F7FA), fontWeight: FontWeight.w700, height: 1.05)),
    ])),
  ));
}
