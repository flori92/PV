import 'dart:convert';
import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:predvibe/core/api.dart';
import 'package:predvibe/core/countries.dart';
import 'package:predvibe/core/demo.dart';
import 'package:predvibe/core/l10n.dart';
import 'package:predvibe/core/state.dart';
import 'package:predvibe/core/theme.dart';
import 'package:predvibe/core/widgets.dart';
import 'package:predvibe/features/hero_kit.dart';
import 'package:predvibe/features/home.dart';
import 'package:predvibe/features/matches.dart';
import 'package:predvibe/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Serveur simulé avec pannes commandées.
class FlakyBackend extends DemoBackend {
  FlakyBackend(super.prefs, {this.empty = false, this.unread = 0});
  final bool empty;
  int unread;
  @override
  String? cacheOwner;
  final fail = <String, ApiError>{};
  int? quizMs;
  final calls = <(String, Json)>[];
  @override
  Future<dynamic> rpc(String fn, Json args) {
    calls.add((fn, args));
    if (fail[fn] case final e?) return Future.error(e);
    if (quizMs != null && fn == 'quiz_play') {
      return super.rpc(fn, args).then((s) {
        (s['game']?['question'] as Json?)?['ms_left'] = quizMs;
        return s;
      });
    }
    if (empty && fn == 'me') {
      return super.rpc(fn, args).then((j) => j == null ? null : {...j as Json, 'balance': 0, 'unread': unread});
    }
    if (fn == 'me') return super.rpc(fn, args).then((j) => j == null ? null : {...j as Json, 'unread': unread});
    if (fn == 'my_notifications' && unread > 0) {
      unread = 0;
      return Future.value([
        {
          'kind': 'info',
          'payload': {'adjustment': 100},
          'created_at': DateTime.now().toUtc().toIso8601String(),
          'read_at': null,
        },
      ]);
    }
    return super.rpc(fn, args);
  }
}

Future<FlakyBackend> boot(
  WidgetTester t, {
  bool player = true,
  bool empty = false,
  int unread = 0,
  Size size = const Size(390, 844),
  double text = 1,
  String lang = 'fr',
  String theme = 'dark',
}) async {
  SharedPreferences.setMockInitialValues({'lang': lang, 'theme': theme});
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  t.platformDispatcher.textScaleFactorTestValue = text;
  addTearDown(t.view.reset);
  addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  final prefs = await SharedPreferences.getInstance(), api = FlakyBackend(prefs, empty: empty, unread: unread);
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
  await t.tap(find.byTooltip('Calendrier'));
  await settle(t);
  await t.tap(find.text('Demain').first);
  await settle(t);
}

void main() {
  test('les liens d’authentification reviennent au navigateur web ou à l’app native', () {
    expect(authRedirectFor(isWeb: true, baseUri: Uri.parse('https://predvibe-app.pages.dev/signup')), 'https://predvibe-app.pages.dev/');
    expect(authRedirectFor(isWeb: true, baseUri: Uri.parse('http://localhost:54821/signup')), 'http://localhost:54821/');
    expect(authRedirectFor(isWeb: false, baseUri: Uri.parse('https://predvibe-app.pages.dev/signup')), 'predvibe://login');
  });

  testWidgets('accueil mobile : une sélection survit au direct, qui ne propose aucune mise', (t) async {
    final api = await boot(t);
    await t.tap(find.text('Demain').first);
    await settle(t);
    final first = find.byType(OddsTile).first;
    await t.ensureVisible(first);
    await t.tap(first);
    await settle(t);
    expect(find.textContaining('Voir mon ticket'), findsOneWidget);
    await nav(t, 1);
    expect(find.text('En direct'), findsOneWidget);
    expect(find.byType(OddsTile), findsNothing);
    expect(find.textContaining('Voir mon ticket'), findsOneWidget);
    await nav(t, 0);
    expect(find.textContaining('Voir mon ticket'), findsOneWidget);
    expect(api.calls.any((e) => e.$1 == 'place_slip'), isFalse);
  });

  testWidgets('classement par pays indépendant des sports', (t) async {
    final api = await boot(t);
    await nav(t, 4);
    await t.tap(find.text('Cameroun'));
    await settle(t);
    expect(api.calls.any((e) => e.$1 == 'leaderboard' && e.$2['p_scope'] == 'country'), isTrue);
    await nav(t, 0);
    await t.tap(find.text('Basketball').first);
    await settle(t);
    expect(api.calls.lastWhere((e) => e.$1 == 'list_fixtures').$2['p_sport'], 'basketball');
    await t.tap(find.byTooltip('Rechercher'));
    await settle(t);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('ordinateur : le ticket latéral utilise le même brouillon que le mobile', (t) async {
    await boot(t, size: const Size(1366, 880));
    expect(find.text('Mon ticket'), findsOneWidget);
    await t.tap(find.text('Demain').first);
    await settle(t);
    final first = find.byType(OddsTile).first;
    await t.ensureVisible(first);
    await t.tap(first);
    await settle(t);
    expect(find.text('Voir mon ticket'), findsOneWidget);
    t.view.physicalSize = const Size(390, 844);
    await settle(t);
    expect(find.textContaining('Voir mon ticket (1)'), findsOneWidget);
    await t.tap(find.textContaining('Voir mon ticket (1)'));
    await settle(t);
    expect(find.text('Confirmer le pronostic'), findsOneWidget);
  });

  testWidgets('le badge des notifications disparaît après leur lecture', (t) async {
    await boot(t, unread: 2);
    expect(t.widget<Badge>(find.byType(Badge)).isLabelVisible, isTrue);

    await t.tap(find.byTooltip('Notifications, 2 non lues'));
    await settle(t);
    ProviderScope.containerOf(t.element(find.byType(PredVibeApp))).read(routerProvider).pop();
    await settle(t);

    expect(t.widget<Badge>(find.byType(Badge)).isLabelVisible, isFalse);
  });

  testWidgets('la carte joueur affiche seulement des statistiques partageables', (t) async {
    await boot(t);
    await t.tap(find.byTooltip('Profil'));
    await settle(t);
    final link = find.text('Carte joueur partageable');
    await t.ensureVisible(link);
    await t.tap(link);
    await settle(t);

    expect(find.text('Ma carte joueur'), findsOneWidget);
    expect(find.text('VibeFan'), findsOneWidget);
    expect(find.text('Choisis les informations visibles avant de partager ta carte. Ton solde reste privé.'), findsOneWidget);
    expect(find.text('10000'), findsNothing);
  });

  for (final width in [320.0, 390.0, 1280.0]) {
    testWidgets('en-tête à ${width.toInt()} px : symbole seul, il ramène à l’accueil', (t) async {
      await boot(t, size: Size(width, 844));
      final logo = find.byTooltip('PredVibe, retour à l’accueil');
      expect(logo, findsOneWidget);
      expect(t.takeException(), isNull);
      // À 390 px, « 10 000 VC » s'affiche sans être réduit.
      final wallet = find.byType(WalletChip).first;
      if (width == 390) expect(t.getRect(wallet).height, closeTo(t.getSize(wallet).height, .5));
      await t.tap(logo);
      await settle(t);
      expect(logo, findsOneWidget);
    });
  }

  testWidgets('VibeQuiz : échelle, joker, bonne réponse, puis départ avec les points', (t) async {
    final api = await boot(t);
    Future<void> tap(String text) async {
      await t.ensureVisible(find.text(text));
      await t.pump();
      await t.tap(find.text(text));
      await settle(t);
    }

    await tap('VibeQuiz');
    await tap('Commencer la partie');
    expect(find.text('Question 1 sur 15'), findsOneWidget);
    expect(find.text('Choisis une réponse'), findsOneWidget);
    await tap('50/50');
    await tap('9'); // masquée par le joker : rien ne se passe
    expect(find.text('Choisis une réponse'), findsOneWidget);
    await tap('11');
    await tap('C’est mon dernier choix');
    expect(find.text('Bonne réponse : 100 points'), findsOneWidget);
    await tap('Question 2 pour 200 points');
    await tap('Partir avec 100 points');
    expect(find.text('Partager mon score'), findsOneWidget);
    expect((await api.rpc('quiz_play', {'p_action': 'state'}) as Json)['game']['status'], 'left');
  });

  testWidgets('VibeQuiz : le minuteur arrivé à zéro termine la partie', (t) async {
    final api = await boot(t);
    api.quizMs = 1500;
    await t.ensureVisible(find.text('VibeQuiz'));
    await t.tap(find.text('VibeQuiz'));
    await settle(t);
    await t.tap(find.text('Commencer la partie'));
    await settle(t);
    // DateTime.now ne suit pas l'horloge simulée : attente réelle, avec un minuteur raccourci.
    await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    await settle(t);
    expect(find.text('Temps écoulé à la question 1.'), findsOneWidget);
  });

  testWidgets('journal inactif : ni carte du journal ni discipline sans service', (t) async {
    await boot(t);
    expect(find.text('Le journal de PredVibe AI'), findsNothing);
    for (final label in ['F1 et sports mécaniques', 'Boxe', 'Athlétisme', 'Cyclisme', 'Golf']) {
      expect(find.text(label), findsNothing);
    }
  });

  testWidgets('découvrir : la boutique est à un geste de l’accueil, et chaque page s’ouvre', (t) async {
    final api = await boot(t);
    await t.ensureVisible(find.text('Boutique'));
    await t.tap(find.text('Boutique'));
    await settle(t);
    expect(api.calls.any((call) => call.$1 == 'cosmetic_shop'), isTrue);
    await t.tap(find.byType(BackButton).last);
    await settle(t);
    await t.ensureVisible(find.text('Tout découvrir'));
    await t.tap(find.text('Tout découvrir'));
    await settle(t);
    for (final name in ['Carte joueur', 'Hall of Fame', 'VibeNation', 'VibeAcademy']) {
      await t.scrollUntilVisible(find.text(name), 200, scrollable: find.byType(Scrollable).last);
      await t.tap(find.text(name));
      await settle(t);
      expect(find.text('Découvrir'), findsNothing, reason: name);
      await t.tap(find.byType(BackButton).last);
      await settle(t);
    }
  });

  testWidgets('défis : le hub mène à VibeAcademy, sans jeton engagé', (t) async {
    final api = await boot(t);
    await t.ensureVisible(find.text('Défis'));
    await t.tap(find.text('Défis'));
    await settle(t);
    expect(api.calls.any((call) => call.$1 == 'list_challenges'), isTrue);
    expect(find.text('Aucun défi pour l’instant'), findsOneWidget);
    await t.tap(find.text('VibeAcademy'));
    await settle(t);
    await t.tap(find.text('Lire un multiplicateur'));
    await settle(t);
    expect(find.textContaining('210 VC pour 100 VC'), findsOneWidget);
  });

  testWidgets('VibeWrapped utilise les statistiques serveur sur 365 jours', (t) async {
    final api = await boot(t);
    await t.tap(find.byTooltip('Profil'));
    await settle(t);
    final link = find.text('VibeWrapped');
    await t.ensureVisible(link);
    await t.tap(link);
    await settle(t);

    expect(find.text('TON ANNÉE SPORTIVE'), findsOneWidget);
    expect(api.calls.any((call) => call.$1 == 'my_stats' && call.$2['p_days'] == 365), isTrue);
  });

  testWidgets('VibeAI compare uniquement des données sourcées et passées', (t) async {
    final api = await boot(t);
    ProviderScope.containerOf(t.element(find.byType(PredVibeApp))).read(routerProvider).push('/vibe-ai');
    await settle(t);

    expect(find.text('Comparer deux équipes'), findsOneWidget);
    expect(find.textContaining('Pas d’IA générative'), findsOneWidget);
    await t.tap(find.byType(DropdownButtonFormField<int>).at(0));
    await settle(t);
    await t.tap(find.text('Lions du Littoral · Football').last);
    await settle(t);
    await t.tap(find.byType(DropdownButtonFormField<int>).at(1));
    await settle(t);
    await t.tap(find.text('Aigles de Mfoundi · Football').last);
    await settle(t);

    expect(api.calls.any((call) => call.$1 == 'vibeai_compare'), isTrue);
    expect(find.text('Confrontations directes'), findsOneWidget);
    expect(find.textContaining('Résultats fictifs de démonstration'), findsWidgets);
  });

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

  test('accueil : favoris prioritaires puis autres matchs ouverts, sans doublons', () {
    Fixture match(int id, {bool open = true}) =>
        Fixture({'id': '$id', 'competition_id': id, 'favorite': id == 4, 'status': 'scheduled', 'kickoff': DateTime.now().add(Duration(days: id)).toIso8601String(), 'open': open});
    final matches = [match(1), match(2, open: false), match(3), match(4), match(5), match(6)];
    expect(upcomingMatches(matches, [2, 3]).map((f) => f.id), ['3', '4', '1', '5']);
    expect(searchKey('  Saint-Étienne  '), 'saint etienne');
    expect(searchKey('Mönchengladbach'), 'monchengladbach');
  });

  testWidgets('calendrier : filtrer par statut puis revenir aux matchs du jour choisi', (t) async {
    await boot(t);
    await tomorrow(t);
    await t.tap(find.byTooltip('Filtrer par statut'));
    await settle(t);
    await t.tap(find.widgetWithText(CheckedPopupMenuItem<MatchFilter>, 'Terminés'));
    await settle(t);
    expect(find.text('Aucun match pour ce statut'), findsOneWidget);
    await t.tap(find.text('Tous les statuts'));
    await settle(t);
    expect(find.byType(MatchCard), findsWidgets);
  });

  testWidgets('calendrier : écussons face à face et logos de basket en colonne', (t) async {
    await boot(t, size: const Size(320, 660), text: 1.25);
    await tomorrow(t);
    for (final sport in ['football', 'basketball']) {
      final card = find.byWidgetPredicate((w) => w is MatchCard && w.f.sport == sport).first;
      final f = t.widget<MatchCard>(card).f;
      final logos = find.descendant(of: card, matching: find.byType(Crest));
      expect(logos, findsNWidgets(2));
      expect(t.widget<Crest>(logos.first).name, f.home);
      expect(t.widget<Crest>(logos.last).name, f.away);
      final home = t.getCenter(logos.first), away = t.getCenter(logos.last);
      if (sport == 'football') {
        final time = t.getCenter(find.descendant(of: card, matching: find.text(hour(f.kickoff))));
        expect(home.dy, closeTo(away.dy, 1));
        expect(time.dx, closeTo((home.dx + away.dx) / 2, 1));
        expect(away.dx - home.dx, greaterThan(100));
      } else {
        expect(home.dx, closeTo(away.dx, 1));
        expect(away.dy - home.dy, greaterThan(30));
        expect(t.widget<Crest>(logos.first).round, isTrue);
      }
    }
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

  testWidgets('sports : la navigation révèle les filtres hors écran', (t) async {
    final api = await boot(t, size: const Size(1600, 900));
    await t.tap(find.byTooltip('Calendrier'));
    await settle(t);
    final nextSports = find.byTooltip('Sports suivants');
    expect(nextSports, findsOneWidget);
    await t.tap(nextSports);
    await t.pumpAndSettle();
    expect(find.text('Tennis'), findsOneWidget);
    await t.tap(find.text('Tennis'));
    await settle(t);
    expect(api.calls.any((call) => call.$1 == 'list_fixtures' && call.$2['p_sport'] == 'tennis'), isTrue);
  });

  testWidgets('réglages : le rappel des matchs favoris est désactivable', (t) async {
    final api = await boot(t);
    await t.tap(find.byTooltip('Profil'));
    await settle(t);
    await t.tap(find.byTooltip('Réglages'));
    await settle(t);
    final reminder = find.text('Rappel avant les matchs favoris');
    await t.dragUntilVisible(reminder, find.byType(ListView).last, const Offset(0, -300));
    await t.ensureVisible(reminder);
    await settle(t);
    await t.tap(reminder);
    await settle(t);
    expect(api.calls.any((call) => call.$1 == 'update_settings' && ((call.$2['p'] as Json)['notif'] as Json)['kickoff'] == false), isTrue, reason: api.calls.map((c) => c.$1).toList().reversed.take(6).join(', '));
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
    final residence = find.text('Choisir mon pays');
    await t.ensureVisible(residence);
    await t.tap(residence);
    await settle(t);
    await t.enterText(find.byType(TextField).last, 'cameroun');
    await settle(t);
    await t.tap(find.text('Cameroun').last);
    await settle(t);
    expect(find.text('Cameroun'), findsOneWidget);
    final young = DateTime.now().year - 10;
    await expectLater(
      api.rpc('register', {'p_pseudo': 'Jeune', 'p_birthdate': '$young-01-01', 'p_locale': 'fr', 'p_country': 'CM', 'p_competitions': <int>[]}),
      throwsA(isA<ApiError>().having((e) => e.code, 'code', 'UNDERAGE')),
    );
    await api.rpc('register', {'p_pseudo': 'VibeFan', 'p_birthdate': '1990-01-01', 'p_locale': 'fr', 'p_country': 'CM', 'p_competitions': <int>[]});
    ProviderScope.containerOf(t.element(find.byType(PredVibeApp))).invalidate(readProvider);
    await settle(t);
    expect(find.text(vc(10000)), findsOneWidget);
  });

  testWidgets('ticket à zéro VC, accès gratuit à VibeRank sans débit', (t) async {
    final api = await boot(t, empty: true);
    await tomorrow(t);
    await t.tap(find.byType(OddsTile).first);
    await settle(t);
    await t.tap(find.textContaining('Voir mon ticket'));
    await settle(t);
    expect(find.text('Jetons manquants'), findsOneWidget);
    final free = find.text('Jouer gratuitement');
    await t.ensureVisible(free);
    await settle(t);
    await t.tap(free);
    await settle(t);
    expect(find.text('Mes scores'), findsOneWidget);
    expect(api.calls.any((c) => c.$1 == 'place_slip'), isFalse);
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
    api.fail['place_slip'] = const ApiError('OFFLINE');
    for (var i = 0; i < 2; i++) {
      await t.ensureVisible(find.text('Confirmer le pronostic'));
      await t.tap(find.text('Confirmer le pronostic'));
      await settle(t);
    }
    expect(find.text('Pronostic enregistré'), findsNothing);
    expect(find.textContaining('Pas de connexion'), findsOneWidget);
    final keys = api.calls.where((c) => c.$1 == 'place_slip').map((c) => c.$2['p_idempotency_key']).toSet();
    expect(keys, hasLength(1));
  });

  test('AC09 : lecture hors ligne depuis la dernière copie horodatée', () async {
    SharedPreferences.setMockInitialValues({
      'cache:v2:player:my_squads:{}': jsonEncode({
        'at': '2026-12-17T10:00:00.000',
        'data': [1],
      }),
    });
    final prefs = await SharedPreferences.getInstance(),
        api = FlakyBackend(prefs)
          ..cacheOwner = 'player'
          ..fail['my_squads'] = const ApiError('OFFLINE')
          ..fail['feed'] = const ApiError('OFFLINE');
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

  test('ouverture : copie récente affichée tout de suite, puis remplacée une seule fois par le réseau', () async {
    SharedPreferences.setMockInitialValues({
      'cache:v2:player:my_squads:{}': jsonEncode({'at': DateTime.now().subtract(const Duration(hours: 1)).toUtc().toIso8601String(), 'data': ['ancien']}),
    });
    final prefs = await SharedPreferences.getInstance(), api = FlakyBackend(prefs)..cacheOwner = 'player';
    final c = ProviderContainer(retry: (_, _) => null, overrides: [prefsProvider.overrideWithValue(prefs), backendProvider.overrideWithValue(api)]);
    addTearDown(c.dispose);
    final session = c.listen(sessionProvider, (_, _) {});
    addTearDown(session.close);
    await c.read(sessionProvider.future);
    final q = readProvider(query('my_squads'));
    final sub = c.listen(q, (_, _) {});
    addTearDown(sub.close);
    final first = await c.read(q.future);
    expect(first.data, ['ancien']);
    expect(first.offline, isFalse);
    expect(api.calls.where((x) => x.$1 == 'my_squads'), isEmpty); // affiché sans attendre le serveur
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(api.calls.where((x) => x.$1 == 'my_squads'), hasLength(1));
    expect(c.read(q).value!.data, isNot(['ancien']));
    c.invalidate(q); // après une action du joueur : toujours le serveur, jamais la copie
    await c.read(q.future);
    expect(api.calls.where((x) => x.$1 == 'my_squads'), hasLength(2));
  });

  test('cache : aucun accès croisé, cache corrompu écarté, administration exclue', () async {
    SharedPreferences.setMockInitialValues({
      'cache:v2:a:my_squads:{}': jsonEncode({
        'at': '2026-12-17T10:00:00Z',
        'data': ['privé'],
      }),
      'cache:v2:b:feed:{}': '{',
      'cache:v2:b:admin_me:{}': jsonEncode({
        'at': '2026-12-17T10:00:00Z',
        'data': {'role': 'support'},
      }),
    });
    final prefs = await SharedPreferences.getInstance(), api = FlakyBackend(prefs)..cacheOwner = 'b';
    final c = ProviderContainer(retry: (_, _) => null, overrides: [prefsProvider.overrideWithValue(prefs), backendProvider.overrideWithValue(api)]);
    addTearDown(c.dispose);
    final session = c.listen(sessionProvider, (_, _) {});
    addTearDown(session.close);
    await c.read(sessionProvider.future).timeout(const Duration(seconds: 2));
    for (final fn in ['my_squads', 'feed', 'admin_me']) {
      api.fail[fn] = const ApiError('OFFLINE');
      final sub = c.listen(readProvider(query(fn)), (_, _) {});
      await expectLater(c.read(readProvider(query(fn)).future).timeout(const Duration(seconds: 2)), throwsA(isA<ApiError>().having((e) => e.offline, 'offline', true)));
      sub.close();
    }
    expect(prefs.containsKey('cache:v2:b:feed:{}'), isFalse);
    expect(prefs.containsKey('cache:v2:a:my_squads:{}'), isTrue);
  });

  testWidgets('ticket : clé stable, réponse tardive et déconnexion', (t) async {
    final api = await boot(t);
    final c = ProviderScope.containerOf(t.element(find.byType(PredVibeApp)));
    final slip = c.read(slipProvider.notifier);
    slip.toggle(Pick('id', 'A', 'B', DateTime.now().add(const Duration(days: 1)), '1N2:1', 2, 1));
    final old = c.read(slipProvider);
    slip.stake(100);
    expect(c.read(slipProvider).key, old.key);
    slip.stake(250);
    slip.clearIfUnchanged(old);
    expect(c.read(slipProvider).picks, hasLength(1));
    await api.signOut();
    await settle(t);
    expect(c.read(slipProvider).picks, isEmpty);
  });

  testWidgets('démo : un seul débit par clé et trois tickets par match', (t) async {
    final api = await boot(t);
    final now = DateTime.now();
    final f = fixtures(await api.rpc('list_fixtures', {'p_from': now.toIso8601String(), 'p_to': now.add(const Duration(days: 2)).toIso8601String()})).firstWhere((f) => f.open);
    final pick = {'fixture': f.id, 'key': f.odds.keys.first, 'odds_id': f.oddsId};
    Future<dynamic> play(String id, {int stake = 100, int count = 1}) =>
        api.rpc('place_ticket', {'p_stake': stake, 'p_idempotency_key': id, 'p_selections': List.filled(count, pick)});
    Matcher code(String value) => throwsA(isA<ApiError>().having((e) => e.code, 'code', value));
    await expectLater(play('repeated', count: 2), code('INVALID_SELECTIONS'));
    await expectLater(play('invalid', stake: 99), code('INVALID_STAKE'));
    expect(await play('first'), await play('first'));
    await expectLater(play('first', stake: 200), code('IDEMPOTENCY_CONFLICT'));
    await play('second');
    await play('third');
    await expectLater(play('fourth'), code('LIMIT_REACHED'));
    expect((await api.rpc('me', {}) as Json)['balance'], 9700);
  });

  test('couleurs de l’affiche : clubs connus distincts, repli stable', () {
    expect(kitFor('Cleveland Cavaliers').primary, isNot(kitFor('New York Knicks').primary));
    expect(kitFor('Équipe inconnue XYZ').primary, kitFor('Équipe inconnue XYZ').primary);
    expect(kitFor('Brooklyn Nets').primary.computeLuminance(), greaterThan(.08));
  });

  testWidgets('affiche du jour : écussons face à face, lisible sur petit écran', (t) async {
    await boot(t, size: const Size(320, 568));
    expect(find.text('AFFICHE DU JOUR'), findsWidgets);
    expect(find.byType(HeroDuel), findsWidgets);
    expect(find.text('VS'), findsWidgets);
    expect(t.takeException(), isNull);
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
    Fixture f(bool fresh, int? h) => Fixture({
      'status': 'live',
      'home_score': h,
      'away_score': h,
      'live': {'fresh': fresh, 'minute': '62', 'at': DateTime.now().toUtc().toIso8601String()},
    });
    expect(f(true, 1).liveLabel, 'En direct · 62’');
    expect(f(false, 1).liveLabel, 'Score différé');
    expect(f(true, null).liveLabel, 'Direct indisponible');
    final now = DateTime.utc(2026, 12, 17, 18);
    Fixture at(int seconds, {int? away = 0}) => Fixture({
      'status': 'live',
      'home_score': 1,
      'away_score': away,
      'live': {'fresh': true, 'at': now.subtract(Duration(seconds: seconds)).toIso8601String()},
    });
    expect(at(179).freshAt(now), isTrue);
    expect(at(180).freshAt(now), isFalse);
    expect(at(-1).freshAt(now), isFalse);
    expect(at(10, away: null).homeScore, isNull);
    expect(at(10, away: null).liveLabel, 'Direct indisponible');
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
    await expectLater(api.rpc('put_pick', call), throwsA(isA<ApiError>().having((e) => e.code, 'code', 'VERSION_CONFLICT')));
    final updated = await api.rpc('put_pick', {...call, 'p_home': 2, 'p_version': 1}) as Json;
    expect((updated['home'], updated['version']), (2, 2));
  });

  // AC11 : aucun débordement sur petit écran, texte à 200 %, deux thèmes, deux langues.
  for (final (size, text, lang, theme) in [
    (const Size(320, 568), 1.0, 'fr', 'dark'),
    (const Size(360, 740), 2.0, 'fr', 'light'),
    (const Size(390, 844), 1.3, 'en', 'dark'),
    (const Size(1100, 800), 1.0, 'en', 'light'),
  ]) {
    testWidgets('AC11 : tous les écrans, ${size.width.round()} px, texte ×$text, $lang, $theme', (t) async {
      final api = await boot(t, size: size, text: text, lang: lang, theme: theme);
      final s = await api.rpc('create_squad', {
        'p_kind': 'squad',
        'p_name': 'Les collègues du vendredi',
        'p_description': 'Test',
        'p_visibility': 'private',
        'p_capacity': 20,
        'p_weeks': 8,
        'p_start_now': true,
        'p_late_join': true,
      }) as Json;
      final f = fixtures(await api.rpc('list_fixtures', {'p_from': DateTime.now().toIso8601String(), 'p_to': DateTime.now().add(const Duration(days: 3)).toIso8601String()}))
          .firstWhere((f) => f.open);
      final full = Fixture(await api.rpc('get_fixture', {'p_id': f.id}) as Json);
      await api.rpc('place_ticket', {
        'p_stake': 100,
        'p_idempotency_key': 'k1234567890',
        'p_selections': [
          {'fixture': f.id, 'key': full.factors.keys.first, 'odds_id': 1},
        ],
      });
      final container = ProviderScope.containerOf(t.element(find.byType(PredVibeApp)));
      for (final path in [
        '/home',
        '/live',
        '/standings',
        '/matches',
        '/squads',
        '/history',
        '/history?tab=2',
        '/profile',
        '/match/${f.id}',
        '/rank',
        '/division',
        '/hall-of-fame',
        '/vibe-ai',
        '/squad/${s['id']}',
        '/create-squad',
        '/stats',
        '/player-card',
        '/quiz',
        '/wrapped',
        '/cosmetics',
        '/teams',
        '/trends',
        '/friends',
        '/notifications',
        '/discover',
        '/challenges',
        '/create-challenge',
        '/nation',
        '/awards',
        '/academy',
        '/settings',
        '/legal/rules',
        '/legal/sources',
      ]) {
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
      expect(ratio(Colors.white, carbon), greaterThanOrEqualTo(4.5), reason: 'bandeau de démonstration');
    }
  });

  testWidgets('AC11 : cibles tactiles et libellés', (t) async {
    final handle = t.ensureSemantics();
    await boot(t);
    for (final i in [0, 1, 2, 3, 4]) {
      await nav(t, i);
      await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    }
    handle.dispose();
  });

  test('les invitations acceptent uniquement le format des codes du serveur', () {
    expect(invitationCode(Uri.parse('predvibe://invite/abcd2345')), 'ABCD2345');
    for (final link in [
      'predvibe://invite/ABCDEFGH?next=/profile',
      'predvibe://login/ABCDEFGH',
      'predvibe://invite/ABCDE%26FG',
      'predvibe://invite/ABCD%2F345',
      'predvibe://invite/A0000000',
      'predvibe://invite/ABCD2345/extra',
      'predvibe://foo@invite/ABCD2345',
      'https://invite/ABCD2345',
    ]) {
      expect(invitationCode(Uri.parse(link)), isNull);
    }
  });

  test('pays et villes se comparent sans accents', () {
    expect(fold('Yaoundé'), fold('YAOUNDE'));
    expect(fold(' Saint-Louis '), fold('saint louis'));
    expect(countries.values.where((c) => fold(c.$1).contains(fold('cote d\'ivoire'))).length, 1);
    expect([flag('CM'), flag('Cameroun'), flag('Europe'), flag('Démo')], ['🇨🇲', '🇨🇲', '🇪🇺', '']);
    expect(zoneName({'zone_kind': 'continent', 'zone_value': 'AF'}), isNot('AF'));
  });
}
