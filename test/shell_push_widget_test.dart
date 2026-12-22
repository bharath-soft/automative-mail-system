import 'package:automated_mail_system/app/app_services.dart';
import 'package:automated_mail_system/models/notification_models.dart';
import 'package:automated_mail_system/repositories/notification_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/recording_push_messaging.dart';
import 'support/widget_harness.dart';

AppNotification _unread({required String id, required String title}) {
  return AppNotification(
    id: id,
    userId: 'local-user',
    title: title,
    body: 'Body for $title',
    type: 'new_email',
    isRead: false,
    createdAt: DateTime.now(),
  );
}

void main() {
  testWidgets(
      'AppShell registers FCM tokens, refreshes on foreground push and opens routes',
      (WidgetTester tester) async {
    final RecordingPushMessaging push = RecordingPushMessaging()
      ..initialToken = 'initial-fcm-token';
    final AppServices services = AppServices.inMemory(pushMessaging: push);
    final WidgetHarness harness = WidgetHarness(services: services);
    addTearDown(harness.dispose);
    final InMemoryNotificationRepository repo =
        services.notifications as InMemoryNotificationRepository;

    await harness.pump(tester);

    expect(push.initializeCalls, 1);
    expect(repo.registeredDeviceCount, 1);

    // Rotated tokens are registered as they arrive.
    push.emitTokenRefresh('rotated-fcm-token');
    await tester.pumpAndSettle();
    expect(repo.registeredDeviceCount, 2);

    // A foreground push refreshes the unread badge without user action.
    repo.addNotification(_unread(id: 'fg-1', title: 'Fresh alert'));
    push.emitForegroundMessage();
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('notifications_button')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );

    // Notification taps navigate through the allowlisted app route.
    push.emitOpenedRoute('/more/settings');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pref_new_email')), findsOneWidget);
  });

  testWidgets('AppShell opens a pushed message deep link on the detail screen',
      (WidgetTester tester) async {
    final RecordingPushMessaging push = RecordingPushMessaging();
    final WidgetHarness harness = WidgetHarness(
      services: AppServices.inMemory(pushMessaging: push),
    );
    addTearDown(harness.dispose);
    await harness.pump(tester);

    push.emitOpenedRoute('/message/demo-1');
    await tester.pumpAndSettle();

    expect(find.text('Project review meeting'), findsOneWidget);
    expect(find.byKey(const Key('detail_star_button')), findsOneWidget);
    expect(find.text('Overview'), findsNothing);
  });

  testWidgets('resuming the app from the background refreshes notifications',
      (WidgetTester tester) async {
    final RecordingPushMessaging push = RecordingPushMessaging();
    final AppServices services = AppServices.inMemory(pushMessaging: push);
    final WidgetHarness harness = WidgetHarness(services: services);
    addTearDown(harness.dispose);
    final InMemoryNotificationRepository repo =
        services.notifications as InMemoryNotificationRepository;
    await harness.pump(tester);

    expect(
      find.descendant(
        of: find.byKey(const Key('notifications_button')),
        matching: find.text('1'),
      ),
      findsOneWidget,
    );

    repo.addNotification(_unread(id: 'resume-1', title: 'While you were away'));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(
      find.descendant(
        of: find.byKey(const Key('notifications_button')),
        matching: find.text('2'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('signing out unregisters the current push device token',
      (WidgetTester tester) async {
    final RecordingPushMessaging push = RecordingPushMessaging()
      ..initialToken = 'signout-token';
    final AppServices services = AppServices.inMemory(pushMessaging: push);
    final WidgetHarness harness = WidgetHarness(services: services);
    addTearDown(harness.dispose);
    final InMemoryNotificationRepository repo =
        services.notifications as InMemoryNotificationRepository;
    await harness.pump(tester);
    expect(repo.registeredDeviceCount, 1);

    await tapVisible(tester, find.byKey(const Key('open_account_button')));
    await tapVisible(tester, find.byKey(const Key('sign_out_button')));
    await tester.tap(find.byKey(const Key('confirm_sign_out_button')));
    await tester.pumpAndSettle();

    expect(find.text('Welcome to AutoMail'), findsOneWidget);
    expect(repo.registeredDeviceCount, 0);
  });

  testWidgets('wide layouts use a NavigationRail and keep the FAB on home',
      (WidgetTester tester) async {
    final WidgetHarness harness = WidgetHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester, size: const Size(1300, 900));

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byKey(const Key('shell_compose_fab')), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Schedule'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Scheduled emails'), findsOneWidget);
    expect(find.byKey(const Key('shell_compose_fab')), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Home'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Overview'), findsOneWidget);
    expect(find.byKey(const Key('shell_compose_fab')), findsOneWidget);
  });

  testWidgets('compact layouts use a NavigationBar and the compose FAB',
      (WidgetTester tester) async {
    final WidgetHarness harness = WidgetHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester, size: const Size(800, 1200));

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byKey(const Key('shell_compose_fab')), findsOneWidget);

    await tester.tap(find.byKey(const Key('shell_compose_fab')));
    await tester.pumpAndSettle();
    expect(find.text('New message'), findsOneWidget);
    expect(find.byKey(const Key('shell_compose_fab')), findsNothing);
  });
}
