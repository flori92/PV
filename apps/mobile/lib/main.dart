import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/api.dart';
import 'core/l10n.dart';
import 'core/state.dart';
import 'core/theme.dart';
import 'core/widgets.dart';
import 'features/auth.dart';
import 'features/cosmetic_shop.dart';
import 'features/divisions.dart';
import 'features/history.dart';
import 'features/home.dart';
import 'features/legal.dart';
import 'features/matches.dart';
import 'features/player_card.dart';
import 'features/profile.dart';
import 'features/rank.dart';
import 'features/settings.dart';
import 'features/squads.dart';
import 'features/ticket.dart';
import 'features/trends.dart';
import 'features/vibe_ai.dart';
import 'features/vibe_quiz.dart';
import 'features/vibe_wrapped.dart';

/// Le serveur génère huit caractères non ambigus. Aucun paramètre libre ne
/// doit devenir un paramètre de navigation ou une autre route.
String? invitationCode(Uri uri) {
  if (uri.scheme != 'predvibe' || uri.host != 'invite' || uri.hasPort || uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment || uri.pathSegments.length != 1) return null;
  final code = uri.pathSegments.single.toUpperCase();
  return RegExp(r'^[A-HJ-NP-Z2-9]{8}$').hasMatch(code) ? code : null;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting();
  final prefs = await SharedPreferences.getInstance();
  final backend = await startBackend(prefs);
  runApp(ProviderScope(retry: (_, _) => null, overrides: [prefsProvider.overrideWithValue(prefs), backendProvider.overrideWithValue(backend)], child: const PredVibeApp()));
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref.listen(signedInProvider, (_, _) => refresh.value++);
  ref.listen(meProvider, (_, _) => refresh.value++);
  final router = GoRouter(
    initialLocation: '/splash',
    refreshListenable: refresh,
    redirect: (context, s) {
      // predvibe://invite/CODE
      if (s.uri.scheme == 'predvibe') {
        if (invitationCode(s.uri) case final code?) {
          Future.microtask(() => ref.read(pendingInviteProvider.notifier).set(code));
        }
        return '/splash';
      }
      final at = s.matchedLocation;
      if (at.startsWith('/legal')) return null;
      final session = ref.read(signedInProvider);
      final me = ref.read(meProvider);
      if (!session.hasValue) return at == '/splash' ? null : '/splash';
      if (session.value == false) return at == '/welcome' || at == '/login' || at == '/signup' ? null : '/welcome';
      if (!me.hasValue || me.value == null) return at == '/splash' ? null : '/splash';
      if (me.value!.data == null) return at == '/onboarding' ? null : '/onboarding';
      if (ref.read(pendingInviteProvider) case final code?) {
        Future.microtask(() => ref.read(pendingInviteProvider.notifier).set(null));
        return Uri(path: '/squads', queryParameters: {'code': code}).toString();
      }
      final api = ref.read(backendProvider);
      if (api.recovering) {
        api.recovering = false;
        return '/settings?password=1';
      }
      return const ['/splash', '/welcome', '/login', '/signup', '/onboarding', '/'].contains(at) ? '/home' : null;
    },
    routes: [
      GoRoute(path: '/', builder: (_, _) => const SplashPage()),
      GoRoute(path: '/splash', builder: (_, _) => const SplashPage()),
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomePage()),
      GoRoute(path: '/login', builder: (_, _) => const CredentialsPage(signUp: false)),
      GoRoute(path: '/signup', builder: (_, _) => const CredentialsPage(signUp: true)),
      GoRoute(path: '/onboarding', builder: (_, _) => const OnboardingPage()),
      GoRoute(path: '/legal/:doc', builder: (_, s) => LegalPage(s.pathParameters['doc']!)),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => Shell(shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/home', builder: (_, _) => const HomePage())],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/matches', builder: (_, _) => const MatchesPage())],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/squads',
                builder: (_, s) => SquadsPage(code: s.uri.queryParameters['code']),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/history',
                builder: (_, s) => HistoryPage(key: ValueKey(s.uri.query), tab: int.tryParse(s.uri.queryParameters['tab'] ?? '') ?? 0),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/profile', builder: (_, _) => const ProfilePage())],
          ),
        ],
      ),
      GoRoute(path: '/match/:id', builder: (_, s) => MatchPage(s.pathParameters['id']!)),
      GoRoute(path: '/rank', builder: (_, _) => const RankPage()),
      GoRoute(path: '/division', builder: (_, _) => const DivisionPage()),
      GoRoute(path: '/hall-of-fame', builder: (_, _) => const HallOfFamePage()),
      GoRoute(path: '/squad/:id', builder: (_, s) => SquadPage(s.pathParameters['id']!)),
      GoRoute(path: '/create-squad', builder: (_, _) => const CreateSquadPage()),
      GoRoute(path: '/stats', builder: (_, _) => const StatsPage()),
      GoRoute(path: '/player-card', builder: (_, _) => const PlayerCardPage()),
      GoRoute(path: '/quiz', builder: (_, _) => const VibeQuizPage()),
      GoRoute(path: '/wrapped', builder: (_, _) => const VibeWrappedPage()),
      GoRoute(path: '/cosmetics', builder: (_, _) => const CosmeticShopPage()),
      GoRoute(path: '/trends', builder: (_, _) => const TrendsPage()),
      GoRoute(path: '/vibe-ai', builder: (_, _) => const VibeAIPage()),
      GoRoute(path: '/friends', builder: (_, _) => const FriendsPage()),
      GoRoute(path: '/notifications', builder: (_, _) => const NotificationsPage()),
      GoRoute(
        path: '/settings',
        builder: (_, s) => SettingsPage(password: s.uri.queryParameters['password'] == '1'),
      ),
    ],
    errorBuilder: (context, _) => Scaffold(
      appBar: AppBar(),
      body: Center(
        child: EmptyState(Icons.explore_off_outlined, tr('Page introuvable', 'Page not found'), tr('Ce lien ne mène nulle part.', 'This link leads nowhere.'), action: tr('Accueil', 'Home'), onAction: () => context.go('/home')),
      ),
    ),
  );
  ref.onDispose(router.dispose);
  return router;
});

class PredVibeApp extends ConsumerWidget {
  const PredVibeApp({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    return MaterialApp.router(key: ValueKey(s.lang), title: 'PredVibe', debugShowCheckedModeBanner: false, routerConfig: ref.watch(routerProvider), theme: buildTheme(Brightness.light), darkTheme: buildTheme(Brightness.dark), themeMode: s.theme, locale: Locale(s.lang), supportedLocales: const [Locale('fr'), Locale('en')], localizationsDelegates: GlobalMaterialLocalizations.delegates);
  }
}

class Shell extends ConsumerStatefulWidget {
  const Shell(this.shell, {super.key});
  final StatefulNavigationShell shell;
  @override
  ConsumerState<Shell> createState() => _ShellState();
}

class _ShellState extends ConsumerState<Shell> {
  Timer? _timer;
  late final AppLifecycleListener _life;

  // Repli par interrogation : les écrans ouverts se rechargent chaque minute, jamais en arrière-plan.
  void _start() => _timer = Timer.periodic(const Duration(minutes: 1), (_) => ref.invalidate(readProvider));

  @override
  void initState() {
    super.initState();
    _start();
    _life = AppLifecycleListener(
      onHide: () => _timer?.cancel(),
      onShow: () {
        ref.invalidate(readProvider);
        _timer?.cancel();
        _start();
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    _life.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = [(Icons.home_outlined, Icons.home_rounded, tr('Accueil', 'Home')), (Icons.sports_soccer_outlined, Icons.sports_soccer, tr('Matchs', 'Matches')), (Icons.groups_outlined, Icons.groups, 'Squads'), (Icons.receipt_long_outlined, Icons.receipt_long, tr('Historique', 'History')), (Icons.person_outline, Icons.person, tr('Profil', 'Profile'))];
    void go(int i) => widget.shell.goBranch(i, initialLocation: i == widget.shell.currentIndex);
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final body = SafeArea(
      bottom: false,
      child: Column(
        children: [
          if (isDemo) const _DemoBanner(),
          Expanded(child: widget.shell),
          if (widget.shell.currentIndex < 2) const SlipBar(),
        ],
      ),
    );
    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            SafeArea(
              child: NavigationRail(
                selectedIndex: widget.shell.currentIndex,
                onDestinationSelected: go,
                labelType: NavigationRailLabelType.all,
                backgroundColor: context.pv.card,
                indicatorColor: Theme.of(context).colorScheme.primary,
                selectedIconTheme: IconThemeData(color: Theme.of(context).colorScheme.onPrimary),
                leading: const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Logo(wordmark: false, size: 32)),
                destinations: [for (final (o, s, l) in items) NavigationRailDestination(icon: Icon(o), selectedIcon: Icon(s), label: Text(l))],
              ),
            ),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: widget.shell.currentIndex,
        onDestinationSelected: go,
        destinations: [for (final (o, s, l) in items) NavigationDestination(icon: Icon(o), selectedIcon: Icon(s), label: l)],
      ),
    );
  }
}

class _DemoBanner extends StatelessWidget {
  const _DemoBanner();
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: violet,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Text(
      tr('Démonstration : clubs et résultats fictifs', 'Demo: fictional clubs and results'),
      textAlign: TextAlign.center,
      style: context.text.labelMedium!.copyWith(color: Colors.white),
    ),
  );
}
