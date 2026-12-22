import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/config/app_config.dart';
import '../core/theme/app_theme.dart';
import '../models/user_model.dart';
import '../providers/app_providers.dart';
import '../providers/auth_provider.dart';
import '../providers/notification_controller.dart';
import '../repositories/notification_repository.dart';
import '../services/push_messaging.dart';
import '../widgets/auth/user_avatar.dart';
import 'app_services.dart';

/// Responsive authenticated shell with a bottom NavigationBar on compact
/// layouts and a NavigationRail on wide layouts. It also owns the FCM device
/// token lifecycle and notification deep-link handling for the signed-in user.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({
    super.key,
    required this.auth,
    required this.user,
    required this.navigationShell,
  });

  final AuthProvider auth;
  final AppUser user;
  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> with WidgetsBindingObserver {
  static const List<NavigationDestination> _destinations =
      <NavigationDestination>[
    NavigationDestination(
      icon: Icon(Icons.grid_view_outlined),
      selectedIcon: Icon(Icons.grid_view_rounded),
      label: 'Home',
    ),
    NavigationDestination(
      icon: Icon(Icons.inbox_outlined),
      selectedIcon: Icon(Icons.inbox_rounded),
      label: 'Inbox',
    ),
    NavigationDestination(
      icon: Icon(Icons.edit_note_outlined),
      selectedIcon: Icon(Icons.edit_note_rounded),
      label: 'Compose',
    ),
    NavigationDestination(
      icon: Icon(Icons.schedule_outlined),
      selectedIcon: Icon(Icons.schedule_rounded),
      label: 'Schedule',
    ),
    NavigationDestination(
      icon: Icon(Icons.more_horiz_rounded),
      selectedIcon: Icon(Icons.more_horiz_rounded),
      label: 'More',
    ),
  ];

  AppServices? _services;
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<String>? _openedRoutesSub;
  StreamSubscription<void>? _foregroundSub;
  Timer? _pollTimer;
  String? _currentToken;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _startPush());
  }

  Future<void> _startPush() async {
    if (!mounted) return;
    final AppServices services = ref.read(appServicesProvider);
    _services = services;
    _tokenRefreshSub =
        services.pushMessaging.tokenRefresh.listen(_registerToken);
    _openedRoutesSub = services.pushMessaging.openedRoutes.listen(_openRoute);
    _foregroundSub =
        services.pushMessaging.foregroundMessages.listen((_) {
      if (!mounted) return;
      ref.read(notificationControllerProvider.notifier).refresh();
      ref.invalidate(activityNotificationRefreshMarker);
    });
    if (!services.demoMode) {
      // Pick up server-created automation notifications while the app is open.
      _pollTimer = Timer.periodic(const Duration(seconds: 60), (_) {
        if (!mounted) return;
        ref.read(notificationControllerProvider.notifier).refresh();
      });
    }
    String? token;
    try {
      token = await services.pushMessaging.initialize();
    } catch (_) {
      token = null;
    }
    if (token != null) {
      _registerToken(token);
    }
  }

  Future<void> _registerToken(String token) async {
    final String clean = token.trim();
    if (clean.isEmpty) return;
    _currentToken = clean;
    final AppServices? services = _services;
    if (services == null) return;
    try {
      await services.notifications.registerDeviceToken(
        token: clean,
        platform: PushMessaging.platformName(),
        deviceLabel: PushMessaging.platformName(),
        appVersion: AppConfig.appVersion,
      );
    } catch (_) {
      // Token registration is best effort and never blocks the UI.
    }
  }

  void _openRoute(String route) {
    if (!mounted) return;
    final String clean = route.trim();
    if (!clean.startsWith('/')) return;
    if (clean.startsWith('/message/')) {
      context.push(clean);
    } else {
      context.go(clean);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      ref.read(notificationControllerProvider.notifier).refresh();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tokenRefreshSub?.cancel();
    _openedRoutesSub?.cancel();
    _foregroundSub?.cancel();
    _pollTimer?.cancel();
    final AppServices? services = _services;
    final String? token = _currentToken;
    if (services != null && token != null && token.isNotEmpty) {
      // Best-effort: stop delivering this device's alerts after sign-out.
      final NotificationRepository notifications = services.notifications;
      unawaited(() async {
        try {
          await notifications.unregisterDeviceToken(token);
        } catch (_) {
          // Ignored: the user may already be signed out.
        }
      }());
    }
    super.dispose();
  }

  void _onDestinationSelected(int index) {
    widget.navigationShell.goBranch(
      index,
      initialLocation: index == widget.navigationShell.currentIndex,
    );
  }

  @override
  Widget build(BuildContext context) {
    final bool wide = MediaQuery.sizeOf(context).width >= 1040;
    final int currentIndex = widget.navigationShell.currentIndex;
    final int unread = ref.watch(unreadNotificationCountProvider);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: wide ? 20 : 16,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                gradient: AppColors.heroGradient,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Icon(
                Icons.mark_email_unread_rounded,
                color: Colors.white,
                size: 20,
              ),
            ),
            const SizedBox(width: 10),
            const Text('AutoMail'),
          ],
        ),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
        actions: <Widget>[
          IconButton(
            key: const Key('notifications_button'),
            tooltip: 'Notifications',
            onPressed: () => context.push('/notifications'),
            icon: Badge.count(
              count: unread,
              isLabelVisible: unread > 0,
              child: const Icon(Icons.notifications_none_rounded),
            ),
          ),
          const SizedBox(width: 2),
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Tooltip(
              message: 'Account',
              child: InkWell(
                key: const Key('open_account_button'),
                customBorder: const CircleBorder(),
                onTap: () => context.push('/more/account'),
                child: UserAvatar(user: widget.user, radius: 18),
              ),
            ),
          ),
        ],
      ),
      body: wide
          ? Row(
              children: <Widget>[
                NavigationRail(
                  selectedIndex: currentIndex,
                  onDestinationSelected: _onDestinationSelected,
                  labelType: NavigationRailLabelType.all,
                  minWidth: 84,
                  groupAlignment: -0.72,
                  destinations: _destinations
                      .map(
                        (NavigationDestination d) => NavigationRailDestination(
                          icon: d.icon,
                          selectedIcon: d.selectedIcon,
                          label: Text(d.label),
                        ),
                      )
                      .toList(growable: false),
                ),
                const VerticalDivider(width: 1, color: AppColors.border),
                Expanded(child: widget.navigationShell),
              ],
            )
          : widget.navigationShell,
      floatingActionButton: (currentIndex == 0 || currentIndex == 1)
          ? FloatingActionButton.extended(
              key: const Key('shell_compose_fab'),
              onPressed: () => context.go('/compose'),
              icon: const Icon(Icons.edit_rounded, size: 19),
              label: const Text('Compose'),
            )
          : null,
      bottomNavigationBar: wide
          ? null
          : DecoratedBox(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: NavigationBar(
                selectedIndex: currentIndex,
                onDestinationSelected: _onDestinationSelected,
                destinations: _destinations,
              ),
            ),
    );
  }
}

/// Marker invalidated when a foreground push arrives so the activity section
/// can be refreshed the next time it is visible.
final Provider<int> activityNotificationRefreshMarker =
    Provider<int>((Ref ref) => 0);
