import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

// Only a square 224px raster leaves the device. Never upload the original or EXIF.
Future<String> makePortrait(XFile file) async {
  if (await file.length() > 12 * 1024 * 1024) throw const FormatException();
  final bytes = await file.readAsBytes();
  final codec = await ui.instantiateImageCodecWithSize(
    await ui.ImmutableBuffer.fromUint8List(bytes),
    getTargetSize: (w, h) {
      if (w * h > 64000000 || math.min(w, h) <= 0) {
        throw const FormatException();
      }
      final scale = math.min(1.0, 900 / math.max(w, h));
      return ui.TargetImageSize(
        width: math.max(1, (w * scale).round()),
        height: math.max(1, (h * scale).round()),
      );
    },
  );
  try {
    final src = (await codec.getNextFrame()).image;
    try {
      final side = math.min(src.width, src.height).toDouble();
      final from = Rect.fromCenter(
        center: Offset(src.width / 2, src.height / 2),
        width: side,
        height: side,
      );
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImageRect(
        src,
        from,
        const Rect.fromLTWH(0, 0, 224, 224),
        Paint()..filterQuality = FilterQuality.high,
      );
      final picture = recorder.endRecording();
      try {
        final image = await picture.toImage(224, 224);
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw const FormatException();
          return 'png:${base64Encode(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes))}';
        } finally {
          image.dispose();
        }
      } finally {
        picture.dispose();
      }
    } finally {
      src.dispose();
    }
  } finally {
    codec.dispose();
  }
}

class CosmeticShopPage extends ConsumerStatefulWidget {
  const CosmeticShopPage({super.key});
  @override
  ConsumerState<CosmeticShopPage> createState() => _ShopState();
}

class _ShopState extends ConsumerState<CosmeticShopPage> {
  final _hero = GlobalKey();
  void _showPreview(VoidCallback change) {
    if (_busy) return;
    setState(change);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _hero.currentContext;
      if (target != null) {
        Scrollable.ensureVisible(
          target,
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String? _preview;
  String? _frame;
  bool _frames = false;
  bool _busy = false;

  Future<void> _pick() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        maxWidth: 1400,
        maxHeight: 1400,
        requestFullMetadata: false,
      );
      if (file == null || !mounted) return;
      final next = await makePortrait(file);
      if (mounted) setState(() => _preview = next);
    } catch (_) {
      if (mounted) {
        toast(
          context,
          tr(
            'Photo illisible. Essaie une image de moins de 12 Mo.',
            'Try a readable image under 12 MB.',
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(
    Json me,
    String value,
    String frame,
    bool saveFrame,
  ) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // The server checks the XP again and commits both parts atomically.
      await ref.send('set_look', {'p_portrait': value, 'p_frame': frame});
      if (!mounted) return;
      ref.invalidate(portraitProvider(me['id'].toString()));
      setState(() {
        _preview = null;
        if (saveFrame) _frame = null;
      });
      toast(context, tr('Style enregistré.', 'Style saved.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(profileProvider);
    final current = me == null
        ? null
        : ref.watch(portraitProvider(me['id'].toString()));
    return Scaffold(
      appBar: AppBar(title: Text(tr('Boutique', 'Shop'))),
      body: SafeArea(
        child: PageList(
          children: [
            if (me != null && current != null)
              Read(query('cosmetic_shop'), (context, data) {
                final shop = data as Json;
                final items = (shop['items'] as List).cast<Json>();
                final xp = shop['xp'] as int;
                final equipped = shop['equipped'] as String;
                final frame = _frame ?? equipped;
                final chosen = items.firstWhere((x) => x['code'] == frame);
                final unlocked = chosen['unlocked'] == true;
                final face = _preview ?? current.value ?? 'initial';
                final dirty =
                    face != current.value || (frame != equipped && unlocked);
                final color = frameAccent(frame);
                final hasPhoto = current.value?.startsWith('png:') == true;
                final title = face.startsWith('png:')
                    ? tr('Ma photo', 'My photo')
                    : face == 'initial'
                    ? me['pseudo'] as String
                    : portraitNames[int.parse(face)];
                final missing = (chosen['unlock_xp'] as int) - xp;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      key: _hero,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: color.withValues(alpha: .5)),
                        gradient: RadialGradient(
                          center: const Alignment(-.7, 0),
                          radius: 1.15,
                          colors: [
                            color.withValues(alpha: .33),
                            const Color(0xFF101525),
                            const Color(0xFF090E19),
                          ],
                        ),
                      ),
                      child: Row(
                        children: [
                          Avatar(
                            me['pseudo'] as String?,
                            size: math.min(
                              138.0,
                              MediaQuery.sizeOf(context).width * .32,
                            ),
                            cosmetic: frame,
                            portrait: face,
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  tr('APERÇU', 'PREVIEW'),
                                  style: context.text.labelSmall!.copyWith(
                                    color: color,
                                    letterSpacing: 2,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  title,
                                  style: context.text.headlineSmall!.copyWith(
                                    color: Colors.white,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  _name(frame),
                                  style: context.text.bodyMedium!.copyWith(
                                    color: Colors.white70,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  '${num0(xp)} XP',
                                  style: context.text.titleSmall!.copyWith(
                                    color: color,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (!unlocked)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          tr(
                            'Cadre en aperçu · encore ${num0(missing)} XP',
                            'Frame preview · ${num0(missing)} XP to go',
                          ),
                        ),
                      ),
                    if (current.hasError)
                      OutlinedButton(
                        onPressed: () => ref.invalidate(
                          portraitProvider(me['id'].toString()),
                        ),
                        child: Text(
                          tr('Recharger mon portrait', 'Reload portrait'),
                        ),
                      )
                    else
                      AsyncButton(
                        dirty
                            ? (!unlocked
                                  ? tr(
                                      'Enregistrer le portrait seul',
                                      'Save portrait only',
                                    )
                                  : tr(
                                      'Enregistrer mon style',
                                      'Save my style',
                                    ))
                            : unlocked
                            ? tr('Style actuel', 'Current style')
                            : tr('Cadre verrouillé', 'Frame locked'),
                        !dirty || _busy || !current.hasValue
                            ? null
                            : () => _save(
                                me,
                                face,
                                unlocked ? frame : equipped,
                                unlocked,
                              ),
                        icon: !dirty && !unlocked
                            ? Icons.lock_outline
                            : Icons.check,
                      ),
                    const SizedBox(height: 16),
                    SegmentedButton<bool>(
                      segments: [
                        ButtonSegment(
                          value: false,
                          label: Text(tr('Avatars', 'Avatars')),
                        ),
                        ButtonSegment(
                          value: true,
                          label: Text(tr('Cadres', 'Frames')),
                        ),
                      ],
                      selected: {_frames},
                      onSelectionChanged: (v) =>
                          setState(() => _frames = v.first),
                    ),
                    const SizedBox(height: 16),
                    if (!_frames) ...[
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _pick,
                            icon: const Icon(
                              Icons.add_photo_alternate_outlined,
                            ),
                            label: Text(
                              tr('Choisir une photo', 'Choose photo'),
                            ),
                          ),
                          if (hasPhoto && face != current.value)
                            TextButton(
                              onPressed: () =>
                                  _showPreview(() => _preview = null),
                              child: Text(tr('Ma photo', 'My photo')),
                            ),
                          TextButton(
                            onPressed: () =>
                                _showPreview(() => _preview = 'initial'),
                            child: Text(tr('Mon initiale', 'My initial')),
                          ),
                        ],
                      ),
                      Text(
                        hasPhoto && _preview != null && face != current.value
                            ? tr(
                                'Enregistrer remplacera ta photo actuelle.',
                                'Saving will replace your current photo.',
                              )
                            : tr(
                                'Ton portrait apparaît sur ton profil et ta carte à partager.',
                                'Your portrait appears on your profile and shareable card.',
                              ),
                        style: context.text.bodySmall,
                      ),
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (context, c) {
                          final cols = c.maxWidth > 540 ? 5 : 3;
                          final w = (c.maxWidth - 10 * (cols - 1)) / cols;
                          return Wrap(
                            spacing: 10,
                            runSpacing: 12,
                            children: [
                              for (final (i, name) in portraitNames.indexed)
                                _Tile(
                                  width: w,
                                  selected: face == '$i',
                                  label: name,
                                  color: context.pv.accent,
                                  onTap: () =>
                                      _showPreview(() => _preview = '$i'),
                                  child: Image.asset(
                                    'assets/images/vibe-$i.webp',
                                    fit: BoxFit.cover,
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ] else ...[
                      Text(
                        tr(
                          'Débloque les cadres avec ton XP. Tu gardes tous tes points.',
                          'Unlock frames with XP. You keep all your points.',
                        ),
                        style: context.text.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, c) {
                          final cols = c.maxWidth > 540 ? 3 : 2;
                          final w = (c.maxWidth - 12 * (cols - 1)) / cols;
                          return Wrap(
                            spacing: 12,
                            runSpacing: 14,
                            children: [
                              for (final item in items)
                                _Tile(
                                  width: w,
                                  label: _name(item['code'] as String),
                                  selected: frame == item['code'],
                                  color: frameAccent(item['code'] as String),
                                  onTap: () => _showPreview(
                                    () => _frame = item['code'] as String,
                                  ),
                                  detail: item['code'] == equipped
                                      ? tr('Équipé', 'Equipped')
                                      : item['unlocked'] == true
                                      ? tr('Disponible', 'Available')
                                      : '${num0(item['unlock_xp'] as int)} XP',
                                  progress: item['unlocked'] == true
                                      ? null
                                      : xp / (item['unlock_xp'] as int),
                                  child: Center(
                                    child: Avatar(
                                      me['pseudo'] as String?,
                                      size:
                                          w *
                                          (item['code'] == 'classic'
                                              ? .72
                                              : .94),
                                      portrait: face,
                                      cosmetic: item['code'] as String,
                                    ),
                                  ),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ],
                );
              }),
          ],
        ),
      ),
    );
  }
}

String _name(String code) => switch (code) {
  'violet' => tr('Orage violet', 'Violet storm'),
  'emerald' => tr('Éclat jade', 'Jade flare'),
  'gold' => tr('Couronne d’or', 'Golden crown'),
  'diamond' => tr('Ailes de glace', 'Ice wings'),
  _ => tr('Classique', 'Classic'),
};

class _Tile extends StatelessWidget {
  const _Tile({
    required this.width,
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
    required this.child,
    this.progress,
    this.detail,
  });
  final double width;
  final double? progress;
  final String label;
  final String? detail;
  final Widget child;
  final Color color;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    child: Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: context.pv.card,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(17),
          side: BorderSide(
            color: selected ? color : context.pv.line,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Column(
            children: [
              AspectRatio(
                aspectRatio: 1,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ColoredBox(color: const Color(0xFF080D16), child: child),
                    if (selected)
                      Positioned(
                        top: 7,
                        right: 7,
                        child: CircleAvatar(
                          radius: 11,
                          backgroundColor: color,
                          child: Icon(
                            Icons.check,
                            size: 17,
                            color:
                                ThemeData.estimateBrightnessForColor(color) ==
                                    Brightness.dark
                                ? Colors.white
                                : Colors.black,
                          ),
                        ),
                      ),
                    if (progress != null)
                      const Positioned(
                        top: 6,
                        left: 6,
                        child: CircleAvatar(
                          radius: 12,
                          backgroundColor: Colors.black87,
                          child: Icon(
                            Icons.lock_outline,
                            size: 15,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(9),
                child: Column(
                  children: [
                    Text(
                      label,
                      style: context.text.titleSmall,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (detail != null)
                      Text(detail!, style: context.text.bodySmall),
                    if (progress != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: LinearProgressIndicator(
                          value: progress,
                          color: color,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
