import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'l10n.dart';

// ---------------------------------------------------------------- réglages de l'appareil
class AppSettings {
  const AppSettings(this.lang, this.theme, this.autoplay);
  final String lang;
  final ThemeMode theme;
  final bool autoplay;
}

class SettingsNotifier extends Notifier<AppSettings> {
  @override
  AppSettings build() {
    final p = ref.watch(prefsProvider);
    final system = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
    appLang = p.getString('lang') ?? (system == 'en' ? 'en' : 'fr');
    return AppSettings(appLang, ThemeMode.values.byName(p.getString('theme') ?? 'dark'), p.getBool('autoplay') ?? true);
  }

  Future<void> _set(String k, Object v) async {
    final p = ref.read(prefsProvider);
    v is bool ? await p.setBool(k, v) : await p.setString(k, v as String);
    ref.invalidateSelf();
  }

  Future<void> setLang(String v) => _set('lang', v);
  Future<void> setTheme(ThemeMode v) => _set('theme', v.name);
  Future<void> setAutoplay(bool v) => _set('autoplay', v);
}

final settingsProvider = NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

// ---------------------------------------------------------------- session
final signedInProvider = StreamProvider<bool>((ref) => ref.watch(backendProvider).signedIn);

/// Profil du joueur ; data == null tant que l'inscription n'est pas terminée.
final meProvider = FutureProvider<Loaded?>((ref) async {
  if (ref.watch(signedInProvider).value != true) return null;
  return ref.watch(readProvider(query('me')).future);
});
final profileProvider = Provider<Json?>((ref) => ref.watch(meProvider).value?.data as Json?);

/// Code d'invitation ouvert par lien avant la connexion.
class PendingInvite extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? v) => state = v;
}

final pendingInviteProvider = NotifierProvider<PendingInvite, String?>(PendingInvite.new);

/// Écriture serveur, puis rechargement de ce qui est affiché.
extension Mutate on WidgetRef {
  Future<dynamic> send(String fn, [Json args = const {}]) async {
    final r = await read(backendProvider).rpc(fn, args);
    invalidate(readProvider);
    return r;
  }
}

// ---------------------------------------------------------------- matchs
extension type Fixture(Json j) {
  String get id => j['id'] as String;
  String get home => j['home'] as String;
  String get away => j['away'] as String;
  String? get homeLogo => j['home_logo'] as String?;
  String? get awayLogo => j['away_logo'] as String?;
  String get competition => j['competition'] as String;
  String get sport => j['sport'] as String? ?? 'football';
  int get competitionId => j['competition_id'] as int;
  DateTime get kickoff => localDate(j['kickoff'] as String);
  String get status => j['status'] as String;
  int? get homeScore => j['home_score'] as int?;
  int? get awayScore => j['away_score'] as int?;
  bool get open => j['open'] == true && kickoff.isAfter(DateTime.now());
  bool get favorite => j['favorite'] == true;
  int? get oddsId => j['odds_id'] as int?;
  Json get odds => (j['odds'] as Json?) ?? const {};
  Json get factors => (j['factors'] as Json?) ?? const {};
  int? get matchday => j['matchday'] as int?;
  Json? get pick => j['pick'] as Json?;
  DateTime? get syncedAt => j['synced_at'] == null ? null : localDate(j['synced_at'] as String);
  Json? get live => j['live'] as Json?;

  /// Vrai seulement si la donnée a moins de 3 minutes : c'est la condition pour écrire « En direct ».
  bool get fresh => live?['fresh'] == true;
  String get liveLabel => homeScore == null ? tr('Direct indisponible', 'Live unavailable') : fresh ? tr('En direct${_minute()}', 'Live${_minute()}') : tr('Score différé', 'Delayed score');
  String get liveDetail => live?['at'] == null || homeScore == null ? '' : tr('màj ${hour(localDate(live!['at'] as String))}', 'updated ${hour(localDate(live!['at'] as String))}');
  String _minute() => switch (live?['minute']) { null => '', 'MT' => tr(' · mi-temps', ' · half-time'), final m => ' · $m’' };
  bool get pickable => matchday != null && status == 'scheduled' && kickoff.isAfter(DateTime.now());

  String get statusLabel => switch (status) {
    'finished' => tr('Terminé', 'Full time'),
    'live' => liveLabel,
    'postponed' => tr('Reporté', 'Postponed'),
    'cancelled' => tr('Annulé', 'Cancelled'),
    'interrupted' => tr('Interrompu', 'Interrupted'),
    _ when j['suspended'] == true => tr('Suspendu', 'Suspended'),
    _ when kickoff.isBefore(DateTime.now()) => tr('Résultat attendu', 'Awaiting result'),
    _ => hour(kickoff),
  };
}

List<Fixture> fixtures(dynamic list) => [for (final f in list as List) Fixture(f as Json)];

IconData sportIcon(String code) => switch (code) {
  'basketball' => Icons.sports_basketball, 'rugby' => Icons.sports_rugby, 'handball' => Icons.sports_handball, 'hockey' => Icons.sports_hockey, 'volleyball' => Icons.sports_volleyball,
  'nfl' => Icons.sports_football, 'baseball' => Icons.sports_baseball, _ => Icons.sports_soccer,
};

// ---------------------------------------------------------------- ticket en préparation
class Pick {
  const Pick(this.fixture, this.home, this.away, this.kickoff, this.key, this.factor, this.oddsId);
  final String fixture, home, away, key;
  final DateTime kickoff;
  final num factor;
  final int oddsId;
}

class Slip {
  Slip(this.picks, this.stake) : key = _uuid();
  final List<Pick> picks;
  final int stake;

  /// Même brouillon, même clé : un renvoi après coupure réseau ne débite qu'une fois.
  final String key;

  num get factor => picks.fold(1, (a, p) => a * p.factor);
  int get payout => payoutFor(stake, picks.map((p) => p.factor));
  bool has(String fixture, String key) => picks.any((p) => p.fixture == fixture && p.key == key);
}

/// Plancher exact : les multiplicateurs ont deux décimales, on calcule donc en centièmes entiers.
int payoutFor(int stake, Iterable<num> factors) {
  var n = BigInt.from(stake), d = BigInt.one;
  for (final f in factors) {
    n *= BigInt.from((f * 100).round());
    d *= BigInt.from(100);
  }
  return (n ~/ d).toInt();
}

String _uuid() {
  final r = Random.secure();
  final b = List.generate(16, (_) => r.nextInt(256));
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

class SlipNotifier extends Notifier<Slip> {
  @override
  Slip build() => Slip(const [], 100);

  /// Faux si le ticket contient déjà 5 matchs.
  bool toggle(Pick p) {
    if (state.has(p.fixture, p.key)) {
      remove(p.fixture);
      return true;
    }
    final rest = state.picks.where((x) => x.fixture != p.fixture).toList();
    if (rest.length >= 5) return false;
    state = Slip([...rest, p], state.stake);
    return true;
  }

  void remove(String fixture) => state = Slip(state.picks.where((x) => x.fixture != fixture).toList(), state.stake);
  void stake(int v) => state = Slip(state.picks, v.clamp(100, 1000));
  void clear() => state = Slip(const [], state.stake);

  /// Recharge les multiplicateurs après COEFFICIENT_CHANGED ou MARKET_CLOSED ; retire ce qui n'est plus ouvert.
  Future<void> refresh() async {
    final api = ref.read(backendProvider);
    final out = <Pick>[];
    for (final p in state.picks) {
      final f = Fixture(await api.rpc('get_fixture', {'p_id': p.fixture}) as Json);
      final x = f.factors[p.key] as num?;
      if (f.open && x != null) out.add(Pick(f.id, f.home, f.away, f.kickoff, p.key, x, f.oddsId!));
    }
    state = Slip(out, state.stake);
  }
}

final slipProvider = NotifierProvider<SlipNotifier, Slip>(SlipNotifier.new);
