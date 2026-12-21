import 'dart:convert';
import 'dart:math';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'countries.dart';
import 'l10n.dart';
import 'state.dart';
import 'posters.dart';
import 'photo_catalog.dart';
import 'theme.dart';

// ---------------------------------------------------------------- marque
class _LogoPainter extends CustomPainter {
  _LogoPainter(this.p, this.v);
  final Color p, v;
  @override
  void paint(Canvas c, Size s) {
    c.scale(s.width / 100, s.height / 80);
    // P incliné puis V en coche, d'un seul trait de vitesse.
    final a = Path()
      ..moveTo(22, 4)
      ..lineTo(52, 4)
      ..quadraticBezierTo(70, 4, 66, 22)
      ..quadraticBezierTo(62, 42, 44, 42)
      ..lineTo(30, 42)
      ..lineTo(22, 74)
      ..lineTo(4, 74)
      ..lineTo(15, 27)
      ..lineTo(44, 27)
      ..quadraticBezierTo(49, 27, 50, 22)
      ..quadraticBezierTo(51, 18, 46, 18)
      ..lineTo(10, 18)
      ..close();
    c.drawPath(a, Paint()..color = p);
    final b = Path()
      ..moveTo(44, 48)
      ..lineTo(58, 44)
      ..lineTo(62, 56)
      ..lineTo(82, 4)
      ..lineTo(99, 4)
      ..lineTo(70, 74)
      ..lineTo(52, 74)
      ..close();
    c.drawPath(b, Paint()..color = v);
  }

  @override
  bool shouldRepaint(_LogoPainter o) => o.p != p || o.v != v;
}

class Logo extends StatelessWidget {
  const Logo({super.key, this.size = 28, this.wordmark = true, this.onDark = false});
  final double size;
  final bool wordmark, onDark;
  @override
  Widget build(BuildContext context) {
    final ink = onDark ? ice : Theme.of(context).colorScheme.onSurface;
    final accent = onDark ? lime : context.pv.accent;
    final style = TextStyle(fontFamily: 'Montserrat', fontStyle: FontStyle.italic, fontWeight: FontWeight.w900, fontSize: size * .78, letterSpacing: -.5, height: 1);
    return Semantics(
      label: 'PredVibe',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CustomPaint(size: Size(size * 1.25, size), painter: _LogoPainter(ink, accent)),
          if (wordmark) ...[
            SizedBox(width: size * .3),
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: 'PRED',
                    style: TextStyle(color: ink),
                  ),
                  TextSpan(
                    text: 'VIBE',
                    style: TextStyle(color: accent),
                  ),
                ],
              ),
              style: style,
              textScaler: TextScaler.noScaling,
            ),
          ],
        ],
      ),
    );
  }
}

class Flag extends StatelessWidget {
  const Flag(this.country, {super.key, this.size = 14});
  final String? country;
  final double size;
  @override
  Widget build(BuildContext context) {
    final f = flag(country);
    return f.isEmpty
        ? const SizedBox.shrink()
        : ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                f,
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontSize: size),
              ),
            ),
          );
  }
}

/// Logo du club, ou écusson générique à ses initiales.
class Crest extends StatelessWidget {
  const Crest(this.name, {super.key, this.size = 28, this.logo, this.round = false});
  final String name;

  /// Logo fourni par la source ; absent, coupé ou illisible, l'écusson générique prend le relais.
  final String? logo;
  final bool round;
  final double size;
  static const _hues = [Color(0xFF7A1F2B), Color(0xFF1F4E7A), Color(0xFF1E6B4B), Color(0xFF6A4BC4), Color(0xFF8A5A14), Color(0xFF2B3F8C), Color(0xFF7A2E66), Color(0xFF19636B)];
  @override
  Widget build(BuildContext context) => logo == null
      ? _generic()
      : ExcludeSemantics(
          child: kIsWeb
              ? _web()
              : CachedNetworkImage(
                  imageUrl: logo!,
                  width: size,
                  height: round ? size : size * 1.12,
                  memCacheWidth: (size * 3).round(),
                  fadeInDuration: const Duration(milliseconds: 150),
                  imageBuilder: (_, img) => _badge(Image(image: img, fit: BoxFit.contain)),
                  placeholder: (_, _) => _generic(),
                  errorWidget: (_, _, _) => _generic(),
                ),
        );

  Widget _badge(Widget image) => SizedBox(
    width: size,
    height: round ? size : size * 1.12,
    child: Center(
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * (round ? .12 : .1)),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(size * (round ? .5 : .24))),
        child: image,
      ),
    ),
  );

  /// Les sources refusent la lecture de leurs images par script : le navigateur doit les afficher lui-même.
  Widget _web() => Image.network(
    logo!,
    fit: BoxFit.contain,
    webHtmlElementStrategy: WebHtmlElementStrategy.prefer,
    frameBuilder: (_, child, frame, _) => frame == null ? _generic() : _badge(child),
    errorBuilder: (_, _, _) => _generic(),
  );

  Widget _generic() {
    final h = name.codeUnits.fold(7, (a, b) => (a * 31 + b) & 0xFFFFFF);
    final words = name.split(RegExp(r'[\s\-/]+')).where((w) => w.length > 2).toList();
    final w = words.isEmpty ? [name] : words;
    final initials = w.length > 1 ? w[0][0] + w[1][0] : w[0].substring(0, min(2, w[0].length));
    if (round) {
      return ExcludeSemantics(
        child: Container(
          width: size, height: size, alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle, color: _hues[h % 8],
            border: Border.all(color: Colors.white38, width: 1.3),
          ),
          child: Text(initials.toUpperCase(), textScaler: TextScaler.noScaling,
            style: TextStyle(fontFamily: 'Montserrat', fontSize: size * .37, fontWeight: FontWeight.w800, color: Colors.white, height: 1)),
        ),
      );
    }
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size * 1.12,
        child: CustomPaint(
          painter: _CrestPainter(_hues[h % 8], h ~/ 8 % 3),
          child: Center(
            child: Padding(
              padding: EdgeInsets.only(bottom: size * .08),
              child: Text(
                initials.toUpperCase(),
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontFamily: 'Montserrat', fontSize: size * .34, fontWeight: FontWeight.w800, color: Colors.white, height: 1),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CrestPainter extends CustomPainter {
  _CrestPainter(this.color, this.pattern);
  final Color color;
  final int pattern;
  @override
  void paint(Canvas c, Size s) {
    final w = s.width, h = s.height;
    final shield = Path()
      ..moveTo(w * .06, h * .08)
      ..quadraticBezierTo(w * .5, -h * .04, w * .94, h * .08)
      ..lineTo(w * .94, h * .55)
      ..quadraticBezierTo(w * .9, h * .85, w * .5, h)
      ..quadraticBezierTo(w * .1, h * .85, w * .06, h * .55)
      ..close();
    c.drawPath(shield, Paint()..color = color);
    c.save();
    c.clipPath(shield);
    final p = Paint()..color = Colors.white.withValues(alpha: .13);
    switch (pattern) {
      case 0:
        c.drawRect(Rect.fromLTWH(w / 2, 0, w / 2, h), p);
      case 1:
        c.drawPath(
          Path()
            ..moveTo(0, h * .75)
            ..lineTo(w, h * .1)
            ..lineTo(w, h * .45)
            ..lineTo(0, h * 1.1)
            ..close(),
          p,
        );
      default:
        c.drawRect(Rect.fromLTWH(0, 0, w, h * .3), p);
    }
    c.restore();
    c.drawPath(
      shield,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = max(1, w * .05)
        ..color = Colors.white.withValues(alpha: .55),
    );
  }

  @override
  bool shouldRepaint(_CrestPainter o) => o.color != color || o.pattern != pattern;
}

class Coin extends StatelessWidget {
  const Coin({super.key, this.size = 20});
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: goldColor,
        border: Border.all(color: const Color(0xFFB07A17), width: size * .08),
      ),
      child: CustomPaint(size: Size(size * .52, size * .42), painter: _LogoPainter(const Color(0xFF6B4700), const Color(0xFF6B4700))),
    ),
  );
}

class WalletChip extends ConsumerWidget {
  const WalletChip({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(profileProvider);
    if (me == null) return const SizedBox();
    return Semantics(
      button: true,
      label: tr('Solde : ${vc(me['balance'] as int)}. Ouvrir le portefeuille', 'Balance: ${vc(me['balance'] as int)}. Open wallet'),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => context.go('/history?tab=2'),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Center(
            widthFactor: 1,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: context.pv.card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: context.pv.line),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Coin(),
                  const SizedBox(width: 6),
                  Text(vc(me['balance'] as int), style: context.text.labelLarge!.copyWith(fontFeatures: tabular)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// An account's photo never goes into the generic, persistent RPC cache.
final portraitProvider = FutureProvider.autoDispose.family<String, String>((ref, account) async {
  final backend = ref.watch(backendProvider);
  ref.watch(sessionProvider);
  return (await backend.rpc('my_portrait', const {})) as String? ?? 'initial';
});

const portraitNames = ['Captain', 'Atlas', 'Nova', 'Apex', 'Onyx', 'Ace', 'Falcon', 'Rio', 'Volt'];
const frameCodes = ['violet', 'emerald', 'gold', 'diamond'];
const frameColors = [Color(0xFFBB94FF), Color(0xFF21E9AE), Color(0xFFFFCF61), Color(0xFF65D4FF)];
Color frameAccent(String? code) {
  final i = frameCodes.indexOf(code ?? '');
  return i < 0 ? lime : frameColors[i];
}

class Avatar extends StatelessWidget {
  const Avatar(this.name, {super.key, this.size = 40, this.cosmetic, this.portrait});
  final String? name, cosmetic, portrait;
  final double size;

  @override
  Widget build(BuildContext context) {
    final frame = frameCodes.indexOf(cosmetic ?? '');
    final face = frame < 0 ? size : size * (frame == 3 ? .598 : .61);
    final value = portrait ?? 'initial';
    final preset = int.tryParse(value);
    Widget fallback() => Center(child: name == null || name!.isEmpty
      ? Icon(Icons.person_off_outlined, size: face * .5, color: Colors.white)
      : Text(name!.characters.first.toUpperCase(), textScaler: TextScaler.noScaling,
          style: TextStyle(fontFamily: 'Montserrat', color: Colors.white, fontWeight: FontWeight.w800, fontSize: face * .42)));
    Widget image = fallback();
    if (preset != null && preset >= 0 && preset < portraitNames.length) {
      image = Image.asset('assets/images/vibe-$preset.webp', fit: BoxFit.cover);
    } else if (value.startsWith('png:')) {
      try {
        image = Image.memory(base64Decode(value.substring(4)), fit: BoxFit.cover, errorBuilder: (_, _, _) => fallback());
      } on FormatException {
        image = fallback();
      }
    }
    return ExcludeSemantics(child: SizedBox.square(dimension: size, child: Stack(alignment: Alignment.center, children: [
      if (frame >= 0)
        ClipRRect(borderRadius: BorderRadius.circular(size * .22),
          child: Image.asset('assets/images/aura-$frame.webp', width: size, height: size, fit: BoxFit.cover)),
      Transform.translate(offset: Offset(0, frame < 0 ? 0 : -size * .036),
        child: ClipOval(child: SizedBox.square(dimension: face,
          child: ColoredBox(color: Crest._hues[(name ?? '').codeUnits.fold(0, (a, b) => a + b) % 8], child: image)))),
    ])));
  }
}

class MyAvatar extends ConsumerWidget {
  const MyAvatar(this.me, {super.key, required this.size, this.hide = false});
  final Json me;
  final double size;
  final bool hide;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final value = hide ? null : ref.watch(portraitProvider(me['id'].toString())).value;
    return Avatar(me['pseudo'] as String?, size: size, cosmetic: me['cosmetic'] as String?, portrait: value);
  }
}

String userName(Json u) => u['pseudo'] as String? ?? tr('Joueur privé', 'Private player');

Color gradeColor(BuildContext c, String g) {
  final dark = Theme.of(c).brightness == Brightness.dark;
  return switch (g) {
    'Bronze' => dark ? const Color(0xFFE0A070) : const Color(0xFF8A4B1C),
    'Silver' => dark ? const Color(0xFFC6D0DC) : const Color(0xFF56647A),
    'Gold' => c.pv.gold,
    'Platinum' => dark ? const Color(0xFF8FD9E0) : const Color(0xFF12656D),
    'Diamond' => dark ? const Color(0xFF8DBBFF) : const Color(0xFF1F55A8),
    'Master' => dark ? const Color(0xFFBBA6FF) : const Color(0xFF5733E0),
    'Legend' => dark ? lime : const Color(0xFF47690A),
    _ => c.pv.muted,
  };
}

class RankBadge extends StatelessWidget {
  const RankBadge(this.grade, {super.key});
  final String grade;
  @override
  Widget build(BuildContext context) {
    final c = gradeColor(context, grade);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.shield_rounded, size: 16, color: c),
        const SizedBox(width: 4),
        Text(grade, style: context.text.labelMedium!.copyWith(color: c)),
      ],
    );
  }
}

// ---------------------------------------------------------------- états
class EmptyState extends StatelessWidget {
  const EmptyState(this.icon, this.title, this.body, {super.key, this.action, this.onAction});
  final IconData icon;
  final String title, body;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 40, color: context.pv.muted),
        const SizedBox(height: 12),
        Text(title, style: context.text.titleLarge, textAlign: TextAlign.center),
        const SizedBox(height: 6),
        Text(
          body,
          style: context.text.bodyMedium!.copyWith(color: context.pv.muted),
          textAlign: TextAlign.center,
        ),
        if (action != null) ...[const SizedBox(height: 16), FilledButton(onPressed: onAction, child: Text(action!))],
      ],
    ),
  );
}

class Skeleton extends StatelessWidget {
  const Skeleton({super.key, this.rows = 4});
  final int rows;
  @override
  Widget build(BuildContext context) => Semantics(
    label: tr('Chargement', 'Loading'),
    child: Column(
      children: [
        for (var i = 0; i < rows; i++)
          Container(
            height: 88,
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(color: context.pv.card, borderRadius: BorderRadius.circular(12)),
          ),
      ],
    ),
  );
}

class NoticeBar extends StatelessWidget {
  const NoticeBar(this.icon, this.text, {super.key, this.trailing});
  final IconData icon;
  final String text;
  final Widget? trailing;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: context.pv.raised, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          Icon(icon, size: 18, color: context.pv.gold),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: context.text.bodyMedium)),
          ?trailing,
        ],
      ),
    ),
  );
}

/// Lecture serveur : chargement, erreur avec réessai, copie hors ligne horodatée, données.
/// Par défaut, une souris ne peut pas faire glisser une liste : les carrousels semblaient bloqués sur ordinateur.
class DragScroll extends MaterialScrollBehavior {
  const DragScroll();
  @override
  Set<PointerDeviceKind> get dragDevices => PointerDeviceKind.values.toSet();
}

class Read extends ConsumerWidget {
  const Read(this.q, this.builder, {super.key, this.rows = 4});
  final Query q;
  final Widget Function(BuildContext, dynamic) builder;
  final int rows;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(readProvider(q));
    if (v.hasValue) {
      final l = v.requireValue;
      final child = builder(context, l.data);
      if (!l.offline) return child;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          NoticeBar(
            Icons.cloud_off_outlined,
            tr('Hors ligne. Données de ${hour(l.at)}, ${dayLabel(l.at).toLowerCase()}.', 'Offline. Data from ${hour(l.at)}, ${dayLabel(l.at).toLowerCase()}.'),
          ),
          child,
        ],
      );
    }
    if (v.hasError) {
      return EmptyState(
        Icons.error_outline,
        tr('Chargement impossible', 'Could not load'),
        '${v.error is ApiError ? v.error : const ApiError('OFFLINE')}',
        action: tr('Réessayer', 'Try again'),
        onAction: () => ref.invalidate(readProvider(q)),
      );
    }
    return Skeleton(rows: rows);
  }
}

/// Page défilante avec marges, tirer pour actualiser et largeur lisible sur tablette.
class PageList extends ConsumerWidget {
  const PageList({super.key, required this.children, this.bottom = 24});
  final List<Widget> children;
  final double bottom;
  @override
  Widget build(BuildContext context, WidgetRef ref) => RefreshIndicator(
    onRefresh: () async {
      ref.invalidate(readProvider);
      await Future<void>.delayed(const Duration(milliseconds: 600));
    },
    child: LayoutBuilder(
      builder: (context, c) {
        final side = max(16.0, (c.maxWidth - 720) / 2);
        return ListView(physics: const AlwaysScrollableScrollPhysics(), padding: EdgeInsets.fromLTRB(side, 12, side, bottom), children: children);
      },
    ),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.action, this.onAction});
  final String title;
  final String? action;
  final VoidCallback? onAction;
  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(top: 12, bottom: action == null ? 8 : 0),
    child: Row(
      children: [
        Expanded(
          child: Semantics(header: true, child: Text(title, style: context.text.titleLarge)),
        ),
        if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
      ],
    ),
  );
}

/// Bouton qui se bloque pendant l'envoi et affiche l'erreur serveur traduite.
class AsyncButton extends StatefulWidget {
  const AsyncButton(this.label, this.onPressed, {super.key, this.icon, this.outlined = false});
  final String label;
  final Future<void> Function()? onPressed;
  final IconData? icon;
  final bool outlined;
  @override
  State<AsyncButton> createState() => _AsyncButtonState();
}

class _AsyncButtonState extends State<AsyncButton> {
  bool busy = false;
  Future<void> _run() async {
    setState(() => busy = true);
    await guard(context, widget.onPressed!);
    if (mounted) setState(() => busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final on = busy || widget.onPressed == null ? null : _run;
    final child = busy
        ? SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(strokeWidth: 2.5, color: context.pv.muted, semanticsLabel: tr('Envoi en cours', 'Sending')),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (widget.icon != null) ...[Icon(widget.icon, size: 20), const SizedBox(width: 8)],
              Flexible(child: Text(widget.label, textAlign: TextAlign.center)),
            ],
          );
    return widget.outlined ? OutlinedButton(onPressed: on, child: child) : FilledButton(onPressed: on, child: child);
  }
}

void toast(BuildContext c, String m) => ScaffoldMessenger.of(c)
  ..clearSnackBars()
  ..showSnackBar(SnackBar(content: Text(m)));

Future<bool> guard(BuildContext context, Future<void> Function() f) async {
  try {
    await f();
    return true;
  } on ApiError catch (e) {
    if (context.mounted) toast(context, '$e');
    return false;
  }
}

Future<bool> confirm(BuildContext c, String title, String body, String yes) async =>
    await showDialog<bool>(
      context: c,
      builder: (c) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr('Retour', 'Back'))),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: Text(yes)),
        ],
      ),
    ) ??
    false;

/// Avec [initial], le champ est prérempli et peut être vidé : la réponse est alors une chaîne vide.
Future<String?> askText(BuildContext c, String title, {String? label, String? help, String? initial, required String ok, int max = 200, int lines = 1, bool secret = false}) {
  final t = TextEditingController(text: initial);
  return showDialog<String>(
    context: c,
    builder: (c) => AlertDialog(
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (help != null) ...[Text(help), const SizedBox(height: 12)],
          TextField(
            controller: t,
            autofocus: true,
            obscureText: secret,
            maxLength: max,
            maxLines: lines,
            decoration: InputDecoration(labelText: label),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c), child: Text(tr('Retour', 'Back'))),
        FilledButton(onPressed: () => Navigator.pop(c, t.text.trim().isEmpty && initial == null ? null : t.text.trim()), child: Text(ok)),
      ],
    ),
  );
}

Future<String?> pickCountry(BuildContext context, String? current) => showModalBottomSheet<String>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (sheet) {
    var q = '';
    return StatefulBuilder(
      builder: (sheet, set) {
        final items = countries.entries.where((e) => fold(e.value.$1).contains(q) || fold(e.value.$2).contains(q) || e.key.toLowerCase() == q).toList();
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
          child: SizedBox(
            height: 420,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: TextField(
                    autofocus: true,
                    decoration: InputDecoration(labelText: tr('Chercher un pays', 'Search for a country'), prefixIcon: const Icon(Icons.search)),
                    onChanged: (v) => set(() => q = fold(v)),
                  ),
                ),
                Expanded(
                  child: items.isEmpty
                      ? Center(child: Text(tr('Aucun pays trouvé.', 'No country found.')))
                      : ListView(
                          children: [
                            for (final e in items)
                              ListTile(
                                leading: Flag(e.key, size: 22),
                                title: Text(countryName(e.key)),
                                trailing: e.key == current ? const Icon(Icons.check) : null,
                                onTap: () => Navigator.pop(sheet, e.key),
                              ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
  },
);

Future<void> reportDialog(BuildContext c, WidgetRef ref, String type, String id) async {
  final reason = await askText(c, tr('Signaler', 'Report'), label: tr('Que se passe-t-il ?', 'What is wrong?'), ok: tr('Envoyer', 'Send'), max: 500, lines: 3);
  if (reason == null || !c.mounted) return;
  if (await guard(c, () => ref.send('report', {'p_type': type, 'p_target': id, 'p_reason': reason})) && c.mounted) {
    toast(c, tr('Signalement transmis à la modération.', 'Report sent to moderators.'));
  }
}

// ---------------------------------------------------------------- matchs
void togglePick(BuildContext context, WidgetRef ref, Fixture f, String key, num x) {
  final ok = ref.read(slipProvider.notifier).toggle(Pick(f.id, f.home, f.away, f.kickoff, key, x, f.oddsId!));
  if (!ok) toast(context, tr('20 matchs au plus par bulletin.', 'At most 20 matches per slip.'));
}

class OddsTile extends ConsumerWidget {
  const OddsTile(this.f, this.market, {super.key, required this.label, this.value});
  final Fixture f;
  final String market, label;
  final num? value;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sel = ref.watch(slipProvider.select((s) => s.has(f.id, market)));
    final on = f.open && value != null;
    final cs = Theme.of(context).colorScheme;
    final fg = sel
        ? cs.onPrimary
        : on
        ? cs.onSurface
        : context.pv.muted;
    return Semantics(
      button: true,
      selected: sel,
      enabled: on,
      excludeSemantics: true,
      label: '${selectionName(market, f.home, f.away)}, ${on ? factor(value!) : tr('indisponible', 'unavailable')}',
      onTap: on ? () => togglePick(context, ref, f, market, value!) : null,
      child: Material(
        color: sel ? cs.primary : context.pv.raised,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: on ? () => togglePick(context, ref, f, market, value!) : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 50),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            alignment: Alignment.center,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (sel)
                      Padding(
                        padding: const EdgeInsets.only(right: 3),
                        child: Icon(Icons.check, size: 13, color: fg),
                      ),
                    Flexible(
                      child: Text(
                        label,
                        style: context.text.bodySmall!.copyWith(color: sel ? fg : context.pv.muted),
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                Text(
                  on ? factor(value!) : '–',
                  style: context.text.titleMedium!.copyWith(color: on && !sel ? context.pv.accent : fg, fontFeatures: tabular),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Reuses the exact selection keys returned by the server for two- and three-way markets.
class MatchChoices extends StatelessWidget {
  const MatchChoices(this.f, {super.key, this.names = false});
  final Fixture f;
  final bool names;
  @override
  Widget build(BuildContext context) {
    final keys = f.odds.keys.any((k) => k.startsWith('ML:')) ? const ['ML:1', 'ML:2'] : const ['1N2:1', '1N2:N', '1N2:2'];
    return Row(
      children: [
        for (final (i, k) in keys.indexed) ...[
          if (i > 0) const SizedBox(width: 6),
          Expanded(
            child: OddsTile(
              f,
              k,
              label: names
                  ? selectionName(k, f.home, f.away)
                  : k.endsWith('N')
                  ? tr('N', 'X')
                  : k.substring(k.length - 1),
              value: f.odds[k] as num?,
            ),
          ),
        ],
      ],
    );
  }
}

class _ArenaMatch extends ConsumerWidget {
  const _ArenaMatch(this.f, this.odds);
  final Fixture f;
  final bool odds;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = context.text, live = f.status == 'live', accent = competitionAccent(f);
    Widget team(String name, String? logo) => Expanded(
      flex: 5,
      child: Column(children: [
        if (f.sport=='football' && clubPhotos.containsKey(name.trim().toLowerCase())) ClubShirt(name) else Crest(name, size: 38, logo: logo),
        const SizedBox(height: 5),
        Text(name, style: t.titleMedium!.copyWith(color: Colors.white, fontWeight: FontWeight.w800),
          textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis),
      ]),
    );
    final round = f.j['round'];
    final showRound = round is int && round>0 && round<=80 && f.sport=='football';
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20),side:BorderSide(color:accent.withValues(alpha:.54))),
      child: InkWell(
        onTap: () => context.push('/match/${f.id}'),
        child: Column(crossAxisAlignment:CrossAxisAlignment.stretch, children:[
          Ink(decoration: BoxDecoration(gradient:LinearGradient(colors:[Color.alphaBlend(accent.withValues(alpha:.4),midnight),midnight])),
            padding: const EdgeInsets.only(left:12),
            child:Row(children:[
              Icon(sportIcon(f.sport),size:17,color:Colors.white),
              const SizedBox(width:7), Flag(f.country),
              Expanded(child:Text([f.competition, if(showRound) tr('J$round','MD$round')].join(' · '),
                style:t.labelLarge!.copyWith(color:Colors.white,fontWeight:FontWeight.w700),maxLines:1,overflow:TextOverflow.ellipsis)),
              if(f.matchday!=null) Icon(Icons.emoji_events_outlined,size:17,color:context.pv.gold,semanticLabel:tr('Match classé','Ranked match')),
              IconButton(tooltip:f.favorite ? tr('Ne plus suivre','Unfollow'):tr('Suivre ce match','Follow this match'),
                icon:Icon(f.favorite?Icons.star_rounded:Icons.star_outline_rounded,color:f.favorite?lime:Colors.white),
                onPressed:()=>guard(context,()=>ref.send('toggle_favorite',{'p_fixture':f.id}))),
            ])),
          Stack(children:[
            Positioned.fill(child: MatchPoster(f)),
            const Positioned.fill(child:DecoratedBox(decoration:BoxDecoration(gradient:LinearGradient(
              begin:Alignment.topCenter,end:Alignment.bottomCenter,
              colors:[Color(0x00070b14),Color(0x09070b14),Color(0xaa070b14),Color(0xfa070b14)],
              stops:[0,.36,.63,1])))),
            Column(children:[
              SizedBox(height:(MediaQuery.sizeOf(context).width*.30).clamp(90,158).toDouble()),
              Padding(padding:const EdgeInsets.fromLTRB(8,0,8,14),child:Row(crossAxisAlignment:CrossAxisAlignment.end,children:[
                team(f.home,f.homeLogo),
                Expanded(flex:4,child:Column(children:[
                  FittedBox(fit:BoxFit.scaleDown,child:Text(f.hasScore?'${f.homeScore} – ${f.awayScore}':f.statusLabel,
                    style:t.headlineSmall!.copyWith(color:Colors.white,fontFeatures:tabular))),
                  const SizedBox(height:5),
                  Text(live?f.liveLabel:dayLabel(f.kickoff,short:true),textAlign:TextAlign.center,
                    style:t.labelMedium!.copyWith(color:live&&f.fresh?lime:Colors.white)),
                ])),
                team(f.away,f.awayLogo),
              ])),
            ]),
          ]),
          if(live&&f.liveDetail.isNotEmpty) Padding(padding:const EdgeInsets.all(10),child:Text('${f.liveDetail} · ${tr('Score indicatif','Indicative score')}',style:t.bodySmall)),
          if(odds&&f.status=='scheduled'&&f.kickoff.isAfter(DateTime.now()))
            Padding(padding:const EdgeInsets.all(10),child:f.odds.isNotEmpty?MatchChoices(f,names:true):Text(tr('Multiplicateurs à venir','Multipliers coming soon'),style:t.bodySmall)),
          if(f.pick!=null)Padding(padding:const EdgeInsets.all(10),child:PickResult(f.pick!)),
        ]),
      ),
    );
  }
}

/// Keep the badges level, even if only one club name wraps.
class _CalendarFaceOff extends StatelessWidget {
  const _CalendarFaceOff(this.f, this.centerLabel);
  final Fixture f;
  final String centerLabel;

  @override
  Widget build(BuildContext context) {
    final t = context.text;
    Widget side(String name, String? logo, bool ahead) => Expanded(
      flex: 5,
      child: Column(children: [
        Crest(name, size: 36, logo: logo),
        const SizedBox(height: 6),
        Text(name, textAlign: TextAlign.center, maxLines: 2, overflow: TextOverflow.ellipsis,
          style: t.titleSmall!.copyWith(fontWeight: ahead ? FontWeight.w800 : FontWeight.w600)),
      ]),
    );
    final score = f.hasScore;
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      side(f.home, f.homeLogo, score && f.homeScore! > f.awayScore!),
      Expanded(flex: 4, child: Padding(
        padding: const EdgeInsets.fromLTRB(3, 6, 3, 0),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(centerLabel, style: t.titleLarge!.copyWith(
            fontFeatures: tabular, fontWeight: FontWeight.w800,
            color: centerLabel == 'VS' ? context.pv.muted : null,
          )),
        ),
      )),
      side(f.away, f.awayLogo, score && f.awayScore! > f.homeScore!),
    ]);
  }
}

class MatchCard extends ConsumerWidget {
  const MatchCard(this.f, {super.key, this.showDay = false, this.odds = true, this.league = true, this.arena = false, this.calendar = false});
  final Fixture f;
  final bool showDay, odds, league, arena, calendar;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    f.watchExpiry(ref);
    if (arena) return _ArenaMatch(f, odds);
    final t = context.text;
    final played = f.hasScore;
    final faceOff = calendar && const {'football', 'rugby', 'nfl'}.contains(f.sport);
    final basketball = calendar && f.sport == 'basketball';
    final centerTime = faceOff && !played && f.status == 'scheduled' && f.j['suspended'] != true && !f.kickoff.isBefore(DateTime.now());
    final needsDay = showDay && (league || f.j['round'] != null);
    final status = [
      if (needsDay && f.status == 'scheduled') dayLabel(f.kickoff, short: true),
      if (!centerTime) f.statusLabel,
    ].join(' ');
    Widget team(String n, String? logo, int? s, bool win) => Row(
      children: [
        Crest(n, size: basketball ? 34 : 26, logo: logo, round: basketball),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            n,
            style: t.titleSmall!.copyWith(fontSize: 15, fontWeight: win ? FontWeight.w700 : FontWeight.w500),
            maxLines: basketball ? 2 : 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (s != null) Padding(
          padding: const EdgeInsets.only(left: 8),
          child: Text('$s', style: t.titleLarge!.copyWith(fontFeatures: tabular,
            color: basketball && win ? context.pv.accent : null)),
        ),
      ],
    );
    return Card(
      child: InkWell(
        onTap: () => context.push('/match/${f.id}'),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (league)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(sportIcon(f.sport), size: 14, color: context.pv.muted),
                    ),
                  if (league) Flag(f.country),
                  Expanded(
                    child: Text(
                      [
                        if (league) f.competition else if (f.j['round'] != null) tr('Journée ${f.j['round']}', 'Round ${f.j['round']}') else dayLabel(f.kickoff),
                        if (f.matchday != null) tr('Match classé', 'Ranked match'),
                      ].join(' · '),
                      style: t.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (f.favorite)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Icon(Icons.star_rounded, size: 16, color: context.pv.gold, semanticLabel: tr('Favori', 'Favourite')),
                    ),
                  if (f.status == 'live' && f.fresh)
                    const Padding(
                      padding: EdgeInsets.only(right: 5),
                      child: Icon(Icons.circle, size: 8, color: Color(0xFFE5483C)),
                    ),
                  if (status.isNotEmpty)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .48),
                      child: Text(status, textAlign: TextAlign.end, style: t.labelMedium!.copyWith(fontFeatures: tabular)),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              if (faceOff)
                _CalendarFaceOff(f, played ? '${f.homeScore} – ${f.awayScore}' : centerTime ? hour(f.kickoff) : 'VS')
              else ...[
                team(f.home, f.homeLogo, f.homeScore, played && f.homeScore! > f.awayScore!),
                if (basketball)
                  Divider(height: 13, indent: 44, color: context.pv.line)
                else
                  const SizedBox(height: 8),
                team(f.away, f.awayLogo, f.awayScore, played && f.awayScore! > f.homeScore!),
              ],
              if (odds && f.status == 'scheduled' && f.kickoff.isAfter(DateTime.now())) ...[
                const SizedBox(height: 12),
                if (f.odds.isEmpty) Text(tr('Multiplicateurs pas encore publiés', 'Multipliers not published yet'), style: t.bodySmall) else MatchChoices(f),
              ],
              if (f.status == 'live' && f.liveDetail.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text('${f.live!['source'] ?? f.j['source']}, ${f.liveDetail}. ${tr('Score indicatif.', 'Indicative score.')}', style: t.bodySmall),
                ),
              if (f.pick != null) Padding(padding: const EdgeInsets.only(top: 10), child: PickResult(f.pick!)),
            ],
          ),
        ),
      ),
    );
  }
}

class PickResult extends StatelessWidget {
  const PickResult(this.pick, {super.key});
  final Json pick;
  @override
  Widget build(BuildContext context) {
    final p = pick['points'] as int?;
    final c = p == null
        ? context.pv.muted
        : p > 0
        ? context.pv.good
        : context.pv.muted;
    return Row(
      children: [
        Icon(
          p == null
              ? Icons.schedule
              : p > 0
              ? Icons.check_circle
              : Icons.remove_circle_outline,
          size: 16,
          color: c,
        ),
        const SizedBox(width: 6),
        Expanded(child: Text(tr('Mon score : ${pick['home']} – ${pick['away']}', 'My score: ${pick['home']} – ${pick['away']}'), style: context.text.labelMedium)),
        if (p != null) Text('$p pts', style: context.text.labelMedium!.copyWith(color: c)),
      ],
    );
  }
}

/// Courbe simple, sans axe décoratif : minimum, maximum et dernière valeur sont écrits.
class LineChart extends StatelessWidget {
  const LineChart(this.values, {super.key, required this.label});
  final List<num> values;
  final String label;
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    child: SizedBox(
      height: 120,
      width: double.infinity,
      child: CustomPaint(painter: _LinePainter(values, context.pv.accent, context.pv.line)),
    ),
  );
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.v, this.color, this.grid);
  final List<num> v;
  final Color color, grid;
  @override
  void paint(Canvas c, Size s) {
    final g = Paint()..color = grid;
    for (final y in [0.5, s.height / 2, s.height - .5]) {
      c.drawLine(Offset(0, y), Offset(s.width, y), g);
    }
    if (v.isEmpty) return;
    final lo = v.reduce(min), hi = v.reduce(max), span = hi == lo ? 1 : hi - lo;
    Offset at(int i) => Offset(v.length == 1 ? s.width / 2 : 5 + (s.width - 10) * i / (v.length - 1), hi == lo ? s.height / 2 : 6 + (s.height - 12) * (1 - (v[i] - lo) / span));
    final p = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 1; i < v.length; i++) {
      p.lineTo(at(i).dx, at(i).dy);
    }
    c.drawPath(
      p,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..color = color,
    );
    c.drawCircle(at(v.length - 1), 4.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LinePainter o) => o.v != v || o.color != color;
}
