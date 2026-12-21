import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:predvibe/core/photo_catalog.dart';
import 'package:predvibe/core/posters.dart';
import 'package:predvibe/core/state.dart';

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
