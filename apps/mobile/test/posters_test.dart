import 'dart:io';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:predvibe/core/api.dart';
import 'package:predvibe/core/l10n.dart';
import 'package:predvibe/core/media.dart';
import 'package:predvibe/core/photo_catalog.dart';
import 'package:predvibe/core/posters.dart';
import 'package:predvibe/core/state.dart';
import 'package:predvibe/core/theme.dart';
import 'package:predvibe/core/widgets.dart';
import 'package:predvibe/features/history.dart';
import 'package:predvibe/features/vibe_wrapped.dart';
import 'package:predvibe/features/videos.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Fixture game(String sport, String home, String away) => Fixture({
    'id': 'demo123',
    'sport': sport,
    'home': home,
    'away': away,
    'kickoff': '2027-01-02T18:00:00Z',
  });

  test('Les archives sont réservées au club qui reçoit', () {
    expect(
      posterName(game('football', '  Chelsea FC ', 'Arsenal')),
      clubPhotos['chelsea'],
    );
    expect(posterName(game('football', 'Rio Ave', 'Benfica')), 'football-alt');
    expect(posterName(game('basketball', 'Chelsea', 'Arsenal')), 'basketball');
    expect(
      posterName(game('football', 'Chelsea U21', 'Arsenal')),
      isNot(clubPhotos['chelsea']),
    );
  });

  testWidgets('Photo du serveur : légende affichée, repli sur l’affiche embarquée', (t) async {
    Future<void> show(Map<String, dynamic> extra) => t.pumpWidget(MaterialApp(
      home: MatchPoster(Fixture({...game('football', 'Rio Ave', 'Benfica').j, ...extra})),
    ));
    await show({});
    expect(find.byType(CachedNetworkImage), findsNothing);
    await show({'photo': {'url': '/stades/q1.webp', 'kind': 'match', 'caption': 'Finale 2024', 'credit': 'X'}});
    expect(find.byType(CachedNetworkImage), findsOneWidget);
    expect(find.text('Finale 2024'), findsOneWidget);
    expect(photoUrl('/stades/q1.webp'), 'https://app.predvibe.app/stades/q1.webp');
    expect(photoUrl('https://abc.supabase.co/x.jpg'), 'https://abc.supabase.co/x.jpg');
  });

  testWidgets('Vidéos et photos de joueurs tiennent sur un petit écran, texte agrandi', (t) async {
    await initializeDateFormatting();
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final f = Fixture({...game('football', 'Rio Ave', 'Benfica').j, 'photo': {'url': '/stades/q1.webp', 'kind': 'player', 'caption': 'Joueur', 'credit': 'X'}});
    await t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: MediaQuery(
      data: const MediaQueryData(size: Size(320, 568), textScaler: TextScaler.linear(1.6), disableAnimations: true),
      child: Scaffold(body: ListView(children: [
        PhotoCard(f, (_) => const SizedBox(height: 120, child: Text('contenu'))),
        VideoRail([{'id': 'abcdefghijk', 'title': 'Un titre très long pour une vidéo officielle de championnat ' * 2, 'channel': 'Une chaîne officielle au nom long', 'at': '2026-12-21T10:00:00Z'}]),
        const VideoRail([]),
      ])),
    )));
    expect(find.text('Vidéos officielles'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Émission : annoncée, en direct, puis retirée', (t) async {
    await initializeDateFormatting();
    String at(int h) => DateTime.now().add(Duration(hours: h)).toUtc().toIso8601String();
    Future<void> show(int from, int to, {String? video = 'abcdefghijk'}) => t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: Scaffold(body: ListView(children: [
      LiveStage({'id': 1, 'title_fr': 'Le débrief', 'title_en': 'The debrief', 'platform': video == null ? 'tiktok' : 'youtube', 'video': video, 'link': 'https://www.tiktok.com/@predvibe/live', 'starts_at': at(from), 'ends_at': at(to)}),
    ]))));
    await show(3, 4);
    expect(find.textContaining('Bientôt en direct'), findsOneWidget);
    expect(find.byIcon(Icons.play_arrow_rounded), findsNothing);
    await show(-1, 1);
    expect(find.text('EN DIRECT'), findsOneWidget);
    await t.tap(find.text('EN DIRECT'));
    await t.pump();
    expect(find.text('EN DIRECT'), findsNothing); // le lecteur a pris la place de la carte
    await show(-1, 1, video: null);
    expect(find.text('À suivre sur TikTok'), findsOneWidget);
    await show(-3, -1);
    expect(find.text('Le débrief'), findsNothing);
    expect(t.takeException(), isNull);
  });

  testWidgets('Rail de vidéos : glisse au doigt, à la souris et avec les flèches', (t) async {
    await initializeDateFormatting();
    for (final (kind, width) in [(PointerDeviceKind.touch, 390.0), (PointerDeviceKind.mouse, 390.0), (PointerDeviceKind.mouse, 1000.0)]) {
      t.view.physicalSize = Size(width, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(MaterialApp(key: UniqueKey(), scrollBehavior: const DragScroll(), theme: buildTheme(Brightness.dark), home: Scaffold(body: ListView(children: [
        VideoRail([for (var i = 0; i < 12; i++) {'id': 'abcdefghij$i', 'title': 'Vidéo $i', 'channel': 'C', 'at': '2026-12-21T10:00:00Z'}]),
      ]))));
      double at() => t.state<ScrollableState>(find.descendant(of: find.byType(VideoRail), matching: find.byType(Scrollable))).position.pixels;
      if (width > 700) {
        await t.tap(find.byIcon(Icons.chevron_right));
        await t.pump();
        await t.pump(const Duration(milliseconds: 400));
      } else {
        await t.drag(find.text('Vidéo 0'), const Offset(-200, 0), kind: kind);
        await t.pump();
      }
      expect(at(), greaterThan(100), reason: '$kind $width');
    }
  });

  testWidgets('Vidéos du jour : une rubrique à la fois, rubrique vide masquée', (t) async {
    await initializeDateFormatting();
    Map<String, dynamic> v(String title) => {'id': 'abcdefghijk', 'title': title, 'channel': 'C', 'embed': true, 'at': '2026-12-21T10:00:00Z', 'fixture': null};
    await t.pumpWidget(ProviderScope(
      overrides: [readProvider(query('video_feed', {'p_sport': null})).overrideWith((ref) async => Loaded({'resume': [v('Lens – Lille, le résumé')], 'buts': [v('Les buts du soir')], 'emission': <dynamic>[]}, DateTime.now()))],
      child: MaterialApp(theme: buildTheme(Brightness.dark), home: Scaffold(body: ListView(children: const [VideoHub()]))),
    ));
    await t.pump();
    await t.pump();
    expect(find.text('Lens – Lille, le résumé'), findsOneWidget);
    expect(find.text('Émissions'), findsNothing);
    await t.tap(find.text('Buts et actions'));
    await t.pump();
    expect(find.text('Les buts du soir'), findsOneWidget);
    expect(find.text('Lens – Lille, le résumé'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('VibeWrapped : un seul total, scores classés et tickets détaillés', (t) async {
    SharedPreferences.setMockInitialValues({});
    // Cas réel : 1 score classé juste, et un combiné de 5 choix perdu avec 4 bons.
    final stats = {
      'picks': {'played': 1, 'hits': 1, 'exacts': 0, 'points': 3},
      'tickets': {'settled': 1, 'won': 0, 'staked': 100, 'returned': 0},
      'all': [{'fr': 'Football', 'en': 'Football', 'played': 6, 'won': 5}],
    };
    await t.pumpWidget(ProviderScope(
      overrides: [
        profileProvider.overrideWithValue({'pseudo': 'Awa'}),
        readProvider(query('my_stats', {'p_days': 365})).overrideWith((ref) async => Loaded(stats, DateTime.now())),
      ],
      child: MaterialApp(theme: buildTheme(Brightness.dark), home: const VibeWrappedPage()),
    ));
    await t.pump();
    await t.pump();
    expect(find.text(percent(5, 6)), findsNWidgets(2)); // en tête et pour le football : même chiffre
    expect(find.text('6'), findsOneWidget);
    expect(find.text('VibeRank : 1 bon résultat sur 1, 3 points'), findsOneWidget);
    expect(find.text('Tickets : 4 bons choix sur 5, 0 ticket gagné sur 1'), findsOneWidget);
    expect(find.text('5 justes sur 6'), findsOneWidget);
  });

  testWidgets('Combiné avec une seule erreur : « Presque réussi » et jetons rendus', (t) async {
    await initializeDateFormatting();
    expect([for (final n in [1, 2, 3, 4, 5]) rescueFor(150, n)], [0, 0, 37, 60, 75]);
    Map<String, dynamic> pick(String status) => {'fixture': 'x$status', 'home': 'Lens', 'away': 'Lille', 'kickoff': '2026-12-20T18:00:00Z', 'home_score': 1, 'away_score': 0, 'key': '1N2:1', 'factor': 1.5, 'status': status};
    Future<void> show(String status, int payout, List<String> picks) => t.pumpWidget(MaterialApp(theme: buildTheme(Brightness.dark), home: Scaffold(body: ListView(children: [
      TicketCard({'id': '1', 'stake': 150, 'status': status, 'payout': payout, 'potential': 1139, 'rescue': 75, 'created_at': '2026-12-20T10:00:00Z', 'selections': [for (final p in picks) pick(p)]}),
    ]))));
    await show('lost', 75, ['won', 'won', 'won', 'won', 'lost']);
    expect(find.text('Presque réussi'), findsOneWidget);
    expect(find.textContaining('75'), findsOneWidget);
    await show('lost', 0, ['lost', 'lost', 'won', 'won', 'won']);
    expect(find.text('Non réussi'), findsOneWidget);
    await show('pending', 0, ['won', 'pending', 'pending', 'pending', 'pending']);
    expect(find.textContaining('Si une seule erreur'), findsOneWidget);
    await show('pending', 0, ['lost', 'pending', 'pending', 'pending', 'pending']);
    expect(find.textContaining('Une erreur déjà'), findsOneWidget);
    expect(find.textContaining('Retour potentiel'), findsNothing); // le gain complet n'est plus possible
    await show('pending', 0, ['lost', 'lost', 'pending', 'pending', 'pending']);
    expect(find.text('Déjà perdu'), findsOneWidget);
  });

  testWidgets('Pourquoi cette annonce : critères lisibles, accord désactivé par défaut', (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [readProvider(query('ad_consent')).overrideWith((ref) async => Loaded(null, DateTime.now()))],
      child: MaterialApp(theme: buildTheme(Brightness.dark), home: Builder(builder: (c) => Scaffold(body: TextButton(onPressed: () => whyThisAd(c, {'why': ['city', 'team']}), child: const Text('ouvrir'))))),
    ));
    await t.tap(find.text('ouvrir'));
    await t.pumpAndSettle();
    expect(find.text('• ta ville déclarée'), findsOneWidget);
    expect(find.text('• une équipe du match affiché'), findsOneWidget);
    expect(t.widgetList<SwitchListTile>(find.byType(SwitchListTile)).map((s) => s.value), [false, false]); // habitudes et masquage des paris : rien d'activé d'office
    expect(find.text('Masquer les annonces de paris'), findsOneWidget);
  });

  test('Couverture hors ligne, noms des clubs et crédits', () {
    final catalog = jsonDecode(
      File('../../docs/photo-licenses.json').readAsStringSync(),
    ) as List;
    expect(posterSports, hasLength(17));
    expect(catalog, hasLength(photoCredits.length));
    expect(
      catalog.map((p) => p['photo']),
      unorderedEquals(clubPhotos.values.toSet()),
    );
    for (final p in catalog) {
      for (final alias in p['teams']) {
        expect(clubPhotos[alias], p['photo']);
      }
      final credit = photoCredits.singleWhere(
        (c) => c.contains(p['foreign_landing_url']),
      );
      expect(credit, contains(p['creator']));
      expect(credit, contains(p['license_url']));
    }
    for (final name in {
      ...posterSports,
      'football-alt',
      ...clubPhotos.values,
    }) {
      final image = File('assets/images/poster-$name.webp');
      expect(image.existsSync(), isTrue, reason: name);
      expect(
        String.fromCharCodes(image.readAsBytesSync().sublist(8, 12)),
        'WEBP',
      );
    }
  });
}
