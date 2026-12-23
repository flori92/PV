import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/api.dart';
import 'core/captcha.dart';
import 'core/l10n.dart';
import 'core/state.dart';
import 'core/theme.dart';
import 'core/widgets.dart';
import 'features/auth.dart';
import 'features/challenges.dart';
import 'features/cosmetic_shop.dart';
import 'features/discover.dart';
import 'features/divisions.dart';
import 'features/history.dart';
import 'features/home.dart';
import 'features/journal.dart';
import 'features/legal.dart';
import 'features/matches.dart';
import 'features/player_card.dart';
import 'features/profile.dart';
import 'features/rank.dart';
import 'features/settings.dart';
import 'features/squads.dart';
import 'features/team_alerts.dart';
import 'features/ticket.dart';
import 'features/trends.dart';
import 'features/videos.dart';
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
  // Charge aussi les formats de date : inutile d'embarquer une seconde fois ceux de toutes les langues.
  await GlobalMaterialLocalizations.delegate.load(const Locale('fr'));
  final prefs = await SharedPreferences.getInstance();
  final backend = await startBackend(prefs);
  runApp(ProviderScope(retry: (_, _) => null, overrides: [prefsProvider.overrideWithValue(prefs), backendProvider.overrideWithValue(backend)], child: const PredVibeApp()));
}

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  ref.listen(signedInProvider, (_, _) => refresh.value++);
  ref.listen(meProvider, (_, _) => refresh.value++);
  // Preserve a notification destination while the session/profile is restored.
  String? pendingMatch;
  final router = GoRouter(
    navigatorKey: captchaNavigator,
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
      if (at.startsWith('/legal') || at == '/journal' || at.startsWith('/journal/')) return null;
      final session = ref.read(signedInProvider);
      final me = ref.read(meProvider);
      if (s.uri.queryParameters['live'] == '1' &&
          RegExp(r'^/match/[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}$').hasMatch(s.uri.path) &&
          (!session.hasValue || !me.hasValue || me.value == null)) {
        pendingMatch = '${s.uri.path}?live=1';
      }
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
      if (pendingMatch != null && const ['/splash','/login','/welcome','/'].contains(at)) {
        final next = pendingMatch;
        pendingMatch = null;
        return next;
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
      GoRoute(path: '/journal', builder: (_, _) => const DeskPage()),
      GoRoute(path: '/journal/:slug/:story', builder: (_, s) => DeskPage(key: ValueKey(s.uri.path), slug: s.pathParameters['slug'], story: int.tryParse(s.pathParameters['story']!))),
      GoRoute(path: '/journal/:slug', builder: (_, s) => DeskPage(key: ValueKey(s.uri.path), slug: s.pathParameters['slug'])),
      GoRoute(path: '/agenda/:sport', builder: (_, s) => DeskPage(key: ValueKey(s.uri.path), sport: s.pathParameters['sport'])),
      StatefulShellRoute.indexedStack(
        builder: (_, _, shell) => Shell(shell),
        branches: [
          StatefulShellBranch(
            routes: [GoRoute(path: '/home', builder: (_, _) => const HomePage())],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/matches',
                builder: (_, s) => MatchesPage(key: ValueKey(s.uri.query), searchOnOpen: s.uri.queryParameters['search'] == '1'),
              ),
            ],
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
          StatefulShellBranch(
            routes: [GoRoute(path: '/live', builder: (_, _) => const HomePage(live: true))],
          ),
          StatefulShellBranch(
            routes: [GoRoute(path: '/standings', builder: (_, _) => const RankPage(standings: true))],
          ),
        ],
      ),
      GoRoute(path: '/match/:id', builder: (_, s) => MatchPage(s.pathParameters['id']!,timeline:s.uri.queryParameters['live']=='1')),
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
      GoRoute(path: '/teams', builder: (_, _) => const TeamsPage()),
      GoRoute(path: '/notifications', builder: (_, _) => const NotificationsPage()),
      GoRoute(path: '/discover', builder: (_, _) => const DiscoverPage()),
      GoRoute(path: '/videos', builder: (_, _) => const VideosPage()),
      GoRoute(path: '/challenges', builder: (_, _) => const ChallengesPage()),
      GoRoute(path: '/challenge/:id', builder: (_, s) => ChallengePage(s.pathParameters['id']!)),
      GoRoute(path: '/create-challenge', builder: (_, s) => CreateChallengePage(squad: s.uri.queryParameters['squad'])),
      GoRoute(path: '/nation', builder: (_, _) => const NationPage()),
      GoRoute(path: '/awards', builder: (_, _) => const AwardsPage()),
      GoRoute(path: '/academy', builder: (_, _) => const AcademyPage()),
      GoRoute(
        path: '/settings',
        builder: (_, s) => SettingsPage(password: s.uri.queryParameters['password'] == '1'),
      ),
    ],
    errorBuilder: (context, _) => Scaffold(
      appBar: AppBar(),
      body: Center(
        child: EmptyState(
          Icons.explore_off_outlined,
          tr('Page introuvable', 'Page not found'),
          tr('Ce lien ne mène nulle part.', 'This link leads nowhere.'),
          action: tr('Accueil', 'Home'),
          onAction: () => context.go('/home'),
        ),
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
    return MaterialApp.router(
      key: ValueKey(s.lang),
      title: 'PredVibe',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const DragScroll(),
      routerConfig: ref.watch(routerProvider),
      theme: buildTheme(Brightness.light),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: s.theme,
      locale: Locale(s.lang),
      supportedLocales: const [Locale('fr'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
    );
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
    // Calendar and profile retain their deep links and navigation stacks.
    final items = [
      (0, Icons.home_outlined, Icons.home_rounded, tr('Accueil', 'Home')),
      (5, Icons.sensors_outlined, Icons.sensors, tr('Direct', 'Live')),
      (3, Icons.receipt_long_outlined, Icons.receipt_long, tr('Pronos', 'Picks')),
      (2, Icons.groups_outlined, Icons.groups, tr('Ligues', 'Leagues')),
      (6, Icons.emoji_events_outlined, Icons.emoji_events, tr('Classement', 'Ranks')),
    ];
    final current = widget.shell.currentIndex;
    final active = items.indexWhere((e) => e.$1 == current);
    void go(int i) {
      final branch = items[i].$1;
      widget.shell.goBranch(branch, initialLocation: branch == current);
    }

    final wide = MediaQuery.sizeOf(context).width >= 1000;
    final showPicks = current == 0 || current == 5 || current == 1;
    final columns = wide && (current == 0 || current == 5);
    return Scaffold(
      body: SafeArea(
        bottom: wide,
        child: Column(
          children: [
            if (isDemo) const _DemoBanner(),
            if (wide)
              Material(
                color: context.pv.card,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                  child: Row(
                    children: [
                      const HomeLogo(),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final (i, item) in items.indexed)
                                TextButton.icon(
                                  onPressed: () => go(i),
                                  icon: Icon(item.$2, size: 19),
                                  label: Text(item.$4),
                                  style: TextButton.styleFrom(foregroundColor: i == active ? context.pv.accent : context.pv.muted),
                                ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(tooltip: tr('Découvrir', 'Discover'), onPressed: () => context.push('/discover'), icon: const Icon(Icons.explore_outlined)),
                      IconButton(tooltip: tr('Calendrier', 'Calendar'), onPressed: () => context.go('/matches'), icon: const Icon(Icons.calendar_month_outlined)),
                      const WalletChip(),
                      const AccountActions(),
                    ],
                  ),
                ),
              ),
            Expanded(child: widget.shell),
            if (showPicks && !columns) const SlipBar(),
          ],
        ),
      ),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: active < 0 ? 0 : active,
              onDestinationSelected: go,
              destinations: [for (final (_, o, s, l) in items) NavigationDestination(icon: Icon(o), selectedIcon: Icon(s), label: l)],
            ),
    );
  }
}

class _DemoBanner extends StatelessWidget {
  const _DemoBanner();
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: carbon,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
    child: Text(
      tr('Démonstration : clubs et résultats fictifs', 'Demo: fictional clubs and results'),
      textAlign: TextAlign.center,
      style: context.text.labelMedium!.copyWith(color: Colors.white),
    ),
  );
}
