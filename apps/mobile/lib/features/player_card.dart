import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../core/api.dart';
import '../core/l10n.dart';
import '../core/state.dart';
import '../core/theme.dart';
import '../core/widgets.dart';

class PlayerCardPage extends ConsumerStatefulWidget {
  const PlayerCardPage({super.key});
  @override
  ConsumerState<PlayerCardPage> createState() => _PlayerCardPageState();
}

class _PlayerCardPageState extends ConsumerState<PlayerCardPage> {
  final _cardKey = GlobalKey();
  bool _portrait = true, _sharing = false, _level = true, _accuracy = true, _trophies = true;

  Future<void> _share(Json me) async {
    if (_sharing) return;
    final sharePositionOrigin = Offset.zero & MediaQuery.sizeOf(context);
    setState(() => _sharing = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final object = _cardKey.currentContext?.findRenderObject();
      if (object is! RenderRepaintBoundary) {
        throw StateError('Player card is not ready to export.');
      }
      final image = await object.toImage(pixelRatio: 3);
      try {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) throw StateError('Player card could not be encoded.');
        final bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        final result = await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile.fromData(
                bytes,
                name: 'predvibe-player-card.png',
                mimeType: 'image/png',
              ),
            ],
            text: tr(
              'Mon profil PredVibe${_level ? ' : niveau ${me['level']},' : ' :'} ${me['picks_played']} scores joués. Jeu gratuit, sans mise.',
              'My PredVibe profile${_level ? ': level ${me['level']},' : ':'} ${me['picks_played']} predictions. Free game, no stakes.',
            ),
            sharePositionOrigin: sharePositionOrigin,
          ),
        );
        if (mounted && result.status == ShareResultStatus.unavailable) {
          toast(
            context,
            tr(
              'Le partage direct n’est pas disponible sur cet appareil.',
              'Direct sharing is unavailable on this device.',
            ),
          );
        }
      } finally {
        image.dispose();
      }
    } on PlatformException catch (e) {
      if (mounted) {
        toast(
          context,
          e.message ??
              tr(
                'Impossible de partager la carte.',
                'Could not share the card.',
              ),
        );
      }
    } on MissingPluginException {
      if (mounted) {
        toast(
          context,
          tr(
            'Le partage n’est pas disponible dans cette version.',
            'Sharing is unavailable in this build.',
          ),
        );
      }
    } on UnsupportedError {
      if (mounted) {
        toast(
          context,
          tr(
            'Le partage d’images n’est pas pris en charge ici.',
            'Image sharing is not supported here.',
          ),
        );
      }
    } on StateError catch (e) {
      if (mounted) toast(context, e.message.toString());
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Widget _card(BuildContext context, Json me) {
    final t = context.text;
    final xp = me['xp'] as int;
    final played = me['picks_played'] as int;
    final hits = me['picks_hit'] as int;
    final trophies = (me['trophies'] as List? ?? const []).length;
    return RepaintBoundary(
      key: _cardKey,
      child: AspectRatio(
        aspectRatio: 4 / 5.45,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color.alphaBlend(frameAccent(me['cosmetic'] as String?).withValues(alpha:.22), const Color(0xFF0B1018)), const Color(0xFF101722), const Color(0xFF0B1018)],
            ),
            border: Border.all(color: frameAccent(me['cosmetic'] as String?), width: 1.5),
          ),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.bolt, color: lime, size: 22),
                    const SizedBox(width: 6),
                    Text(
                      'PREDVIBE',
                      style: t.labelLarge!.copyWith(
                        color: lime,
                        letterSpacing: 2,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      tr('CARTE JOUEUR', 'PLAYER CARD'),
                      style: t.labelSmall!.copyWith(color: Colors.white70),
                    ),
                  ],
                ),
                const Spacer(),
                Center(
                  child: MyAvatar(me,size: MediaQuery.sizeOf(context).width<365 ? 74 : 106,hide:!_portrait),
                ),
                const SizedBox(height: 12),
                Text(
                  me['pseudo'] as String,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.headlineMedium!.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                Center(child: RankBadge(me['grade'] as String)),
                const SizedBox(height: 6),
                if (_level)
                  Text(
                    tr('Niveau ${me['level']}', 'Level ${me['level']}'),
                    textAlign: TextAlign.center,
                    style: t.titleMedium!.copyWith(color: lime),
                  ),
                const Spacer(),
                Row(
                  children: [
                    if (_accuracy)
                      _Stat(
                        label: tr('PRÉCISION', 'ACCURACY'),
                        value: percent(hits, played),
                      ),
                    _Stat(label: tr('SCORES', 'PICKS'), value: num0(played)),
                    if (_trophies)
                      _Stat(
                        label: tr('TROPHÉES', 'TROPHIES'),
                        value: num0(trophies),
                      ),
                  ],
                ),
                if (_level) ...[
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: LinearProgressIndicator(
                    value: xp % 250 / 250,
                    minHeight: 7,
                    color: lime,
                    backgroundColor: Colors.white24,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  tr(
                    '${num0(xp % 250)} XP vers le niveau ${(me['level'] as int) + 1}',
                    '${num0(xp % 250)} XP to level ${(me['level'] as int) + 1}',
                  ),
                  textAlign: TextAlign.center,
                  style: t.bodySmall!.copyWith(color: Colors.white70),
                ),
                ],
                const Spacer(),
                Text(
                  tr(
                    'Le sport, entre amis. Gratuit et sans mise.',
                    'Sport, with friends. Free, no stakes.',
                  ),
                  textAlign: TextAlign.center,
                  style: t.bodySmall!.copyWith(color: Colors.white70),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(tr('Ma carte joueur', 'My player card'))),
    body: SafeArea(
      child: PageList(
        children: [
          Text(
            tr(
              'Choisis les informations visibles avant de partager ta carte. Ton solde reste privé.',
              'Choose what appears on your card. Your balance stays private.',
            ),
            style: context.text.bodyMedium,
          ),
          const SizedBox(height: 16),
          Consumer(
            builder: (context, ref, _) {
              final me = ref.watch(profileProvider);
              if (me == null) return const Skeleton(rows: 5);
              final label = tr(
                'Carte joueur ${me['pseudo']}, niveau ${me['level']}, précision ${percent(me['picks_hit'] as int, me['picks_played'] as int)}, ${me['trophies'].length} trophées.',
                'Player card for ${me['pseudo']}, level ${me['level']}, ${percent(me['picks_hit'] as int, me['picks_played'] as int)} accuracy, ${me['trophies'].length} trophies.',
              );
              return Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 400),
                  child: Semantics(
                    container: true,
                    label: label,
                    child: ExcludeSemantics(
                      child: MediaQuery(
                        data: MediaQuery.of(context)
                            .copyWith(textScaler: TextScaler.noScaling),
                        child: _card(context, me),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(onPressed:()=>context.push('/cosmetics'),icon:const Icon(Icons.add_a_photo_outlined),label:Text(tr('Photo, avatar et cadre','Photo, avatar & frame'))),
          for (final (label, value, set) in [
            (tr('Afficher mon portrait','Show my portrait'),_portrait,(bool v)=>_portrait=v),
            (tr('Afficher mon niveau', 'Show my level'), _level, (bool v) => _level = v),
            (tr('Afficher ma précision', 'Show my accuracy'), _accuracy, (bool v) => _accuracy = v),
            (tr('Afficher mes trophées', 'Show my trophies'), _trophies, (bool v) => _trophies = v),
          ])
            SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(label), value: value, onChanged: (v) => setState(() => set(v))),
          const SizedBox(height: 8),
          Consumer(
            builder: (context, ref, _) {
              final me = ref.watch(profileProvider);
              return AsyncButton(
                tr('Partager ma carte', 'Share my card'),
                me == null || (_portrait && !ref.watch(portraitProvider(me['id'].toString())).hasValue) ? null : () => _share(me),
                icon: Icons.ios_share,
              );
            },
          ),
        ],
      ),
    ),
  );
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Text(
          value,
          style: context.text.titleLarge!.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          style: context.text.labelSmall!.copyWith(color: Colors.white60),
        ),
      ],
    ),
  );
}
