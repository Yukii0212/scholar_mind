import 'package:go_router/go_router.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import '../../features/analytics/screens/analytics_screen.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/auth/screens/login_screen.dart';
import '../../features/countdown/screens/countdown_screen.dart';
import '../../features/data_sharing/screens/export_library_screen.dart';
import '../../features/data_sharing/screens/import_library_screen.dart';
import '../../features/data_sharing/screens/import_share_link_screen.dart';
import '../../features/data_sharing/screens/my_shared_links_screen.dart';
import '../../features/data_sharing/screens/share_hub_screen.dart';
import '../../features/flashcards/screens/flashcard_library_screen.dart';
import '../../features/grades/screens/home/grade_home_screen.dart';
import '../../features/home/screens/home_screen.dart';
import '../../features/home/screens/profile_screen.dart';
import '../../features/home/screens/appearance_screen.dart';
import '../../features/notes/screens/notes_screen.dart';
import '../../features/quiz/screens/quiz_library_screen.dart';
import '../../features/splash/screens/splash_screen.dart';
import '../../features/study_streak/screens/study_streak_screen.dart';

part 'app_router.g.dart';

@riverpod
GoRouter appRouter(AppRouterRef ref) {
  var session = ref.read(authSessionProvider);
  final router = GoRouter(
    initialLocation: '/splash',
    redirect: (context, state) {
      // Incoming `scholarmind://share/{id}` deep links arrive as the raw
      // platform route (both on cold start and while already running) —
      // go_router tries to match that whole URI as a location by default,
      // which never matches any path-based route. Rewrite it to the actual
      // in-app path before normal matching/auth redirects run.
      if (state.uri.scheme == 'scholarmind' && state.uri.host == 'share') {
        final segments = state.uri.pathSegments;

        if (segments.length != 1 || !_shareId.hasMatch(segments.single)) {
          return '/home';
        }

        return '/import/share/${segments.single}';
      }

      final location = state.matchedLocation;
      final isOnSplash = location == '/splash';
      final isOnLogin = location == '/login';
      final isShareLink = _sharePath.hasMatch(location) ||
          _sharePath.hasMatch(state.uri.path);

      // Always allow the splash screen to display.
      if (isOnSplash) {
        return null;
      }

      if (session.isLoading) {
        return isShareLink ? _loginForShare(state.uri.path) : null;
      }

      final isLoggedIn = session.asData?.value != null;
      // Guests may only access the login screen.
      if (!isLoggedIn && !isOnLogin) {
        return isShareLink ? _loginForShare(state.uri.path) : '/login';
      }

      // Logged-in users should not return to the login screen.
      if (isLoggedIn && isOnLogin) {
        final destination = state.uri.queryParameters['continue'];
        return destination != null && _sharePath.hasMatch(destination)
            ? destination
            : '/home';
      }

      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) => HomeScreen(child: child),
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => const DashboardView(),
          ),
          GoRoute(
            path: '/notes',
            builder: (context, state) => const NotesScreen(),
          ),
          GoRoute(
            path: '/flashcards',
            builder: (context, state) => const FlashcardLibraryScreen(),
          ),
          GoRoute(
            path: '/quiz',
            builder: (context, state) => const QuizLibraryScreen(),
          ),
          GoRoute(
            path: '/grades',
            builder: (context, state) => const GradeHomeScreen(),
          ),
          GoRoute(
            path: '/analytics',
            builder: (context, state) => const AnalyticsScreen(),
          ),
          GoRoute(
            path: '/study-streak',
            builder: (context, state) => const StudyStreakScreen(),
          ),
          GoRoute(
            path: '/countdown',
            builder: (context, state) => const CountdownScreen(),
          ),
          GoRoute(
            path: '/profile',
            builder: (context, state) => const ProfileScreen(),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) =>
            const AppearanceScreen(),
          ),
          GoRoute(
            path: '/share',
            builder: (context, state) =>
            const ShareHubScreen(),
          ),
          GoRoute(
            path: '/export',
            builder: (context, state) =>
            const ExportLibraryScreen(),
          ),
          GoRoute(
            path: '/import',
            builder: (context, state) =>
            const ImportLibraryScreen(),
          ),
          GoRoute(
            path: '/share/links',
            builder: (context, state) =>
            const MySharedLinksScreen(),
          ),
          GoRoute(
            path: '/import/share/:shareId',
            builder: (context, state) =>
                ImportShareLinkScreen(
                  shareId: state.pathParameters['shareId']!,
                ),
          ),
        ],
      ),
    ],
  );

  ref.listen(authSessionProvider, (_, next) {
    session = next;
    router.refresh();
  });
  ref.onDispose(router.dispose);

  return router;
}

final _shareId = RegExp(r'^[a-zA-Z0-9_-]+$');
final _sharePath = RegExp(r'^/import/share/[a-zA-Z0-9_-]+$');

String _loginForShare(String path) => Uri(
      path: '/login',
      queryParameters: {'continue': path},
    ).toString();
