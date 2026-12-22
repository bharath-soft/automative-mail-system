import 'package:automated_mail_system/app/app_services.dart';
import 'package:automated_mail_system/models/activity_models.dart';
import 'package:automated_mail_system/models/notification_models.dart';
import 'package:automated_mail_system/repositories/notification_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/recording_push_messaging.dart';
import 'support/widget_harness.dart';

AppNotification _notification({
  required String id,
  required String title,
  required String body,
  required String type,
  String? route,
  bool isRead = false,
}) {
  return AppNotification(
    id: id,
    userId: 'local-user',
    title: title,
    body: body,
    type: type,
    isRead: isRead,
    actionRoute: route,
    createdAt: DateTime.now(),
  );
}

Finder _switchIn(Key key) {
  return find.descendant(of: find.byKey(key), matching: find.byType(Switch));
}

void main() {
  testWidgets('Notifications centre marks read, deep-links and marks all read',
      (WidgetTester tester) async {
    final WidgetHarness harness = WidgetHarness();
    addTearDown(harness.dispose);
    final InMemoryNotificationRepository repo =
        harness.services.notifications as InMemoryNotificationRepository;
    repo.addNotification(
      _notification(
        id: 'n-mail',
        title: 'New email from Priya',
        body: 'Project review meeting',
        type: 'new_email',
        route: '/message/demo-1',
      ),
    );
    repo.addNotification(
      _notification(
        id: 'n-schedule',
        title: 'Scheduled email sent',
        body: 'Quarterly report delivered',
        type: 'scheduled_email',
        route: '/schedule',
      ),
    );
    repo.addNotification(
      _notification(
        id: 'n-fail',
        title: 'Rule delivery failed',
        body: 'Could not apply the label',
        type: 'automation_failed',
      ),
    );

    await harness.pump(tester);

    // Welcome + three added notifications = four unread on the shell bell.
    final Finder bell = find.byKey(const Key('notifications_button'));
    expect(
      find.descendant(of: bell, matching: find.text('4')),
      findsOneWidget,
    );

    await tester.tap(bell);
    await tester.pumpAndSettle();

    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Inbox alerts'), findsOneWidget);
    expect(find.text('4 unread notifications'), findsOneWidget);
    expect(find.text('New email from Priya'), findsOneWidget);
    expect(find.text('Scheduled email sent'), findsOneWidget);
    expect(find.text('Rule delivery failed'), findsOneWidget);
    expect(find.text('Automation failed'), findsOneWidget);
    expect(find.text('New email'), findsWidgets);
    expect(find.text('Scheduled email'), findsWidgets);
    expect(
      find.byKey(const ValueKey<String>('notification_unread_dot_n-fail')),
      findsOneWidget,
    );

    // A notification without a route is marked read in place.
    await tapVisible(
      tester,
      find.byKey(const ValueKey<String>('notification-n-fail')),
    );
    expect(find.text('3 unread notifications'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('notification_unread_dot_n-fail')),
      findsNothing,
    );

    // A message notification marks read and pushes the message detail screen.
    await tapVisible(
      tester,
      find.byKey(const ValueKey<String>('notification-n-mail')),
    );
    expect(find.text('Project review meeting'), findsOneWidget);
    expect(find.textContaining('Can we meet tomorrow'), findsOneWidget);
    expect(find.text('Inbox alerts'), findsNothing);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Inbox alerts'), findsOneWidget);
    expect(find.text('2 unread notifications'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('notification_unread_dot_n-mail')),
      findsNothing,
    );

    // Mark all read clears every remaining unread dot and disables the action.
    await tester.tap(find.byKey(const Key('notifications_mark_all_read')));
    await tester.pumpAndSettle();
    expect(find.text('You are all caught up'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('notification_unread_dot_n-schedule')),
      findsNothing,
    );
    final TextButton markAll = tester.widget<TextButton>(
      find.byKey(const Key('notifications_mark_all_read')),
    );
    expect(markAll.onPressed, isNull);
    final List<AppNotification> stored = await repo.fetchRecent();
    expect(stored.every((AppNotification n) => n.isRead), isTrue);

    // A non-message notification navigates to its top-level route.
    await tapVisible(
      tester,
      find.byKey(const ValueKey<String>('notification-n-schedule')),
    );
    expect(find.text('No scheduled emails'), findsOneWidget);
    expect(find.text('Inbox alerts'), findsNothing);
  });

  testWidgets('Settings persists quiet hours, UTC offset and push registration',
      (WidgetTester tester) async {
    final RecordingPushMessaging push = RecordingPushMessaging()
      ..requestedToken = 'settings-push-token';
    final AppServices services = AppServices.inMemory(pushMessaging: push);
    final WidgetHarness harness = WidgetHarness(services: services);
    addTearDown(harness.dispose);
    final InMemoryNotificationRepository notifications =
        services.notifications as InMemoryNotificationRepository;
    await harness.pump(tester);

    await tester.tap(navDestination('More'));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byKey(const Key('more_settings_tile')));

    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Quiet hours'), findsOneWidget);
    expect(find.byKey(const Key('pref_quiet_start')), findsNothing);
    expect(find.byKey(const Key('pref_quiet_end')), findsNothing);

    // Category toggles persist through the preferences controller.
    await tapVisible(tester, _switchIn(const Key('pref_new_email')));
    NotificationPreferences prefs =
        await services.notificationPreferences.fetch();
    expect(prefs.newEmail, isFalse);
    expect(prefs.scheduledEmail, isTrue);

    // Quiet hours default to 22:00–07:00 and the device timezone offset.
    await tapVisible(tester, _switchIn(const Key('pref_quiet_hours')));
    expect(find.byKey(const Key('pref_quiet_start')), findsOneWidget);
    expect(find.byKey(const Key('pref_quiet_end')), findsOneWidget);
    expect(find.text('Start 10:00 PM'), findsOneWidget);
    expect(find.text('End 7:00 AM'), findsOneWidget);
    expect(find.byKey(const Key('pref_utc_offset')), findsOneWidget);
    prefs = await services.notificationPreferences.fetch();
    expect(prefs.quietHoursStart, '22:00:00');
    expect(prefs.quietHoursEnd, '07:00:00');
    expect(prefs.utcOffsetMinutes, DateTime.now().timeZoneOffset.inMinutes);
    expect(prefs.hasQuietHours, isTrue);
    final String localOffsetText =
        _formatOffset(prefs.utcOffsetMinutes);
    expect(find.text(localOffsetText), findsOneWidget);

    // Changing the UTC offset updates the saved schedule timezone.
    await tapVisible(tester, find.byKey(const Key('pref_utc_offset')));
    expect(find.text('UTC+06:00'), findsWidgets);
    await tester.tap(find.text('UTC+06:00').last);
    await tester.pumpAndSettle();
    prefs = await services.notificationPreferences.fetch();
    expect(prefs.utcOffsetMinutes, 360);
    expect(find.textContaining('(UTC+06:00)'), findsOneWidget);

    // Enabling push requests a token for this user gesture and registers it.
    await tapVisible(tester, _switchIn(const Key('pref_push')));
    expect(push.requestTokenCalls, 1);
    expect(notifications.registeredDeviceCount, 1);
    prefs = await services.notificationPreferences.fetch();
    expect(prefs.pushEnabled, isTrue);

    // Turning quiet hours off clears the window but keeps the offset.
    await tapVisible(tester, _switchIn(const Key('pref_quiet_hours')));
    expect(find.byKey(const Key('pref_quiet_start')), findsNothing);
    expect(find.byKey(const Key('pref_quiet_end')), findsNothing);
    prefs = await services.notificationPreferences.fetch();
    expect(prefs.quietHoursStart, isNull);
    expect(prefs.quietHoursEnd, isNull);
    expect(prefs.hasQuietHours, isFalse);
    expect(prefs.utcOffsetMinutes, 360);
  });
}

String _formatOffset(int minutes) {
  final String sign = minutes >= 0 ? '+' : '-';
  final int absolute = minutes.abs();
  final String hours = (absolute ~/ 60).toString().padLeft(2, '0');
  final String mins = (absolute % 60).toString().padLeft(2, '0');
  return 'UTC$sign$hours:$mins';
}
