import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb, kReleaseMode;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'captcha.dart';
import 'demo.dart';
import 'l10n.dart';

typedef Json = Map<String, dynamic>;

const _url = String.fromEnvironment('SUPABASE_URL');
const _key = String.fromEnvironment('SUPABASE_KEY');

/// Sans serveur configuré à la compilation, l'app démarre en démonstration locale.
const isDemo = _url == '' || _key == '';
const appVersion = '1.0.0';
const rulesVersion = '2026-12-21';

String authRedirectFor({required bool isWeb, required Uri baseUri}) => isWeb ? '${baseUri.origin}/' : 'predvibe://login';

class ApiError implements Exception {
  const ApiError(this.code, [this.detail = '']);
  final String code;
  final String detail;
  bool get offline => code == 'OFFLINE';

  @override
  String toString() => switch (code) {
    'OFFLINE' => tr('Pas de connexion. Réessaie dans un instant.', 'No connection. Try again shortly.'),
    'MARKET_CLOSED' => tr('Ce marché est fermé. Aucun jeton débité.', 'This market is closed. No tokens were taken.'),
    'COEFFICIENT_CHANGED' => tr('Un multiplicateur a changé. Vérifie le ticket puis confirme.', 'A multiplier changed. Check the ticket, then confirm.'),
    'INSUFFICIENT_COINS' => tr('Solde insuffisant. Les points VibeRank restent gratuits.', 'Not enough tokens. VibeRank picks stay free.'),
    'LIMIT_REACHED' => switch (detail) {
      'match' => tr('Maximum 3 tickets sur le même match.', 'At most 3 tickets per match.'),
      'count' => tr('Maximum 10 tickets par jour.', 'At most 10 tickets per day.'),
      'factor' => tr('Multiplicateur total limité à 20,00.', 'Total multiplier is capped at 20.00.'),
      _ => tr('Limite de jetons du jour atteinte.', 'Daily token limit reached.'),
    },
    'DATA_STALE' => tr('Données trop anciennes : marché suspendu le temps de la mise à jour.', 'Data is out of date: market paused until it refreshes.'),
    'PAUSED' => tr('Ta pause est active. Les tickets reprendront à la date choisie.', 'Your break is on. Tickets resume on the date you chose.'),
    'UNAUTHENTICATED' => tr('Session expirée. Reconnecte-toi.', 'Session expired. Sign in again.'),
    'over_request_rate_limit' || 'over_email_send_rate_limit' || 'RATE_LIMIT' => tr('Trop de demandes. Patiente un peu.', 'Too many requests. Wait a moment.'),
    'FORBIDDEN' => tr('Accès non autorisé.', 'Not allowed.'),
    'NOT_FOUND' => tr('Introuvable.', 'Not found.'),
    'SUSPENDED' => tr('Compte suspendu. Contacte l’assistance pour un recours.', 'Account suspended. Contact support to appeal.'),
    'UNDERAGE' => tr('PredVibe est réservé aux personnes de 18 ans et plus.', 'PredVibe is for people aged 18 and over.'),
    'PSEUDO_TAKEN' => tr('Ce pseudo est déjà pris.', 'This username is taken.'),
    'INVALID_PSEUDO' => tr('3 à 20 caractères : lettres, chiffres, point, tiret.', '3 to 20 characters: letters, digits, dot, dash.'),
    'IDEMPOTENCY_CONFLICT' => tr('Ce reçu correspond à un autre ticket. Vérifie ton historique.', 'This receipt belongs to another ticket. Check your history.'),
    'INVALID_STAKE' => tr('Choisis entre 100 et 1 000 VC.', 'Choose between 100 and 1,000 VC.'),
    'INVALID_CONFIRMATION' => tr('Le pseudo ne correspond pas.', 'The username does not match.'),
    'INVITE_INVALID' => tr('Code inconnu, expiré ou révoqué.', 'Unknown, expired or revoked code.'),
    'SQUAD_FULL' => tr('Cette ligue est complète.', 'This league is full.'),
    'SQUAD_CLOSED' => tr('Les inscriptions sont closes.', 'Registration is closed.'),
    'VERSION_CONFLICT' => tr('Ce score a changé sur un autre appareil. Il vient d’être rechargé.', 'This score changed on another device. It was just reloaded.'),
    'QUIZ_ALREADY_SUBMITTED' => tr('Tu as déjà joué au VibeQuiz aujourd’hui.', 'You have already played VibeQuiz today.'),
    'QUIZ_CLOSED' => tr('Cette partie est terminée.', 'This game is over.'),
    'QUIZ_UNAVAILABLE' => tr('Le quiz est momentanément indisponible.', 'The quiz is temporarily unavailable.'),
    'COSMETIC_LOCKED' => tr('Gagne encore de l’XP pour déverrouiller ce style.', 'Earn more XP to unlock this style.'),
    'NOT_ENOUGH_FIXTURES' => tr('Pas assez de matchs classés à venir pour ce duel.', 'Not enough upcoming ranked matches for this duel.'),
    'TEAM_USED' => tr('Tu as déjà choisi cette équipe dans ce défi.', 'You already picked this team in this challenge.'),
    'ELIMINATED' => tr('Tu es éliminé de ce défi.', 'You are out of this challenge.'),
    'ROUND_LOCKED' => tr('Ce choix n’est possible que pour la journée en cours, avant le coup d’envoi.', 'You can only pick for the current round, before kick-off.'),
    'ROOM_CLOSED' => tr('Le salon ouvre 24 h avant le match et ferme 24 h après.', 'The room opens 24 h before the match and closes 24 h after.'),
    'ALREADY_RESOLVED' => 'Cette question a déjà sa réponse officielle.',
    'MFA_REQUIRED' => tr('Double authentification requise.', 'Two-factor authentication required.'),
    'FOUR_EYES' => tr('Une autre personne doit valider cette demande.', 'Someone else must approve this request.'),
    'COMPETITION_EXISTS' => 'Ce championnat est déjà enregistré.',
    'COMPETITION_IN_USE' => 'Des joueurs ont déjà pronostiqué sur ce championnat : désactive-le plutôt que de le supprimer ou d’en changer la source.',
    'FIXTURE_IN_USE' => 'Des joueurs ont déjà donné leur score pour ce match.',
    'MATCHDAY_FULL' => 'La journée compte déjà 5 matchs classés.',
    'NO_SEASON' => 'Aucune saison VibeRank ne couvre cette date.',
    'DEMO_ONLY' => tr('Disponible une fois l’app reliée au serveur PredVibe.', 'Available once the app is connected to a PredVibe server.'),
    'captcha_failed' => tr('La vérification anti-robot n’a pas abouti. Réessaie, ou recharge la page.', 'The anti-bot check did not complete. Try again, or reload the page.'),
    'invalid_credentials' => tr('E-mail ou mot de passe incorrect.', 'Wrong email or password.'),
    'email_not_confirmed' => tr('Confirme d’abord ton adresse avec le lien reçu par e-mail.', 'First confirm your address using the link we emailed you.'),
    'user_already_exists' => tr('Un compte existe déjà avec cet e-mail.', 'An account already exists for this email.'),
    'weak_password' => tr('Mot de passe trop faible.', 'Password too weak.'),
    'INVALID_COUNTRY' => tr('Choisis un pays de la liste.', 'Choose a country from the list.'),
    'RESIDENCE_COOLDOWN' => tr('Pays ou ville déjà modifiés. Nouveau changement possible dans 30 jours.', 'Country or city already changed. You can change them again in 30 days.'),
    'CITY_REQUIRED' => tr('Indique d’abord ta ville pour créer une coupe locale.', 'Set your city first to create a local cup.'),
    'ZONE_MISMATCH' => tr('Cette coupe est réservée à une autre zone de résidence.', 'This cup is reserved for another residence zone.'),
    'INVALID_INPUT' || 'INVALID_SELECTIONS' => tr('Vérifie les informations saisies.', 'Check what you entered.'),
    _ => tr('Le service a répondu par une erreur ($code).', 'The service returned an error ($code).'),
  };
}

abstract class Backend {
  Stream<String?> get sessions;
  String? get cacheOwner => null;
  String? get email;

  /// Faux quand l'adresse doit encore être confirmée par e-mail.
  Future<bool> signUp(String email, String password);
  Future<void> signIn(String email, String password);
  Future<void> resetPassword(String email);
  Future<void> changePassword(String password);

  /// Vrai après l'ouverture d'un lien de réinitialisation.
  bool recovering = false;
  Future<void> signOut();
  Future<dynamic> rpc(String fn, Json args);
}

class SupabaseBackend extends Backend {
  static Future<SupabaseBackend> start() async {
    final endpoint = Uri.parse(_url);
    if (kReleaseMode && (endpoint.scheme != 'https' || endpoint.host.isEmpty || endpoint.userInfo.isNotEmpty)) {
      throw StateError('HTTPS required');
    }
    await Supabase.initialize(
      url: _url,
      publishableKey: _key,
      debug: false,
      authOptions: FlutterAuthClientOptions(localStorage: _SecureStorage()),
    );
    return SupabaseBackend();
  }

  SupabaseClient get _c => Supabase.instance.client;

  @override
  String? get cacheOwner => _c.auth.currentUser?.id;

  @override
  Stream<String?> get sessions => _c.auth.onAuthStateChange.map((e) {
    if (e.event == AuthChangeEvent.passwordRecovery) recovering = true;
    return e.session?.user.id;
  }).distinct();
  @override
  String? get email => _c.auth.currentUser?.email;

  Future<T> _guard<T>(Future<T> Function() f) async {
    try {
      return await f().timeout(const Duration(seconds: 15));
    } on PostgrestException catch (e) {
      throw ApiError(e.message, '${e.details ?? ''}');
    } on AuthRetryableFetchException {
      throw const ApiError('OFFLINE');
    } on AuthException catch (e) {
      throw ApiError(e.code ?? e.message);
    } on Exception {
      // Délai dépassé, réseau coupé, TLS, portail captif : le serveur n'a rien confirmé.
      throw const ApiError('OFFLINE');
    }
  }

  @override
  Future<bool> signUp(String email, String password) async {
    // Hors du délai réseau : la personne peut avoir une case à cocher.
    final captcha = await captchaToken('signup');
    return _guard(() async {
      final r = await _c.auth.signUp(
        email: email,
        password: password,
        emailRedirectTo: authRedirectFor(isWeb: kIsWeb, baseUri: Uri.base),
        captchaToken: captcha,
      );
      return r.session != null;
    });
  }
  @override
  Future<void> signIn(String email, String password) async {
    final captcha = await captchaToken('login');
    await _guard(() => _c.auth.signInWithPassword(email: email, password: password, captchaToken: captcha));
  }
  @override
  Future<void> resetPassword(String email) async {
    final captcha = await captchaToken('recover');
    await _guard(
      () => _c.auth.resetPasswordForEmail(
        email,
        redirectTo: authRedirectFor(isWeb: kIsWeb, baseUri: Uri.base),
        captchaToken: captcha,
      ),
    );
  }
  @override
  Future<void> changePassword(String password) => _guard(() => _c.auth.updateUser(UserAttributes(password: password)));
  @override
  Future<void> signOut() => _guard(() => _c.auth.signOut(scope: SignOutScope.local));
  @override
  Future<dynamic> rpc(String fn, Json args) => _guard(() async => await _c.rpc<dynamic>(fn, params: args));
}

/// Session dans le Keychain / Keystore plutôt que dans les préférences.
class _SecureStorage extends LocalStorage {
  static const _s = FlutterSecureStorage();
  static const _k = 'session';
  @override
  Future<void> initialize() async {}
  @override
  Future<bool> hasAccessToken() async => await accessToken() != null;
  @override
  Future<String?> accessToken() async {
    try {
      return await _s.read(key: _k);
    } catch (_) {
      // Clé Keystore perdue (restauration d'appareil) : on repart d'une session vide.
      await _s.deleteAll();
      return null;
    }
  }

  @override
  Future<void> persistSession(String v) => _s.write(key: _k, value: v);
  @override
  Future<void> removePersistedSession() => _s.delete(key: _k);
}

Future<Backend> startBackend(SharedPreferences prefs) async {
  // Les anciennes entrées partagées ne peuvent pas être attribuées à un compte.
  for (final key in prefs.getKeys().where((k) => k.startsWith('cache:') && !k.startsWith('cache:v2:')).toList()) {
    await prefs.remove(key);
  }
  return isDemo ? DemoBackend(prefs) : await SupabaseBackend.start();
}

final prefsProvider = Provider<SharedPreferences>((_) => throw UnimplementedError());
final backendProvider = Provider<Backend>((_) => throw UnimplementedError());

final sessionProvider = StreamProvider<String?>((ref) => ref.watch(backendProvider).sessions.distinct());

/// Réponse et heure de la donnée ; [offline] quand elle vient du cache.
class Loaded {
  const Loaded(this.data, this.at, {this.offline = false});
  final dynamic data;
  final DateTime at;
  final bool offline;
}

typedef Query = ({String fn, String args});
Query query(String fn, [Json args = const {}]) => (fn: fn, args: jsonEncode(args));

// Keep retired sports out of offline discovery without altering personal history.
dynamic _visible(String fn, dynamic data) {
  if (data is! List) return data;
  final field = switch (fn) {
    'list_competitions' || 'list_fixtures' || 'next_fixtures' => 'sport',
    'list_sports' => 'code',
    _ => null,
  };
  if (field == null) return data;
  const retired = {'afl','netball','field_hockey','snooker','darts','lacrosse','table_tennis','badminton'};
  return data.where((r) => r is! Json || !retired.contains(r[field])).toList();
}

/// Lectures déjà servies depuis la copie locale pendant cette ouverture : une seule fois chacune.
final _servedProvider = Provider<Set<String>>((ref) => {});

/// Au-delà, les matchs ont trop changé pour être montrés, même un instant.
const _instant = Duration(hours: 12);

/// Toutes les lectures passent ici. À l'ouverture, la dernière copie connue s'affiche tout de suite et le réseau
/// la remplace dès qu'il répond ; ensuite, réseau d'abord, copie locale en secours.
final readProvider = FutureProvider.autoDispose.family<Loaded, Query>((ref, q) async {
  final prefs = ref.watch(prefsProvider);
  final api = ref.watch(backendProvider);
  final session = ref.watch(sessionProvider);
  final owner = api.cacheOwner;
  final key = owner == null || q.fn.startsWith('admin_') ? null : 'cache:v2:$owner:${q.fn}:${q.args}';
  if (key != null && session.hasValue && ref.read(_servedProvider).add(key)) {
    if (_cached(prefs, q, key) case final c? when DateTime.now().difference(c.at).abs() < _instant) {
      Future(() { if (ref.mounted) ref.invalidateSelf(); });
      return Loaded(c.data, c.at);
    }
  }
  try {
    final data = _visible(q.fn, await api.rpc(q.fn, jsonDecode(q.args) as Json));
    final now = DateTime.now();
    if (key != null && ref.mounted && owner == api.cacheOwner) {
      try {
        await prefs.setString(key, jsonEncode({'at': now.toUtc().toIso8601String(), 'data': data}));
      } on Exception {
        // Une erreur de stockage ne doit pas masquer une réponse serveur valide.
      }
    }
    return Loaded(data, now);
  } on ApiError catch (e) {
    if (key == null || !ref.mounted || owner != api.cacheOwner) rethrow;
    if (!e.offline) {
      if (e.code == 'FORBIDDEN' || e.code == 'NOT_FOUND' || e.code == 'SUSPENDED') await prefs.remove(key);
      rethrow;
    }
    if (_cached(prefs, q, key) case final c?) return c;
    await prefs.remove(key);
    rethrow;
  }
});

Loaded? _cached(SharedPreferences prefs, Query q, String key) {
  final hit = prefs.get(key);
  if (hit is! String) return null;
  try {
    final c = jsonDecode(hit);
    if (c is Json && c.containsKey('data') && c['at'] is String) {
      return Loaded(_visible(q.fn, c['data']), DateTime.parse(c['at'] as String).toLocal(), offline: true);
    }
  } on FormatException {
    // Un cache tronqué se reconstruit à la prochaine connexion.
  }
  return null;
}

Future<void> clearCache(SharedPreferences p) async {
  for (final k in p.getKeys().where((k) => k.startsWith('cache:')).toList()) {
    await p.remove(k);
  }
}
