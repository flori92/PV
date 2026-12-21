import 'dart:io';
import 'dart:convert';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:predvibe/core/media.dart';
import 'package:predvibe/core/photo_catalog.dart';
import 'package:predvibe/core/posters.dart';
import 'package:predvibe/core/state.dart';
import 'package:predvibe/core/theme.dart';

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
