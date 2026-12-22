import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'countries.dart';
import 'state.dart';

/// Démonstration locale : clubs fictifs, dates relatives au jour courant, résultats simulés.
/// Sert quand aucun serveur n'est configuré, et de faux serveur pour les tests d'interface.
class DemoBackend extends Backend {
  DemoBackend(this.prefs, {DateTime Function()? clock}) : _now = clock ?? DateTime.now {
    final raw = prefs.getString('demo');
    _s = raw == null ? _fresh() : jsonDecode(raw) as Json;
  }

  final SharedPreferences prefs;
  final DateTime Function() _now;
  late Json _s;
  final _auth = StreamController<bool>.broadcast();

  static Json _fresh() => {'in': false, 'me': null, 'ledger': <dynamic>[], 'tickets': <dynamic>[], 'picks': <String, dynamic>{}, 'favs': <dynamic>[], 'squads': <dynamic>[], 'messages': <String, dynamic>{}, 'forced': <String, dynamic>{}, 'ladder': null};

  static const _quizBank = [
    {
      'id': 1,
      'sport': 'football',
      'fr': 'Combien de joueurs une équipe aligne-t-elle au début d’un match de football ?',
      'en': 'How many players does a football team start with on the pitch?',
      'fr_choices': ['9', '10', '11', '12'],
      'en_choices': ['9', '10', '11', '12'],
      'answer': 2,
      'fr_explanation': 'Une équipe compte onze joueurs sur le terrain, gardien compris.',
      'en_explanation': 'A team has eleven players on the pitch, including the goalkeeper.',
    },
    {
      'id': 2,
      'sport': 'basketball',
      'fr': 'Combien de joueurs d’une même équipe jouent simultanément sur un terrain de basket ?',
      'en': 'How many players from one team are on court at a time in basketball?',
      'fr_choices': ['4', '5', '6', '7'],
      'en_choices': ['4', '5', '6', '7'],
      'answer': 1,
      'fr_explanation': 'Le basket se joue à cinq contre cinq sur le terrain.',
      'en_explanation': 'Basketball is played five against five on court.',
    },
    {
      'id': 3,
      'sport': 'volleyball',
      'fr': 'Combien de joueurs d’une équipe sont sur le terrain en volley en salle ?',
      'en': 'How many players from one team are on court in indoor volleyball?',
      'fr_choices': ['5', '6', '7', '8'],
      'en_choices': ['5', '6', '7', '8'],
      'answer': 1,
      'fr_explanation': 'Une équipe de volley en salle aligne six joueurs.',
      'en_explanation': 'An indoor volleyball team has six players on court.',
    },
    {
      'id': 4,
      'sport': 'rugby',
      'fr': 'Combien de joueurs composent une équipe de rugby à XV ?',
      'en': 'How many players are in a rugby union team?',
      'fr_choices': ['13', '15', '7', '11'],
      'en_choices': ['13', '15', '7', '11'],
      'answer': 1,
      'fr_explanation': 'Le rugby à XV oppose deux équipes de quinze joueurs.',
      'en_explanation': 'Rugby union is played by two teams of fifteen.',
    },
    {
      'id': 5,
      'sport': 'handball',
      'fr': 'Combien de joueurs d’une équipe sont sur le terrain en handball, gardien compris ?',
      'en': 'How many players from one handball team are on court, including the goalkeeper?',
      'fr_choices': ['6', '7', '8', '9'],
      'en_choices': ['6', '7', '8', '9'],
      'answer': 1,
      'fr_explanation': 'Une équipe de handball aligne sept joueurs, gardien compris.',
      'en_explanation': 'A handball team has seven players on court, including the goalkeeper.',
    },
  ];

  static const _clubs = ['Lions du Littoral', 'Aigles de Mfoundi', 'Étoile du Wouri', 'Union Sanaga', 'Racing Atlas', 'Northstar FC', 'Riverda FC', 'Valmont United', 'Lakeside FC', 'Redcrest FC', 'Belmont FC', 'Oakheart FC'];
  static const _bots = ['Maya_R', 'JulesPro', 'SamFoot', 'AlexK', 'Ines.B', 'KoffiStat', 'LenaGoal', 'TheoV'];
  static const _hours = [(15, 0), (18, 0), (20, 0), (21, 30)];

  // ---- session
  @override
  Stream<String?> get sessions async* {
    yield _s['in'] == true ? 'demo' : null;
    yield* _auth.stream.map((on) => on ? 'demo' : null);
  }

  @override
  String? get email => _s['in'] == true ? 'demo@predvibe.local' : null;
  Future<void> _set(bool v) async {
    _s['in'] = v;
    await _save();
    _auth.add(v);
  }

  @override
  Future<bool> signUp(String email, String password) => _set(true).then((_) => true);
  @override
  Future<void> signIn(String email, String password) => _set(true);
  @override
  Future<void> resetPassword(String email) async => throw const ApiError('DEMO_ONLY');
  @override
  Future<void> changePassword(String password) async => throw const ApiError('DEMO_ONLY');
  @override
  Future<void> signOut() => _set(false);
  Future<void> _save() async {
    final next = jsonEncode(_s);
    if (prefs.getString('demo') != next) await prefs.setString('demo', next);
  }

  // ---- calendrier
  DateTime _day(int i) {
    final e = DateTime.utc(1970).add(Duration(days: i));
    return DateTime(e.year, e.month, e.day);
  }

  int _index(DateTime d) => DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(1970)).inDays;
  DateTime get _week {
    final n = _now();
    return DateTime(n.year, n.month, n.day - (n.weekday - 1));
  }

  static double _strength(int club) => 0.8 + club * 5 % 12 / 20;

  static List<double> _poisson(double l) {
    final p = <double>[exp(-l)];
    for (var i = 1; i <= 10; i++) {
      p.add(p.last * l / i);
    }
    return p;
  }

  static int _draw(Random r, double l) {
    var u = r.nextDouble(), i = 0;
    final p = _poisson(l);
    while (i < 10 && u > p[i]) {
      u -= p[i++];
    }
    return i;
  }

  Json _fixture(int day, int slot, {bool full = false}) {
    final id = 'd$day-$slot';
    final h = (day * 5 + slot * 3) % 12;
    final a = (h + 1 + (day + slot * 2) % 11) % 12;
    final (hh, mm) = _hours[slot];
    final ko = _day(day).add(Duration(hours: hh, minutes: mm));
    final hoops = slot == 1;
    if (hoops) return _hoops(day, full);
    final lh = 1.45 * _strength(h) / _strength(a), la = 1.15 * _strength(a) / _strength(h);
    final forced = (_s['forced'] as Json)[id] as List?;
    final over = forced != null || _now().isAfter(ko.add(const Duration(hours: 2)));
    final live = !over && _now().isAfter(ko);
    final r = Random(day * 31 + slot);
    final score = forced ?? [_draw(r, lh), _draw(r, la)];
    final f = <String, num>{};
    final ph = _poisson(lh), pa = _poisson(la);
    for (var i = 0; i <= 10; i++) {
      for (var j = 0; j <= 10; j++) {
        for (final k in _keys(i, j)) {
          f[k] = (f[k] ?? 0) + ph[i] * pa[j];
        }
      }
    }
    f.updateAll((_, p) => min(8, (100 / p).round() / 100));
    f.removeWhere((_, x) => x < 1.1);
    final ranked = slot >= 2 && _day(day).weekday >= 5;
    final matchday = 1 + (_index(_week) ~/ 7) % 8;
    return {
      'id': id,
      'sport': 'football',
      'competition_id': slot.isEven ? 1 : 2,
      'has_draw': true,
      'competition': slot.isEven ? 'Super Ligue (démo)' : 'Ligue Nationale (démo)',
      'country': 'Démo',
      'round': matchday,
      'home_id': h + 1, 'away_id': a + 1,
      'home': _clubs[h],
      'away': _clubs[a],
      'kickoff': ko.toUtc().toIso8601String(),
      'venue': 'Stade fictif',
      'status': over
          ? 'finished'
          : live
          ? 'live'
          : 'scheduled',
      'home_score': over ? score[0] : null,
      'away_score': over ? score[1] : null,
      'open': !over && !live,
      'suspended': false,
      'source': 'Simulation',
      'synced_at': _now().toUtc().toIso8601String(),
      'odds_id': 1,
      'odds': {
        for (final k in const ['1N2:1', '1N2:N', '1N2:2'])
          if (f[k] != null) k: f[k],
      },
      'matchday': ranked && !ko.isBefore(_week) && ko.isBefore(_week.add(const Duration(days: 14))) ? matchday + (ko.isBefore(_week.add(const Duration(days: 7))) ? 0 : 1) : null,
      'favorite': (_s['favs'] as List).contains(id),
      'pick': _pick(id, over ? score : null),
      if (full) ...{'factors': f, 'model': 'simulation', 'home_form': _form(h, day), 'away_form': _form(a, day), 'h2h': <dynamic>[], 'table': <dynamic>[]},
    };
  }

  /// Un match de basket par jour : deux issues, écart et total.
  Json _hoops(int day, bool full) {
    const teams = ['Wouri Hoops', 'Atlas Dunkers', 'Northstar BC', 'Lakeside Five', 'Redcrest BC', 'Sanaga Giants'];
    final id = 'd$day-1', h = day % 6, a = (h + 1 + day ~/ 6 % 5) % 6, ko = _day(day).add(const Duration(hours: 18)), fav = 3 + h - a;
    final forced = (_s['forced'] as Json)[id] as List?, over = forced != null || _now().isAfter(ko.add(const Duration(hours: 2))), live = !over && _now().isAfter(ko);
    final r = Random(day), score = forced ?? [96 + fav + r.nextInt(20), 95 + r.nextInt(20)];
    // En basket, la simulation inclut les prolongations.
    if (score[0] == score[1]) score[0] = (score[0] as int) + 1;
    final home = (1 / (0.5 + fav * .03) * 100).round() / 100, away = (1 / (0.5 - fav * .03) * 100).round() / 100;
    final f = <String, num>{'ML:1': home, 'ML:2': away, 'HC-${fav.abs()}.5:1': 2.05, 'HC-${fav.abs()}.5:2': 1.95, 'OU205.5:O': 1.62, 'OU205.5:U': 2.61, 'OU211.5:O': 1.98, 'OU211.5:U': 2.02, 'OU217.5:O': 2.56, 'OU217.5:U': 1.64};
    return {
      'id': id,
      'sport': 'basketball',
      'competition_id': 3,
      'competition': 'Basket Pro (démo)',
      'country': 'Démo',
      'round': null,
      'home_id': h + 101, 'away_id': a + 101,
      'home': teams[h],
      'away': teams[a],
      'kickoff': ko.toUtc().toIso8601String(),
      'venue': 'Salle fictive',
      'status': over
          ? 'finished'
          : live
          ? 'live'
          : 'scheduled',
      'home_score': over ? score[0] : null,
      'away_score': over ? score[1] : null,
      'open': !over && !live,
      'suspended': false,
      'source': 'Simulation',
      'synced_at': _now().toUtc().toIso8601String(),
      'odds_id': 1,
      'odds': {'ML:1': home, 'ML:2': away},
      'matchday': !ko.isBefore(_week) && ko.isBefore(_week.add(const Duration(days: 14))) && _day(day).weekday >= 5 ? 1 + (_index(_week) ~/ 7) % 8 + (ko.isBefore(_week.add(const Duration(days: 7))) ? 0 : 1) : null,
      'favorite': (_s['favs'] as List).contains(id),
      'pick': _pick(id, over ? score : null),
      if (full) ...{'factors': f, 'model': 'simulation', 'has_draw': false, 'home_form': <dynamic>[], 'away_form': <dynamic>[], 'h2h': <dynamic>[], 'table': <dynamic>[]},
    };
  }

  /// Même règle que app.resolve_key côté serveur.
  static bool _wins(String key, int h, int a) {
    final p = key.split(':');
    if (p[0] == 'ML') return p[1] == (h > a ? '1' : '2');
    if (p[0].startsWith('HC')) return (p[1] == '1') == (h + double.parse(p[0].substring(2)) > a);
    if (p[0].startsWith('OU')) return (p[1] == 'O') == (h + a > double.parse(p[0].substring(2)));
    return _keys(h, a).contains(key);
  }

  static Iterable<String> _keys(int i, int j) => [
    i > j
        ? '1N2:1'
        : i == j
        ? '1N2:N'
        : '1N2:2',
    if (i >= j) 'DC:1N',
    if (i <= j) 'DC:N2',
    if (i != j) 'DC:12',
    for (final l in const [1, 2, 3]) 'OU$l.5:${i + j > l ? 'O' : 'U'}',
    'BTTS:${i > 0 && j > 0 ? 'Y' : 'N'}',
    if (i <= 4 && j <= 4) 'CS:$i-$j',
  ];

  Json? _pick(String id, List? score) {
    final p = (_s['picks'] as Json)[id] as Json?;
    if (p == null) return null;
    final hit = score != null && ((p['home'] as int) - (p['away'] as int)).sign == ((score[0] as int) - (score[1] as int)).sign;
    final exact = score != null && p['home'] == score[0] && p['away'] == score[1];
    return {...p, 'points': score == null ? null : (hit ? 3 : 0) + (exact ? 2 : 0)};
  }

  Json? _parse(String id, {bool full = false}) {
    final m = RegExp(r'^d(\d+)-([0-3])$').firstMatch(id);
    return m == null ? null : _fixture(int.parse(m[1]!), int.parse(m[2]!), full: full);
  }

  List<Json> _range(DateTime a, DateTime b) =>
      [
        for (var d = _index(a); d <= _index(b); d++)
          for (var s = 0; s < 4; s++) _fixture(d, s),
      ].where((f) {
        final k = localDate(f);
        return !k.isBefore(a) && k.isBefore(b);
      }).toList();
  static DateTime localDate(Json f) => DateTime.parse(f['kickoff'] as String).toLocal();

  List<Json> _form(int club, int day) {
    final out = <Json>[];
    for (var d = day - 1; d > day - 25 && out.length < 5; d--) {
      for (var s = 3; s >= 0 && out.length < 5; s--) {
        if (s == 1) continue;
        final h = (d * 5 + s * 3) % 12, a = (h + 1 + (d + s * 2) % 11) % 12;
        if (h != club && a != club) continue;
        final f = _fixture(d, s);
        if (f['status'] != 'finished') continue;
        final diff = ((f['home_score'] as int) - (f['away_score'] as int)) * (h == club ? 1 : -1);
        out.add({
          ...f,
          'result': diff > 0
              ? 'V'
              : diff == 0
              ? 'N'
              : 'D',
        });
      }
    }
    return out;
  }

  // ---- portefeuille
  int get _balance => (_s['ledger'] as List).fold(0, (a, l) => a + ((l as Json)['delta'] as int));
  void _move(String kind, int delta, [String? source]) {
    final l = _s['ledger'] as List;
    l.add({'id': l.length + 1, 'kind': kind, 'delta': delta, 'source': source, 'created_at': _now().toUtc().toIso8601String()});
  }

  Future<void> _settle() async {
    for (final t in (_s['tickets'] as List).cast<Json>().where((t) => t['status'] == 'pending')) {
      final sels = (t['selections'] as List).cast<Json>();
      for (final s in sels) {
        final f = _parse(s['fixture'] as String)!;
        if (f['status'] != 'finished') continue;
        s['home_score'] = f['home_score'];
        s['away_score'] = f['away_score'];
        s['fixture_status'] = 'finished';
        s['status'] = _wins(s['key'] as String, f['home_score'] as int, f['away_score'] as int) ? 'won' : 'lost';
      }
      if (sels.any((s) => s['status'] == 'pending')) continue;
      final won = sels.every((s) => s['status'] == 'won'), back = sels.where((s) => s['status'] == 'lost').length == 1 ? rescueFor(t['stake'] as int, sels.length) : 0;
      t['status'] = won ? 'won' : 'lost';
      t['payout'] = won ? t['potential'] : back;
      t['settled_at'] = _now().toUtc().toIso8601String();
      if (won) _move('payout', t['potential'] as int, t['id'] as String);
      if (back > 0) _move('refund', back, t['id'] as String);
    }
    await _save();
  }

  Iterable<Json> get _ticketsToday {
    final now = _now().toUtc();
    final start = DateTime.utc(now.year, now.month, now.day);
    return (_s['tickets'] as List).cast<Json>().where((t) => !DateTime.parse(t['created_at'] as String).isBefore(start));
  }

  int get _stakedToday => _ticketsToday.where((t) => t['status'] != 'void').fold(0, (a, t) => a + (t['stake'] as int));

  List<Json> get _scored => [for (final id in (_s['picks'] as Json).keys) _parse(id)!].where((f) => (f['pick'] as Json?)?['points'] != null).toList();

  static const _botHome = [('CM', 'Douala', 'AF'), ('CM', 'Yaoundé', 'AF'), ('CM', 'Douala', 'AF'), ('FR', 'Paris', 'EU'), ('FR', 'Lyon', 'EU'), ('SN', 'Dakar', 'AF'), ('US', 'Boston', 'NA'), ('GB', 'Londres', 'EU')];

  List<Json> _board(bool week, [String scope = 'global']) {
    final mine = _scored, me = _s['me'] as Json;
    int pts(Json f) => (f['pick'] as Json)['points'] as int;
    final done = _range(_week, _now()).where((f) => f['matchday'] != null && f['status'] == 'finished').length;
    final myCity = cleanCity(me['city'] as String?), myCountry = me['country'] as String? ?? 'CM', myContinent = continentOf(myCountry);
    bool keep(String country, String city) => switch (scope) {
      'friends' => false,
      'country' => country == myCountry,
      'city' => myCity.isNotEmpty && country == myCountry && fold(city) == fold(myCity),
      'continent' => continentOf(country) == myContinent,
      _ => true,
    };
    final rows = <Json>[
      for (final (i, b) in _bots.indexed)
        if (keep(_botHome[i].$1, _botHome[i].$2))
          {
            'user': {'id': b, 'pseudo': b, 'level': 2 + i, 'grade': i < 3 ? 'Bronze' : 'Rookie'},
            'points': max(0, done * 2 - i),
            'exacts': i.isEven && done > 2 ? 1 : 0,
            'hits': done ~/ 2,
            'played': done,
            'me': false,
            'eligible': done >= 10,
            if (scope == 'city') 'city': _botHome[i].$2,
          },
      if (scope != 'city' || myCity.isNotEmpty)
        {
          'user': {'id': 'me', 'pseudo': me['pseudo'], 'level': 1, 'grade': 'Rookie', 'cosmetic': me['cosmetic'] ?? 'classic'},
          'points': mine.fold(0, (a, f) => a + pts(f)),
          'exacts': mine.where((f) => pts(f) == 5).length,
          'hits': mine.where((f) => pts(f) > 0).length,
          'played': mine.length,
          'me': true,
          'eligible': mine.length >= 10,
          if (scope == 'city') 'city': me['city'],
        },
    ]..sort((a, b) => (b['points'] as int).compareTo(a['points'] as int));
    for (final r in rows) {
      r['rank'] = 1 + rows.where((x) => (x['points'] as int) > (r['points'] as int)).length;
    }
    return rows;
  }

  void _weekly() {
    final me = _s['me'] as Json?;
    if (me == null) return;
    final utc = _now().toUtc();
    final week = DateTime.utc(utc.year, utc.month, utc.day - (utc.weekday - DateTime.monday));
    final key = 'weekly:${week.toIso8601String().substring(0, 10)}';
    if (_s['weekly'] == key) return;
    _s['weekly'] = key;
    final created = DateTime.tryParse('${me['created_at']}');
    if (created == null || !created.toUtc().isBefore(week) || _balance >= 20000) return;
    final add = min(1000, 20000 - _balance);
    if (add > 0) _move('weekly', add, key);
  }

  bool _locked(Json me) {
    final at = DateTime.tryParse('${me['residence_changed_at']}');
    return at != null && _now().toUtc().difference(at.toUtc()) < const Duration(days: 30);
  }

  Json _squad(Json q) => {...q, 'members': 6, 'role': 'owner', 'state': _now().isBefore(DateTime.parse(q['starts_at'] as String)) ? 'open' : 'active', 'winner': null, 'rank': _board(false).take(9).firstWhere((r) => r['me'] == true)['rank']};

  // ---- fonctions, mêmes noms et formes que le serveur
  @override
  Future<dynamic> rpc(String fn, Json a) async {
    if (_s['me'] != null) {
      await _settle();
      _weekly();
    }
    final r = await _run(fn, a);
    await _save();
    // Copie : l'interface ne doit jamais partager d'objet avec l'état simulé.
    return jsonDecode(jsonEncode(r));
  }

  Future<dynamic> _run(String fn, Json a) async {
    final now = _now();
    switch (fn) {
      case 'me':
        final me = _s['me'] as Json?;
        if (me == null) return null;
        final hits = _scored.where((f) => (f['pick'] as Json)['points'] as int > 0).length;
        final exact = _scored.where((f) => (f['pick'] as Json)['points'] == 5).length;
        final xp = 50 + 20 * hits + 10 * exact;
        return {
          ...me,
          'continent': continentOf(me['country'] as String?),
          'residence_locked': _locked(me),
          'balance': _balance,
          'xp': xp,
          'level': 1 + xp ~/ 250,
          'grade': xp >= 1000 ? 'Bronze' : 'Rookie',
          'next_grade': xp >= 1000 ? {'name': 'Silver', 'xp': 3000} : {'name': 'Bronze', 'xp': 1000},
          'status': 'active',
          'staked_today': _stakedToday,
          'unread': 0,
          'picks_played': _scored.length,
          'picks_hit': hits,
          'trophies': [if (hits >= 20) 'analyst', if (exact >= 5) 'sniper', if ((_s['squads'] as List).isNotEmpty) 'captain'],
        };
      case 'register':
        final b = DateTime.parse(a['p_birthdate'] as String);
        if (DateTime(b.year + 18, b.month, b.day).isAfter(now)) throw const ApiError('UNDERAGE');
        if (!RegExp(r'^[\p{L}\p{N}_.-]{3,20}$', unicode: true).hasMatch(a['p_pseudo'] as String)) throw const ApiError('INVALID_PSEUDO');
        final country = '${a['p_country'] ?? ''}'.trim().toUpperCase();
        if (!countries.containsKey(country)) throw const ApiError('INVALID_COUNTRY');
        final town = cleanCity(a['p_city'] as String?);
        if (town.length > 80) throw const ApiError('INVALID_INPUT');
        if (_s['me'] == null) {
          _s['me'] = {
            'id': 'me',
            'pseudo': a['p_pseudo'],
            'locale': a['p_locale'],
            'country': country,
            'city': town.isEmpty ? null : town,
            'visibility': 'friends',
            'share_activity': false,
            'daily_limit': 2000,
            'paused_until': null,
            'cosmetic': 'classic',
            'notif': {'invite': true, 'result': true, 'weekly': true, 'friend': true},
            'fav_competitions': a['p_competitions'],
            'created_at': now.toUtc().toIso8601String(),
            'residence_changed_at': now.toUtc().toIso8601String(),
          };
          _move('welcome', 10000);
        }
        return _run('me', const {});
      case 'update_settings':
        final p = {...a['p'] as Json}, me = _s['me'] as Json;
        if (p.remove('pause_days') case final int d) {
          final until = now.add(Duration(days: d)), old = DateTime.tryParse('${me['paused_until']}');
          if (old == null || until.isAfter(old)) me['paused_until'] = until.toUtc().toIso8601String();
        }
        if (p.remove('notif') case final Json n) (me['notif'] as Json).addAll(n);
        if (p.containsKey('country')) {
          final country = '${p.remove('country')}'.trim().toUpperCase();
          if (!countries.containsKey(country)) throw const ApiError('INVALID_COUNTRY');
          if (country != me['country']) {
            if (_locked(me)) throw const ApiError('RESIDENCE_COOLDOWN');
            me['country'] = country;
            me['residence_changed_at'] = now.toUtc().toIso8601String();
          }
        }
        if (p.containsKey('city')) {
          final town = cleanCity('${p.remove('city')}');
          if (town.length > 80) throw const ApiError('INVALID_INPUT');
          final next = town.isEmpty ? null : town;
          if (next != me['city']) {
            final first = me['city'] == null && next != null;
            if (!first && next != null && _locked(me)) throw const ApiError('RESIDENCE_COOLDOWN');
            me['city'] = next;
            if (!first) me['residence_changed_at'] = now.toUtc().toIso8601String();
          }
        }
        me.addAll(p);
        return _run('me', const {});
      case 'export_me':
        return {'demo': true, ..._s};
      case 'delete_me':
        if (a['p_confirm'] != (_s['me'] as Json)['pseudo']) throw const ApiError('INVALID_CONFIRMATION');
        _s = _fresh();
        return null;
      case 'list_sports':
        return [
          for (final (code, fr, en) in const [('football', 'Football', 'Football'), ('basketball', 'Basketball', 'Basketball'), ('rugby', 'Rugby', 'Rugby'), ('handball', 'Handball', 'Handball'), ('volleyball', 'Volley-ball', 'Volleyball'), ('hockey', 'Hockey sur glace', 'Ice hockey'), ('nfl', 'Football américain', 'American football'), ('baseball', 'Baseball', 'Baseball'), ('cricket', 'Cricket', 'Cricket'), ('afl', 'Football australien', 'Australian football'), ('netball', 'Netball', 'Netball'), ('field_hockey', 'Hockey sur gazon', 'Field hockey'), ('fighting', 'Sports de combat', 'Fighting'), ('esports', 'Esport', 'Esports'), ('snooker', 'Snooker', 'Snooker'), ('darts', 'Fléchettes', 'Darts'), ('lacrosse', 'Crosse', 'Lacrosse'), ('tennis', 'Tennis', 'Tennis'), ('table_tennis', 'Tennis de table', 'Table tennis'), ('badminton', 'Badminton', 'Badminton')]) {'code': code, 'fr': fr, 'en': en},
        ];
      case 'list_competitions':
        return [
          {'id': 1, 'name': 'Super Ligue (démo)', 'country': 'Démo', 'sport': 'football'},
          {'id': 2, 'name': 'Ligue Nationale (démo)', 'country': 'Démo', 'sport': 'football'},
          {'id': 3, 'name': 'Basket Pro (démo)', 'country': 'Démo', 'sport': 'basketball'},
        ];
      case 'list_fixtures':
        final follow = (_s['me'] as Json)['fav_teams'] as List? ?? const [];
        final favs = ((_s['me'] as Json)['fav_competitions'] as List?) ?? const [];
        return _range(DateTime.parse(a['p_from'] as String).toLocal(), DateTime.parse(a['p_to'] as String).toLocal()).where((f) => a['p_competition'] == null || f['competition_id'] == a['p_competition']).where((f) => a['p_sport'] == null || f['sport'] == a['p_sport']).where((f) => a['p_favorites'] != true || f['favorite'] == true || follow.contains(f['home_id']) || follow.contains(f['away_id']) || favs.contains(f['competition_id'])).toList();
      case 'list_announcements':
        return [
          {'id': 1, 'text_fr': 'Démonstration : les bandeaux programmés dans le back-office s’affichent ici.', 'text_en': 'Demo: banners scheduled in the back-office show up here.', 'tone': 'event', 'route': '/matches'},
        ];
      case 'next_fixtures':
        final from = DateTime.parse(a['p_from'] as String).toLocal();
        final next = _range(from, from.add(const Duration(days: 60))).where((f) => a['p_competition'] == null || f['competition_id'] == a['p_competition']).where((f) => a['p_sport'] == null || f['sport'] == a['p_sport']).toList();
        if (next.isEmpty) return <Json>[];
        final first = localDate(next.first);
        return next.where((f) => localDate(f).isBefore(first.add(const Duration(hours: 36)))).toList();
      case 'get_fixture':
        return _parse(a['p_id'] as String, full: true) ?? (throw const ApiError('NOT_FOUND'));
      case 'toggle_favorite':
        final favs = _s['favs'] as List, id = a['p_fixture'];
        if (!favs.remove(id)) favs.add(id);
        return favs.contains(id);
      case 'place_ticket':
        return _place(a, now);
      case 'place_slip':
        return _slip(a, now);
      case 'my_tickets':
        return (_s['tickets'] as List).cast<Json>().reversed.where((t) => a['p_before'] == null && (a['p_open'] == null || (t['status'] == 'pending') == a['p_open'])).toList();
      case 'my_ledger':
        return a['p_before'] == null ? (_s['ledger'] as List).reversed.toList() : <dynamic>[];
      case 'put_pick':
        final f = _parse(a['p_fixture'] as String);
        if (f == null || f['matchday'] == null) throw const ApiError('NOT_FOUND');
        if (f['status'] != 'scheduled' || !localDate(f).isAfter(now)) throw const ApiError('MARKET_CLOSED');
        for (final score in [a['p_home'], a['p_away']]) {
          if (score is! int || score < 0 || score > 300) throw const ApiError('INVALID_INPUT');
        }
        final old = (_s['picks'] as Json)[f['id']] as Json?;
        if (old != null && old['version'] != a['p_version']) throw const ApiError('VERSION_CONFLICT');
        return (_s['picks'] as Json)[f['id'] as String] = {'home': a['p_home'], 'away': a['p_away'], 'version': 1 + ((old?['version'] as int?) ?? 0)};
      case 'season':
        final md = 1 + (_index(_week) ~/ 7) % 8;
        return {'id': 1, 'matchday': md, 'starts_at': _week.subtract(Duration(days: 7 * (md - 1))).toUtc().toIso8601String(), 'ends_at': _week.add(Duration(days: 7 * (9 - md))).toUtc().toIso8601String(), 'me': _scored.isEmpty ? null : _board(false).firstWhere((r) => r['me'] == true), 'past': <dynamic>[], 'fixtures': _range(_week, _week.add(const Duration(days: 14))).where((f) => f['matchday'] != null).toList()};
      case 'my_division':
        final me = _s['me'] as Json;
        final scored = _scored.length;
        final points = _scored.fold<int>(0, (total, fixture) => total + ((fixture['pick'] as Json)['points'] as int));
        return {
          'season': 1,
          'tier': 'Bronze',
          'rank': scored == 0 ? null : 1,
          'players': 1,
          'points': scored == 0 ? null : points,
          'played': scored == 0 ? null : scored,
          'eligible': scored >= 10,
          'eligible_players': 0,
          'projected_tier': null,
          'movement': 'pending',
          'board': [
            if (scored > 0) {
              'user': {'pseudo': me['pseudo'], 'level': me['level'] ?? 1, 'grade': me['grade'] ?? 'Rookie', 'cosmetic': 'classic'},
              'rank': 1,
              'points': points,
              'played': scored,
              'me': true,
            },
          ],
        };
      case 'hall_of_fame':
        return <dynamic>[];
      case 'vibeai_player':
        final bySport = <String, List<int>>{};
        for (final fixture in _scored) {
          final sport = fixture['sport'] as String? ?? 'football';
          final points = (fixture['pick'] as Json)['points'] as int;
          bySport.putIfAbsent(sport, () => []).add(points);
        }
        final picks = bySport.values.expand((values) => values).toList();
        return {
          'days': 365,
          'picks': {
            'played': picks.length,
            'hits': picks.where((points) => points > 0).length,
            'exacts': picks.where((points) => points == 5).length,
            'points': picks.fold<int>(0, (total, points) => total + points),
          },
          'sports': [
            for (final entry in bySport.entries)
              {
                'sport': entry.key,
                'name_fr': entry.key,
                'name_en': entry.key,
                'played': entry.value.length,
                'hits': entry.value.where((points) => points > 0).length,
                'exacts': entry.value.where((points) => points == 5).length,
                'points': entry.value.fold<int>(0, (total, points) => total + points),
                'qualified': entry.value.length >= 10,
              },
          ],
        };
      case 'vibeai_teams':
        return [
          {'id': 1, 'name': 'Lions du Littoral', 'sport': 'football', 'sport_fr': 'Football', 'sport_en': 'Football', 'played': 12, 'last_match': now.subtract(const Duration(days: 2)).toUtc().toIso8601String(), 'source': 'Résultats fictifs de démonstration'},
          {'id': 2, 'name': 'Aigles de Mfoundi', 'sport': 'football', 'sport_fr': 'Football', 'sport_en': 'Football', 'played': 11, 'last_match': now.subtract(const Duration(days: 1)).toUtc().toIso8601String(), 'source': 'Résultats fictifs de démonstration'},
        ];
      case 'vibeai_compare':
        final kickoff = now.subtract(const Duration(days: 20)).toUtc().toIso8601String();
        return {
          'days': a['p_days'],
          'home': {'id': a['p_home'], 'name': 'Lions du Littoral', 'sport': 'football', 'played': 12, 'wins': 7, 'draws': 2, 'losses': 3, 'average_scored': 1.75, 'average_conceded': 1.0, 'form': 'WWDLW', 'sources': 'Résultats fictifs de démonstration', 'as_of': kickoff},
          'away': {'id': a['p_away'], 'name': 'Aigles de Mfoundi', 'sport': 'football', 'played': 11, 'wins': 5, 'draws': 3, 'losses': 3, 'average_scored': 1.45, 'average_conceded': 1.2, 'form': 'DWLWW', 'sources': 'Résultats fictifs de démonstration', 'as_of': kickoff},
          'head_to_head': [
            {'kickoff': kickoff, 'home': 'Lions du Littoral', 'away': 'Aigles de Mfoundi', 'home_score': 2, 'away_score': 1, 'source': 'Données fictives'},
          ],
          'sources': ['Résultats fictifs de démonstration'],
          'as_of': kickoff,
        };
      case 'leaderboard':
        final scope = '${a['p_scope'] ?? 'global'}';
        if (!const {'global', 'friends', 'country', 'city', 'continent'}.contains(scope)) throw const ApiError('INVALID_INPUT');
        final me = _s['me'] as Json;
        if (scope == 'city' && cleanCity(me['city'] as String?).isEmpty) return {'computed_at': now.toUtc().toIso8601String(), 'players': 0, 'rows': <dynamic>[], 'need_city': true, 'scope': scope};
        final rows = scope == 'friends' ? _board(false).where((r) => r['me'] == true).map((r) => {...r, 'rank': 1}).toList() : _board(a['p_period'] == 'week', scope);
        return {'computed_at': now.toUtc().toIso8601String(), 'players': rows.length, 'rows': rows, 'need_city': false, 'scope': scope};
      case 'coin_leaderboard':
        return [
          {
            'user': {'id': 'me', 'pseudo': (_s['me'] as Json)['pseudo'], 'level': 1, 'grade': 'Rookie'},
            'balance': _balance,
            'me': true,
          },
        ];
      case 'my_stats':
        final t = (_s['tickets'] as List).cast<Json>().where((t) => t['status'] != 'pending').toList();
        var sum = 0;
        final days = <String, int>{for (final l in (_s['ledger'] as List).cast<Json>()) (l['created_at'] as String).substring(0, 10): sum += l['delta'] as int};
        final markets = <String, List<int>>{};
        for (final s in t.expand((t) => (t['selections'] as List).cast<Json>())) {
          final m = markets.putIfAbsent((s['key'] as String).split(':').first.replaceFirst(RegExp(r'^OU.*'), 'OU').replaceFirst(RegExp(r'^HC.*'), 'HC'), () => [0, 0]);
          m[0]++;
          if (s['status'] == 'won') m[1]++;
        }
        final pts = _scored.map((f) => (f['pick'] as Json)['points'] as int);
        return {
          'days': a['p_days'],
          'picks': {'played': pts.length, 'hits': pts.where((p) => p > 0).length, 'exacts': pts.where((p) => p == 5).length, 'points': pts.fold(0, (a, b) => a + b)},
          'tickets': {'settled': t.length, 'won': t.where((t) => t['status'] == 'won').length, 'staked': t.fold(0, (a, t) => a + (t['stake'] as int)), 'returned': t.fold(0, (a, t) => a + (t['payout'] as int))},
          'sports': <dynamic>[],
          'all': <dynamic>[],
          'markets': [
            for (final e in markets.entries) {'market': e.key, 'played': e.value[0], 'won': e.value[1]},
          ],
          'balance': [
            for (final e in days.entries) {'day': e.key, 'balance': e.value},
          ],
          'matchdays': <dynamic>[],
        };
      case 'pick_trends':
        return <dynamic>[];
      case 'my_portrait':
        return _s['portrait'] ?? 'initial';
      case 'set_look':
        await _run('equip_cosmetic', {'p_code':a['p_frame']});
        _s['portrait']=a['p_portrait'];
        return true;
      case 'team_directory':
        final teams=<int,Json>{};
        for(final f in _range(_day(0),_day(15))) {
          for(final side in ['home','away']) {
            final id=f['${side}_id'] as int;
            teams[id]={'id':id,'name':f[side],'sport':f['sport']};
          }
        }
        return teams.values.toList();
      case 'follow_team':
        final me=_s['me'] as Json;
        final list=(me['fav_teams']??=<dynamic>[]) as List;
        list.remove(a['p_team']);
        if(a['p_follow']==true)list.add(a['p_team']);
        return a['p_follow'];
      case 'cosmetic_shop':
        final me = _s['me'] as Json;
        final xp = 50 + 20 * _scored.where((f) => (f['pick'] as Json)['points'] as int > 0).length + 10 * _scored.where((f) => (f['pick'] as Json)['points'] == 5).length;
        const items = [('classic', 'Classique', 'Classic', 0, '#667085'), ('violet', 'Violet', 'Violet', 250, '#8B5CF6'), ('emerald', 'Émeraude', 'Emerald', 1000, '#10B981'), ('gold', 'Or', 'Gold', 2500, '#F5B942'), ('diamond', 'Diamant', 'Diamond', 5000, '#38BDF8')];
        return {
          'xp': xp,
          'equipped': me['cosmetic'] ?? 'classic',
          'items': [
            for (final (code, fr, en, unlock, color) in items) {'code': code, 'name_fr': fr, 'name_en': en, 'unlock_xp': unlock, 'color': color, 'unlocked': xp >= unlock},
          ],
        };
      case 'equip_cosmetic':
        final me = _s['me'] as Json;
        final code = a['p_code'];
        const unlocks = {'classic': 0, 'violet': 250, 'emerald': 1000, 'gold': 2500, 'diamond': 5000};
        if (code is! String || !unlocks.containsKey(code)) throw const ApiError('NOT_FOUND');
        final xp = 50 + 20 * _scored.where((f) => (f['pick'] as Json)['points'] as int > 0).length + 10 * _scored.where((f) => (f['pick'] as Json)['points'] == 5).length;
        if (xp < unlocks[code]!) throw const ApiError('COSMETIC_LOCKED');
        me['cosmetic'] = code;
        return _run('cosmetic_shop', const {});
      case 'quiz_play':
        return _quizPlay('${a['p_action']}', a['p_choice'] as int?, now);
      case 'home_hero':
        final next = _range(now, now.add(const Duration(days: 3))).where((f) => f['open'] == true).toList(), ranked = _range(now, _week.add(const Duration(days: 14))).where((f) => f['matchday'] != null && f['open'] == true);
        return {
          'updated_at': now.toUtc().toIso8601String(),
          'cards': [
            if (ranked.isNotEmpty) {'id': 'rank', 'kind': 'rank', 'asset': 'brand', 'route': '/rank', 'open': ranked.length, 'done': ranked.where((f) => f['pick'] != null).length},
            for (final s in const ['football', 'basketball'])
              for (final f in next.where((f) => f['sport'] == s).take(1)) {'id': 'fixture:${f['id']}', 'kind': 'match', 'fixture': f, 'asset': s, 'route': '/match/${f['id']}'},
            {'id': 'brand', 'kind': 'brand', 'asset': 'brand', 'route': '/create-squad'},
          ],
        };
      case 'data_sources':
        return [
          {'attribution': 'Simulation PredVibe', 'url': ''},
        ];
      case 'my_notifications':
      case 'feed':
      case 'public_squads':
        return <dynamic>[];
      case 'social':
        return {'friends': <dynamic>[], 'received': <dynamic>[], 'sent': <dynamic>[], 'blocked': <dynamic>[]};
      case 'my_squads':
        return [for (final q in (_s['squads'] as List).cast<Json>()) _squad(q)];
      case 'create_squad':
        final start = a['p_start_now'] == true ? now : _week.add(const Duration(days: 7));
        final zone = '${a['p_zone'] ?? ''}';
        final me = _s['me'] as Json;
        if (zone.isNotEmpty && a['p_kind'] != 'cup') throw const ApiError('INVALID_INPUT');
        if (zone.isNotEmpty && !const {'city', 'country', 'continent'}.contains(zone)) throw const ApiError('INVALID_INPUT');
        if (zone == 'city' && cleanCity(me['city'] as String?).isEmpty) throw const ApiError('CITY_REQUIRED');
        final q = <String, dynamic>{
          'id': 'demo-${(_s['squads'] as List).length + 1}',
          'kind': a['p_kind'],
          'name': a['p_name'],
          'description': a['p_description'],
          'visibility': a['p_visibility'],
          'capacity': a['p_capacity'],
          'late_join': a['p_late_join'],
          'starts_at': start.toUtc().toIso8601String(),
          'ends_at': start.add(Duration(days: 7 * (a['p_weeks'] as int))).toUtc().toIso8601String(),
          'zone_kind': zone.isEmpty ? null : zone,
          'zone_value': switch (zone) {
            'city' => fold(me['city'] as String),
            'country' => me['country'],
            'continent' => continentOf(me['country'] as String?),
            _ => null,
          },
          'zone_country': zone == 'city' || zone == 'country' ? me['country'] : null,
          'zone_city': zone == 'city' ? me['city'] : null,
        };
        (_s['squads'] as List).add(q);
        return {..._squad(q), 'code': 'DEMODEMO'};
      case 'get_squad':
        final q = (_s['squads'] as List).cast<Json>().where((q) => q['id'] == a['p_squad']).firstOrNull ?? (throw const ApiError('NOT_FOUND'));
        final board = _board(false).where((r) => r['me'] == true || _bots.take(5).contains((r['user'] as Json)['id'])).toList();
        for (final (i, r) in board.indexed) {
          r['rank'] = i + 1;
          r['role'] = r['me'] == true ? 'owner' : 'member';
        }

        return {..._squad(q), 'board': board, 'ties': <dynamic>[], 'fixtures': _range(now.subtract(const Duration(days: 2)), _week.add(const Duration(days: 14))).where((f) => f['matchday'] != null).toList()};
      case 'squad_messages':
        return ((_s['messages'] as Json)[a['p_squad']] as List? ?? const []).reversed.toList();
      case 'post_message':
        final l = (_s['messages'] as Json).putIfAbsent(a['p_squad'] as String, () => <dynamic>[]) as List;
        l.add({'id': l.length + 1, 'user_id': 'me', 'pseudo': (_s['me'] as Json)['pseudo'], 'body': a['p_body'], 'created_at': now.toUtc().toIso8601String(), 'me': true});
        return null;
      case 'demo_settle': // bouton « Simuler les résultats »
        for (final t in (_s['tickets'] as List).cast<Json>().where((t) => t['status'] == 'pending')) {
          for (final s in (t['selections'] as List).cast<Json>()) {
            final id = s['fixture'] as String, r = Random(id.hashCode);
            (_s['forced'] as Json).putIfAbsent(id, () => id.endsWith('-1') ? [95 + r.nextInt(25), 94 + r.nextInt(25)] : [_draw(r, 1.5), _draw(r, 1.2)]);
          }
        }
        await _settle();
        return null;
      // Modes V2 : vides en démo, sans serveur.
      case 'match_media':
        return {'photos': <dynamic>[], 'home_star': null, 'away_star': null, 'videos': <dynamic>[]};
      case 'video_feed':
        return {'resume': <dynamic>[], 'buts': <dynamic>[], 'emission': <dynamic>[]};
      case 'ad_consent':
        return null;
      case 'pick_ad':
        return null;
      case 'live_shows' || 'list_videos' || 'photo_credits' || 'list_challenges' || 'nation_leaderboard' || 'squad_requests':
        return <dynamic>[];
      case 'match_room':
        return {'messages': <dynamic>[], 'reactions': <String, dynamic>{}, 'mine': null};
      case 'vibe_awards':
        return {'year': now.year, 'awards': <dynamic>[]};
      case 'squad_honours':
        return {'battles': <dynamic>[], 'titles': 0};
      default:
        throw const ApiError('DEMO_ONLY');
    }
  }

  // Même règle que le serveur, en réduit : cinq questions qui tournent, sans tirage au sort.
  static const _quizLadder = [100, 200, 300, 500, 1000, 2000, 4000, 8000, 16000, 32000, 64000, 125000, 250000, 500000, 1000000];
  Json _quizPlay(String action, int? choice, DateTime now) {
    final day = now.toUtc().toIso8601String().substring(0, 10), en = (_s['me'] as Json)['locale'] == 'en';
    var g = _s['ladder'] as Json?;
    if (g != null && g['day'] != day) g = null;
    int seconds(int step) => step < 5 ? 20 : step < 10 ? 30 : 45;
    Json card() => _quizBank[((g!['step'] as int) + (g['shift'] as int)) % _quizBank.length];
    void close(String status) {
      final step = g!['step'] as int;
      g.addAll({'status': status, 'points': status != 'lost' ? (step == 0 ? 0 : _quizLadder[step - 1]) : step >= 10 ? _quizLadder[9] : step >= 5 ? _quizLadder[4] : 0});
    }
    void ask() => g!.addAll({'status': 'asking', 'end': now.add(Duration(seconds: seconds(g['step'] as int))).toIso8601String(), 'hidden': <int>[], 'twice': false, 'last': null});

    switch (action) {
      case 'state':
        break;
      case 'start':
        if (g != null) throw const ApiError('QUIZ_ALREADY_SUBMITTED');
        g = {'day': day, 'step': 0, 'shift': 0, 'status': 'waiting', 'points': 0, 'jokers': <String>[], 'hidden': <int>[], 'twice': false, 'last': null};
        _s['ladder'] = g;
      case _ when g == null || !const {'waiting', 'asking'}.contains(g['status']):
        throw const ApiError('QUIZ_CLOSED');
      case 'next':
        ask();
      case 'leave':
        close('left');
      case 'answer':
        final q = card(), ok = choice == q['answer'];
        if (!ok && choice != null && g['twice'] == true) {
          g.addAll({'twice': false, 'hidden': [...g['hidden'] as List, choice]});
        } else {
          g.addAll({'status': 'waiting', 'step': (g['step'] as int) + (ok ? 1 : 0), 'last': {'choices': q[en ? 'en_choices' : 'fr_choices'], 'picked': choice, 'answer': q['answer'], 'correct': ok, 'explanation': q[en ? 'en_explanation' : 'fr_explanation']}});
          if (!ok) close('lost');
          if (g['step'] == 15) close('won');
        }
      default:
        if ((g['jokers'] as List).contains(action)) throw const ApiError('INVALID_INPUT');
        g['jokers'] = [...g['jokers'] as List, action];
        if (action == 'fifty') g['hidden'] = [for (var i = 0; i < 4; i++) if (i != card()['answer']) i].take(2).toList();
        if (action == 'twice') g['twice'] = true;
        if (action == 'swap') {
          g['shift'] = (g['shift'] as int) + 1;
          ask();
        }
    }
    final asking = g?['status'] == 'asking', over = const {'won', 'lost', 'left'}.contains(g?['status']);
    return {
      'ladder': _quizLadder,
      'next_at': DateTime.parse('${day}T00:00:00Z').add(const Duration(days: 1)).toIso8601String(),
      'game': g == null ? null : {
        for (final k in const ['status', 'step', 'points', 'jokers', 'last']) k: g[k],
        'seconds': seconds(min(14, g['step'] as int)),
        'question': !asking ? null : {
          'sport': card()['sport'], 'text': card()[en ? 'en' : 'fr'], 'choices': card()[en ? 'en_choices' : 'fr_choices'], 'hidden': g['hidden'], 'twice': g['twice'],
          'ms_left': max(0, DateTime.parse(g['end'] as String).difference(now).inMilliseconds),
        },
      },
      'leaderboard': [if (over && (g!['points'] as int) > 0) {'rank': 1, 'user': {'pseudo': (_s['me'] as Json)['pseudo']}, 'points': g['points'], 'me': true}],
    };
  }

  Json _slip(Json a, DateTime now) {
    final mode = '${a['p_mode'] ?? ''}', raw = a['p_selections'];
    if (!const {'single', 'multiple', 'combo'}.contains(mode) || a['p_idempotency_key'] == null) throw const ApiError('INVALID_INPUT');
    if (raw is! List) throw const ApiError('INVALID_INPUT');
    if (mode == 'single' && raw.length != 1) throw const ApiError('INVALID_SELECTIONS');
    if (mode != 'single' && (raw.length < 2 || raw.length > (mode == 'multiple' ? 20 : 5))) throw const ApiError('INVALID_SELECTIONS');
    if (mode != 'multiple') {
      final t = _place(a, now);
      return {
        'mode': mode,
        'stake': a['p_stake'],
        'potential': t['potential'],
        'tickets': [t],
      };
    }
    final stake = a['p_stake'];
    if (stake is! int) throw const ApiError('INVALID_STAKE');
    final tickets = (_s['tickets'] as List).length, ledger = (_s['ledger'] as List).length;
    final placed = <Json>[];
    try {
      for (final (i, s) in raw.indexed) {
        placed.add(
          _place({
            'p_stake': stake,
            'p_selections': [s],
            'p_idempotency_key': '${a['p_idempotency_key']}-$i',
            'slip': a['p_idempotency_key'],
          }, now),
        );
      }
    } catch (_) {
      (_s['tickets'] as List).removeRange(tickets, (_s['tickets'] as List).length);
      (_s['ledger'] as List).removeRange(ledger, (_s['ledger'] as List).length);
      rethrow;
    }
    return {'mode': 'multiple', 'stake': stake * raw.length, 'potential': placed.fold<int>(0, (n, t) => n + (t['potential'] as num).toInt()), 'tickets': placed};
  }

  Json _place(Json a, DateTime now) {
    final me = _s['me'] as Json, tickets = (_s['tickets'] as List).cast<Json>(), stake = a['p_stake'];
    if (stake is! int || stake < 100 || stake > 1000) throw const ApiError('INVALID_STAKE');
    final raw = a['p_selections'];
    if (raw is! List || raw.isEmpty || raw.length > 5 || !raw.every((s) => s is Json)) throw const ApiError('INVALID_SELECTIONS');
    final picks = raw.cast<Json>();
    if (picks.map((s) => s['fixture']).toSet().length != picks.length) throw const ApiError('INVALID_SELECTIONS');
    final same = tickets.where((t) => t['id'] == a['p_idempotency_key']).firstOrNull;
    if (same != null) {
      final previous = (same['selections'] as List).cast<Json>();
      if (same['stake'] != stake ||
          previous.length != picks.length ||
          picks.indexed.any((pair) {
            final (i, s) = pair;
            return previous[i]['fixture'] != s['fixture'] || previous[i]['key'] != s['key'] || s['odds_id'] != 1;
          })) {
        throw const ApiError('IDEMPOTENCY_CONFLICT');
      }
      return same;
    }
    if (DateTime.tryParse('${me['paused_until']}')?.isAfter(now) ?? false) throw const ApiError('PAUSED');
    if (_stakedToday + stake > (me['daily_limit'] as int)) throw const ApiError('LIMIT_REACHED', 'daily');
    // Un bulletin de simples compte pour un seul ticket dans la limite du jour.
    final slip = a['slip'], today = _ticketsToday.toList();
    if ((slip == null || !today.any((t) => t['slip'] == slip)) && today.map((t) => t['slip'] ?? t['id']).toSet().length >= 10) throw const ApiError('LIMIT_REACHED', 'count');
    if (_balance < stake) throw const ApiError('INSUFFICIENT_COINS');
    final sels = <Json>[];
    for (final s in picks) {
      final f = _parse('${s['fixture']}', full: true);
      if (f == null || !localDate(f).isAfter(now)) throw const ApiError('MARKET_CLOSED');
      if (s['odds_id'] != f['odds_id']) throw const ApiError('COEFFICIENT_CHANGED');
      final count = tickets.where((t) => (t['selections'] as List).cast<Json>().any((v) => v['fixture'] == f['id'])).length;
      if (count >= 3) throw const ApiError('LIMIT_REACHED', 'match');
      final x = (f['factors'] as Map)[s['key']] as num?;
      if (f['open'] != true || x == null) throw const ApiError('MARKET_CLOSED');
      sels.add({'fixture': f['id'], 'home': f['home'], 'away': f['away'], 'kickoff': f['kickoff'], 'home_score': null, 'away_score': null, 'fixture_status': 'scheduled', 'key': s['key'], 'factor': x, 'status': 'pending'});
    }
    final total = sels.fold<num>(1, (p, s) => p * (s['factor'] as num));
    if (total > 20) throw const ApiError('LIMIT_REACHED', 'factor');
    final t = <String, dynamic>{'id': a['p_idempotency_key'], if (a['slip'] != null) 'slip': a['slip'], 'stake': stake, 'factor': total, 'status': 'pending', 'payout': 0, 'potential': payoutFor(stake, sels.map((s) => s['factor'] as num)), 'corrected': false, 'created_at': now.toUtc().toIso8601String(), 'settled_at': null, 'selections': sels};
    tickets.add(t);
    _move('stake', -stake, t['id'] as String);
    return t;
  }
}
