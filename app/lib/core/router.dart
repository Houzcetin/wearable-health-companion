import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../data/providers.dart';
import '../features/auth/auth_screens.dart';
import '../features/coach/coach_screen.dart';
import '../features/play/habits/habit_detail_screen.dart';
import '../features/play/habits/habit_picker_screen.dart';
import '../features/play/habits/habits_screen.dart';
import '../features/play/invite_screen.dart';
import '../features/play/league_screen.dart';
import '../features/play/ozzie/ozzie_editor_screen.dart';
import '../features/play/play_screen.dart';
import '../features/play/track/challenge_screen.dart';
import '../features/play/track/finish_screen.dart';
import '../features/play/track/new_challenge_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/today/today_screen.dart';
import '../features/trends/domain/trends.dart';
import '../features/trends/trends_screen.dart';
import '../features/vitals/heart_rate_screen.dart';
import '../features/vitals/vitals_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = ValueNotifier(0);
  String? accountId;
  bool hasEnteredShell = false;
  void changed() => refresh.value++;
  ref.listen(currentUserProvider, (_, _) => changed());
  ref.listen(profileProvider, (_, _) => changed());
  ref.listen(connectionProvider, (_, _) => changed());
  ref.listen(consentDeferredProvider, (_, _) => changed());
  ref.listen(connectionDeferredProvider, (_, _) => changed());

  final router = GoRouter(
    initialLocation: '/today',
    refreshListenable: refresh,
    redirect: (context, state) {
      if (!ref.read(backendConfiguredProvider)) return null;
      final path = state.uri.path;
      final user = ref.read(currentUserProvider);
      if (accountId != user?.id) {
        accountId = user?.id;
        hasEnteredShell = false;
      }
      if (user == null) {
        return path == '/welcome' || path == '/sign-in' ? null : '/welcome';
      }
      final profile = ref.read(profileProvider);
      if (profile.hasError || profile.value?.userId != user.id) {
        return path == '/consent' ? null : '/consent';
      }
      if (!profile.value!.hasHealthConsent) {
        if (path == '/consent') return null;
        if (!ref.read(consentDeferredProvider) || path == '/connect') {
          return '/consent';
        }
        return path == '/welcome' || path == '/sign-in' ? '/today' : null;
      }
      final connection = ref.read(connectionProvider);
      if (connection.asData?.value?.isActive == true) {
        hasEnteredShell = true;
      }
      // Status not known yet, as on every cold start: wait on Today, which shows
      // its own progress, instead of flashing the connect screen.
      if (connection.isLoading && !connection.hasValue && !connection.hasError) {
        return ['/welcome', '/sign-in', '/consent'].contains(path) ? '/today' : null;
      }
      if (connection.isLoading ||
          connection.hasError ||
          connection.value?.isActive != true) {
        if (path == '/connect' || path == '/settings') return null;
        if ((!hasEnteredShell && !ref.read(connectionDeferredProvider)) ||
            path == '/welcome' ||
            path == '/sign-in' ||
            path == '/consent') {
          return '/connect';
        }
        return null;
      }
      // A connected user may still open the connect screen from Settings' Manage
      // connection, to reconnect and grant access that is missing (such as device
      // info). Without that marker the router sent them there itself, before the
      // status was known, so they go on to Today.
      if (path == '/connect') {
        return state.uri.queryParameters.containsKey('manage') ? null : '/today';
      }
      return ['/welcome', '/sign-in', '/consent'].contains(path) ? '/today' : null;
    },
    routes: [
      GoRoute(path: '/welcome', builder: (_, _) => const WelcomeScreen()),
      GoRoute(path: '/sign-in', builder: (_, _) => const SignInScreen()),
      GoRoute(path: '/consent', builder: (_, _) => const ConsentScreen()),
      GoRoute(path: '/connect', builder: (_, _) => const ConnectScreen()),
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _Shell(shell: shell),
        branches: [
          StatefulShellBranch(routes: [GoRoute(
            path: '/today',
            builder: (_, _) => const TodayScreen(),
            routes: [GoRoute(
              path: 'vitals',
              builder: (_, _) => const VitalsScreen(),
              routes: [
                GoRoute(path: 'heart-rate', builder: (_, _) => const HeartRateScreen()),
                GoRoute(
                  path: ':metric',
                  // An unknown metric goes back to the list.
                  redirect: (_, state) =>
                      TrendMetric.values.asNameMap().containsKey(state.pathParameters['metric'])
                      ? null : '/today/vitals',
                  builder: (_, state) => TrendsScreen.single(
                    TrendMetric.values.byName(state.pathParameters['metric']!)),
                ),
              ],
            )],
          )]),
          StatefulShellBranch(routes: [GoRoute(
            path: '/trends',
            builder: (_, state) => TrendsScreen(
              initialMetric: state.uri.queryParameters['metric'],
              launchId: state.extra,
            ),
          )]),
          StatefulShellBranch(routes: [GoRoute(
            path: '/play',
            builder: (_, _) => const PlayScreen(),
            routes: [
              GoRoute(path: 'ozzie', builder: (_, _) => const OzzieEditorScreen()),
              GoRoute(path: 'league', builder: (_, _) => const LeagueScreen()),
              GoRoute(path: 'invite', builder: (_, _) => const InviteScreen()),
              GoRoute(
                path: 'habits',
                builder: (_, state) => HabitsScreen(initialHabitId: state.uri.queryParameters['habit']),
                routes: [
                  GoRoute(path: 'new', builder: (_, _) => const HabitPickerScreen()),
                  GoRoute(
                    path: ':id',
                    builder: (_, state) => HabitDetailScreen(habitId: state.pathParameters['id']!),
                  ),
                ],
              ),
              GoRoute(path: 'challenge/new', builder: (_, _) => const NewChallengeScreen()),
              GoRoute(
                path: 'challenge/:id',
                builder: (_, state) => ChallengeScreen(id: _challengeId(state)),
                routes: [
                  GoRoute(
                    path: 'finish',
                    builder: (_, state) => FinishScreen(id: _challengeId(state)),
                  ),
                ],
              ),
            ],
          )]),
          StatefulShellBranch(routes: [GoRoute(
            path: '/coach',
            builder: (_, state) => CoachScreen(
              initialQuestion: state.uri.queryParameters['q'],
              launchId: state.extra,
            ),
          )]),
          _branch('/settings', const SettingsScreen()),
        ],
      ),
    ],
  );
  ref.onDispose(() {
    router.dispose();
    refresh.dispose();
  });
  return router;
});

StatefulShellBranch _branch(String path, Widget screen) => StatefulShellBranch(
  routes: [GoRoute(path: path, builder: (_, _) => screen)],
);

class _Shell extends ConsumerWidget {
  const _Shell({required this.shell});
  final StatefulNavigationShell shell;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
    body: shell,
    bottomNavigationBar: DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: NavigationBar(
        selectedIndex: shell.currentIndex,
        onDestinationSelected: (i) {
          // Re-tapping the selected tab must not rebuild it: a reset recreates
          // the screen and any open sheet, so only Today scrolls to the top.
          if (i == shell.currentIndex) {
            if (i == 0) ref.read(todayScrollToTopProvider.notifier).request();
            return;
          }
          shell.goBranch(i);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.wb_sunny_outlined),
            selectedIcon: Icon(Icons.wb_sunny),
            label: 'Today',
          ),
          NavigationDestination(
            icon: Icon(Icons.show_chart),
            selectedIcon: Icon(Icons.insights),
            label: 'Trends',
          ),
          NavigationDestination(
            icon: Icon(Icons.emoji_events_outlined),
            selectedIcon: Icon(Icons.emoji_events),
            label: 'Play',
          ),
          NavigationDestination(
            icon: Icon(Icons.chat_bubble_outline),
            selectedIcon: Icon(Icons.chat_bubble),
            label: 'Coach',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    ),
  );
}

/// The challenge id in a /play/challenge/:id path; -1 (no such challenge) if malformed.
int _challengeId(GoRouterState state) => int.tryParse(state.pathParameters['id'] ?? '') ?? -1;
