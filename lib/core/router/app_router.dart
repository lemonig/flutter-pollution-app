import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/login_page.dart';
import '../../features/auth/providers/auth_providers.dart';
import '../../features/auth/providers/auth_state.dart';
import '../../features/dashboard/presentation/dashboard_page.dart';
import '../../features/profile/presentation/profile_page.dart';
import '../../features/reminder/presentation/reminder_page.dart';
import '../../features/report/presentation/report_page.dart';
import '../../features/shell/presentation/home_shell_page.dart';
import '../../features/todo/presentation/todo_page.dart';

/// 路由路径集中管理，避免各页面硬编码字符串。
class AppRoutes {
  const AppRoutes._();

  static const String login = '/login';
  static const String todo = '/todo';
  static const String reminder = '/reminder';
  static const String dashboard = '/dashboard';
  static const String report = '/report';
  static const String profile = '/profile';
}

final Provider<GoRouter> routerProvider = Provider<GoRouter>((Ref ref) {
  final _AuthRefresh refresh = _AuthRefresh(ref);
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: AppRoutes.todo,
    refreshListenable: refresh,
    debugLogDiagnostics: kDebugMode,
    redirect: (BuildContext context, GoRouterState state) {
      final AuthState auth = ref.read(authProvider);
      final bool atLogin = state.matchedLocation == AppRoutes.login;

      if (auth.status == AuthStatus.unknown) return null;

      if (!auth.isAuthenticated) {
        return atLogin ? null : AppRoutes.login;
      }
      if (atLogin) return AppRoutes.todo;
      return null;
    },
    routes: <RouteBase>[
      GoRoute(
        path: AppRoutes.login,
        name: 'login',
        builder: (BuildContext context, GoRouterState state) =>
            const LoginPage(),
      ),
      StatefulShellRoute.indexedStack(
        builder:
            (
              BuildContext context,
              GoRouterState state,
              StatefulNavigationShell navigationShell,
            ) => HomeShellPage(navigationShell: navigationShell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.todo,
                name: 'todo',
                builder: (BuildContext context, GoRouterState state) =>
                    const TodoPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.reminder,
                name: 'reminder',
                builder: (BuildContext context, GoRouterState state) =>
                    const ReminderPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.dashboard,
                name: 'dashboard',
                builder: (BuildContext context, GoRouterState state) =>
                    const DashboardPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.report,
                name: 'report',
                builder: (BuildContext context, GoRouterState state) =>
                    const ReportPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: AppRoutes.profile,
                name: 'profile',
                builder: (BuildContext context, GoRouterState state) =>
                    const ProfilePage(),
              ),
            ],
          ),
        ],
      ),
    ],
  );
});

/// 监听登录态变化，触发 go_router 重新计算 redirect。
class _AuthRefresh extends ChangeNotifier {
  _AuthRefresh(Ref ref) {
    _subscription = ref.listen<AuthState>(authProvider, (
      AuthState? previous,
      AuthState next,
    ) {
      if (previous?.status != next.status) notifyListeners();
    });
  }

  late final ProviderSubscription<AuthState> _subscription;

  @override
  void dispose() {
    _subscription.close();
    super.dispose();
  }
}
