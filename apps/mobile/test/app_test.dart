import 'dart:convert';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:predvibe/core/api.dart';
import 'package:predvibe/core/demo.dart';
import 'package:predvibe/core/l10n.dart';
import 'package:predvibe/core/state.dart';
import 'package:predvibe/core/theme.dart';
import 'package:predvibe/core/widgets.dart';
import 'package:predvibe/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Serveur simulé avec pannes commandées.
class FlakyBackend extends DemoBackend {
  FlakyBackend(super.prefs);
  final fail = <String, ApiError>{};
  final calls = <(String, Json)>[];
  @override
  Future<dynamic> rpc(String fn, Json args) {
    calls.add((fn, args));
    if (fail[fn] case final e?) return Future.error(e);
    return super.rpc(fn, args);
  }
}

Future<FlakyBackend> boot(WidgetTester t, {bool player = true, Size size = const Size(390, 844), double text = 1, String lang = 'fr', String theme = 'dark'}) async {
  SharedPreferences.setMockInitialValues({'lang': lang, 'theme': theme});
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final prefs = await SharedPreferences.getInstance(), api = FlakyBackend(prefs);
  if (player) {
    await api.signUp('a@b.test', 'motdepasse');
    await api.rpc('register', {'p_pseudo': 'VibeFan', 'p_birthdate': '1990-01-01', 'p_locale': lang, 'p_country': 'CM', 'p_rules_version': '1', 'p_competitions': <int>[]});
  }
  await t.pumpWidget(ProviderScope(retry: (_, _) => null, overrides: [prefsProvider.overrideWithValue(prefs), backendProvider.overrideWithValue(api)], child: const PredVibeApp()));
  await settle(t);
  return api;
}

Future<void> settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> nav(WidgetTester t, int i) async {
  await t.tap(find.byType(NavigationDestination).at(i));
  await settle(t);
}

/// Demain : tous les matchs de démonstration y sont ouverts.
Future<void> tomorrow(WidgetTester t) async {
  await nav(t, 1);
  await t.tap(find.text('Demain').first);
  await settle(t);
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
    for (final (f, p) in [('Inter', 'Inter'), ('Montserrat', 'Montserrat')]) {
      await (FontLoader(f)..addFont(rootBundle.load('assets/fonts/$p.ttf'))).load();
    }
  });

  test('retour potentiel : mêmes valeurs que le cahier des charges', () {
    expect(payoutFor(500, [2.10]), 1050);
    expect(payoutFor(200, [1.80, 2.00, 1.50]), 1080);
    expect(payoutFor(200, [1.80, 1.50]), 540);
    expect(payoutFor(100, [1.15]), 115); // 114,999… en flottant
    expect(payoutFor(333, [1.11, 1.13]), 417);
  });

  test('libellés des marchés multisport', () {
    appLang = 'fr';
    expect(selectionName('HC-4.5:1', 'Lions', 'Aigles'), 'Lions −4,5');
    expect(selectionName('HC-4.5:2', 'Lions', 'Aigles'), 'Aigles +4,5');
    expect(selectionName('HC4.5:1', 'Lions', 'Aigles'), 'Lions +4,5');
    expect(selectionName('ML:2', 'Lions', 'Aigles'), 'Aigles');
    expect(selectionName('OU215.5:O', 'Lions', 'Aigles'), 'Plus de 215,5');
  });

  testWidgets('basketball : deux issues, pas de match nul, filtre par sport', (t) async {
    await boot(t);
    await tomorrow(t);
    await t.tap(find.text('Basketball'));
    await settle(t);
    expect(find.byType(MatchCard), findsOneWidget);
    expect(find.byType(OddsTile), findsNWidgets(2));
    await t.tap(find.byType(MatchCard));
    await settle(t);
    expect(find.text('Vainqueur, prolongation comprise'), findsOneWidget);
    expect(find.text('Match nul'), findsNothing);
  });

  testWidgets('inscription : mineur refusé, adulte crédité de 10 000 VC', (t) async {
    final api = await boot(t, player: false);
    await t.tap(find.text('Créer mon compte'));
    await settle(t);
    await t.enterText(find.byType(TextFormField).at(0), 'fan@exemple.test');
    await t.enterText(find.byType(TextFormField).at(1), 'motdepasse');
    await t.tap(find.text('Continuer'));
    await settle(t);
    expect(find.text('Ton profil de joueur'), findsOneWidget);
    final young = DateTime.now().year - 10;
    await expectLater(api.rpc('register', {'p_pseudo': 'Jeune', 'p_birthdate': '$young-01-01', 'p_locale': 'fr', 'p_country': 'CM', 'p_competitions': <int>[]}), throwsA(isA<ApiError>().having((e) => e.code, 'code', 'UNDERAGE')));
    await api.rpc('register', {'p_pseudo': 'VibeFan', 'p_birthdate': '1990-01-01', 'p_locale': 'fr', 'p_country': 'CM', 'p_competitions': <int>[]});
    ProviderScope.containerOf(t.element(find.byType(PredVibeApp))).invalidate(readProvider);
    await settle(t);
    expect(find.text(vc(10000)), findsOneWidget);
  });

  testWidgets('ticket : sélection, confirmation, débit, historique', (t) async {
    final api = await boot(t);
    await tomorrow(t);
    await t.tap(find.byType(OddsTile).first);
    await settle(t);
    await t.tap(find.textContaining('Voir mon ticket'));
    await settle(t);
    await t.tap(find.text('500'));
    await t.pump();
    await t.ensureVisible(find.text('Confirmer le pronostic'));
    await t.tap(find.text('Confirmer le pronostic'));
    await settle(t);
    expect(find.text('Pronostic enregistré'), findsOneWidget);
    expect((await api.rpc('me', {}) as Json)['balance'], 9500);
    await t.tap(find.text('Voir l’historique'));
    await settle(t);
    expect(find.text('En attente'), findsOneWidget);
    await t.ensureVisible(find.text('Simuler les résultats'));
    await t.tap(find.text('Simuler les résultats'));
    await settle(t);
    expect(find.text('En attente'), findsNothing);
  });

  testWidgets('AC09 : coupure réseau, brouillon et clé conservés, aucun reçu affiché', (t) async {
    final api = await boot(t);
    await tomorrow(t);
    await t.tap(find.byType(OddsTile).first);
    await settle(t);
    await t.tap(find.textContaining('Voir mon ticket'));
    await settle(t);
    api.fail['place_ticket'] = const ApiError('OFFLINE');
    for (var i = 0; i < 2; i++) {
      await t.ensureVisible(find.text('Confirmer le pronostic'));
      await t.tap(find.text('Confirmer le pronostic'));
      await settle(t);
    }
    expect(find.text('Pronostic enregistré'), findsNothing);
    expect(find.textContaining('Pas de connexion'), findsOneWidget);
    final keys = api.calls.where((c) => c.$1 == 'place_ticket').map((c) => c.$2['p_idempotency_key']).toSet();
    expect(keys, hasLength(1));
  });

  test('AC09 : lecture hors ligne depuis la dernière copie horodatée', () async {
    SharedPreferences.setMockInitialValues({'cache:my_squads:{}': jsonEncode({'at': '2026-12-17T10:00:00.000', 'data': [1]})});
    final prefs = await SharedPreferences.getInstance(), api = FlakyBackend(prefs)..fail['my_squads'] = const ApiError('OFFLINE')..fail['feed'] = const ApiError('OFFLINE');
    final c = ProviderContainer(retry: (_, _) => null, overrides: [prefsProvider.overrideWithValue(prefs), backendProvider.overrideWithValue(api)]);
    addTearDown(c.dispose);
    final sub = c.listen(readProvider(query('my_squads')), (_, _) {});
    final l = await c.read(readProvider(query('my_squads')).future);
    expect((l.offline, l.at.hour), (true, 10));
    expect(l.data, [1]);
    sub.close();
    final s2 = c.listen(readProvider(query('feed')), (_, _) {});
    await expectLater(c.read(readProvider(query('feed')).future), throwsA(isA<ApiError>()));
    s2.close();
  });

  testWidgets('carrousel : balayage, arrêt si animations réduites, route', (t) async {
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await boot(t);
    final pages = find.byType(PageView);
    final before = t.widget<PageView>(pages).controller!.page;
    await t.pump(const Duration(seconds: 20));
    expect(t.widget<PageView>(pages).controller!.page, before);
    await t.fling(pages, const Offset(-300, 0), 1000);
    await settle(t);
    expect(t.widget<PageView>(pages).controller!.page, 1);
  });

  testWidgets('carrousel : défilement automatique, coupé par le réglage', (t) async {
    await boot(t);
    double page() => t.widget<PageView>(find.byType(PageView)).controller!.page!;
    expect(page(), 0);
    await t.pump(const Duration(seconds: 7));
    await settle(t);
    expect(page(), 1);
    await ProviderScope.containerOf(t.element(find.byType(PredVibeApp))).read(settingsProvider.notifier).setAutoplay(false);
    await settle(t);
    final at = page();
    await t.pump(const Duration(seconds: 20));
    await settle(t);
    expect(page(), at);
  });

  testWidgets('lecteur d’écran : replier un championnat et ouvrir un match', (t) async {
    final handle = t.ensureSemantics();
    await boot(t);
    await tomorrow(t);
    final cards = find.byType(MatchCard).evaluate().length;
    t.semantics.tap(find.semantics.byPredicate((n) => n.label.startsWith('Super Ligue (démo)\n') && n.getSemanticsData().hasAction(SemanticsAction.tap)));
    await settle(t);
    expect(find.byType(MatchCard).evaluate().length, lessThan(cards));
    t.semantics.tap(find.semantics.byPredicate((n) => n.label.startsWith('Journée') && n.getSemanticsData().hasAction(SemanticsAction.tap)).first);
    await settle(t);
    expect(find.text('Pronostics'), findsOneWidget);
    handle.dispose();
  });

  test('direct : libellé honnête selon la fraîcheur', () {
    appLang = 'fr';
    Fixture f(bool fresh, int? h) => Fixture({'status': 'live', 'home_score': h, 'away_score': h, 'live': {'fresh': fresh, 'minute': '62', 'at': '2026-12-19T15:00:00Z'}});
    expect(f(true, 1).liveLabel, 'En direct · 62’');
    expect(f(false, 1).liveLabel, 'Score différé');
    expect(f(true, null).liveLabel, 'Direct indisponible');
  });

  testWidgets('score classé : enregistrement puis modification versionnée', (t) async {
    final api = await boot(t);
    ProviderScope.containerOf(t.element(find.byType(PredVibeApp))).read(routerProvider).push('/rank');
    await settle(t);
    final next = find.textContaining('Journée ').last;
    await t.tap(next);
    await settle(t);
    await t.tap(find.byIcon(Icons.add_circle_outline).first);
    await t.pump();
    await t.tap(find.text('Enregistrer 1 – 0').first);
    await settle(t);
    expect(find.textContaining('modifiable jusqu’au coup d’envoi'), findsOneWidget);
    final call = api.calls.lastWhere((c) => c.$1 == 'put_pick').$2;
    expect((call['p_home'], call['p_away'], call['p_version']), (1, 0, null));
  });

  // AC11 : aucun débordement sur petit écran, texte à 200 %, deux thèmes, deux langues.
  for (final (size, text, lang, theme) in [(const Size(320, 568), 1.0, 'fr', 'dark'), (const Size(360, 740), 2.0, 'fr', 'light'), (const Size(390, 844), 1.3, 'en', 'dark'), (const Size(1100, 800), 1.0, 'en', 'light')]) {
    testWidgets('AC11 : tous les écrans, ${size.width.round()} px, texte ×$text, $lang, $theme', (t) async {
      final api = await boot(t, size: size, text: text, lang: lang, theme: theme);
      final s = await api.rpc('create_squad', {'p_kind': 'squad', 'p_name': 'Les collègues du vendredi', 'p_description': 'Test', 'p_visibility': 'private', 'p_capacity': 20, 'p_weeks': 8, 'p_start_now': true, 'p_late_join': true}) as Json;
      final f = fixtures(await api.rpc('list_fixtures', {'p_from': DateTime.now().toIso8601String(), 'p_to': DateTime.now().add(const Duration(days: 3)).toIso8601String()})).firstWhere((f) => f.open);
      final full = Fixture(await api.rpc('get_fixture', {'p_id': f.id}) as Json);
      await api.rpc('place_ticket', {'p_stake': 100, 'p_idempotency_key': 'k1234567890', 'p_selections': [{'fixture': f.id, 'key': full.factors.keys.first, 'odds_id': 1}]});
      final container = ProviderScope.containerOf(t.element(find.byType(PredVibeApp)));
      for (final path in ['/home', '/matches', '/squads', '/history', '/history?tab=2', '/profile', '/match/${f.id}', '/rank', '/squad/${s['id']}', '/create-squad', '/stats', '/friends', '/notifications', '/settings', '/legal/rules', '/legal/sources']) {
        container.read(routerProvider).go(path);
        await settle(t);
        expect(t.takeException(), isNull, reason: path);
        final list = find.byType(Scrollable);
        if (list.evaluate().isNotEmpty) {
          await t.drag(find.byType(Scaffold).last, const Offset(0, -900), warnIfMissed: false);
          await settle(t);
          expect(t.takeException(), isNull, reason: '$path défilé');
        }
      }
    });
  }

  // Calcul exact : textContrastGuideline échantillonne à 1 px/dp et sous-estime les petits textes lissés.
  test('AC11 : contraste WCAG AA de toutes les couleurs de texte', () {
    double ratio(Color a, Color b) {
      final (x, y) = (a.computeLuminance() + .05, b.computeLuminance() + .05);
      return x > y ? x / y : y / x;
    }
    for (final b in Brightness.values) {
      final th = buildTheme(b), pv = th.extension<Pv>()!, cs = th.colorScheme;
      for (final bg in [cs.surface, pv.card, pv.raised]) {
        for (final fg in [cs.onSurface, pv.muted, pv.accent, pv.gold, pv.good, pv.bad]) {
          expect(ratio(fg, bg), greaterThanOrEqualTo(4.5), reason: '$b $fg sur $bg');
        }
      }
      expect(ratio(cs.onPrimary, cs.primary), greaterThanOrEqualTo(4.5), reason: '$b bouton');
      expect(ratio(Colors.white, violet), greaterThanOrEqualTo(4.5), reason: 'bandeau violet');
    }
  });

  testWidgets('AC11 : cibles tactiles et libellés', (t) async {
    final handle = t.ensureSemantics();
    await boot(t);
    for (final i in [0, 1, 2, 4]) {
      await nav(t, i);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    }
    handle.dispose();
  });
}
