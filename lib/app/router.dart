import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../models/mail_models.dart';
import '../models/user_model.dart';
import '../providers/auth_provider.dart';
import '../screens/auth/account_profile_screen.dart';
import '../screens/automation/automation_page.dart';
import '../screens/compose/compose_page.dart';
import '../screens/home/dashboard_page.dart';
import '../screens/inbox/inbox_page.dart';
import '../screens/inbox/message_detail_screen.dart';
import '../screens/reminders/reminders_page.dart';
import '../screens/schedule/schedule_page.dart';
import '../screens/settings/more_page.dart';
import '../screens/settings/notifications_page.dart';
import '../screens/settings/settings_page.dart';
import '../screens/templates/templates_page.dart';
import 'app_shell.dart';

/// Builds the authenticated application router with five persistent tabs and
/// full-screen secondary routes.
GoRouter createAppRouter({
  required AuthProvider auth,
  required AppUser user,
}) {
  final GlobalKey<NavigatorState> rootNavigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'root');
  return GoRouter(
    navigatorKey: rootNavigatorKey,
    initialLocation: '/home',
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (
          BuildContext context,
          GoRouterState state,
          StatefulNavigationShell navigationShell,
        ) {
          return AppShell(
            auth: auth,
            user: user,
            navigationShell: navigationShell,
          );
        },
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/home',
                builder: (BuildContext context, GoRouterState state) =>
                    DashboardPage(user: user),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/inbox',
                builder: (BuildContext context, GoRouterState state) =>
                    const InboxPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/compose',
                builder: (BuildContext context, GoRouterState state) =>
                    const ComposePage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/schedule',
                builder: (BuildContext context, GoRouterState state) =>
                    const SchedulePage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/more',
                builder: (BuildContext context, GoRouterState state) =>
                    MorePage(auth: auth, user: user),
                routes: <RouteBase>[
                  GoRoute(
                    path: 'account',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (BuildContext context, GoRouterState state) =>
                        AccountProfileScreen(provider: auth),
                  ),
                  GoRoute(
                    path: 'automation',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (BuildContext context, GoRouterState state) =>
                        const AutomationPage(),
                  ),
                  GoRoute(
                    path: 'templates',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (BuildContext context, GoRouterState state) =>
                        const TemplatesPage(),
                  ),
                  GoRoute(
                    path: 'reminders',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (BuildContext context, GoRouterState state) =>
                        const RemindersPage(),
                  ),
                  GoRoute(
                    path: 'settings',
                    parentNavigatorKey: rootNavigatorKey,
                    builder: (BuildContext context, GoRouterState state) =>
                        SettingsPage(auth: auth, user: user),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/notifications',
        builder: (BuildContext context, GoRouterState state) =>
            const NotificationsPage(),
      ),
      GoRoute(
        path: '/message/:id',
        builder: (BuildContext context, GoRouterState state) {
          final String id = state.pathParameters['id'] ?? '';
          final String? folderId = state.uri.queryParameters['folder'];
          MailFolder? folder;
          for (final MailFolder value in MailFolder.values) {
            if (value.id == folderId) {
              folder = value;
              break;
            }
          }
          return MessageDetailScreen(messageId: id, folderHint: folder);
        },
      ),
    ],
  );
}
