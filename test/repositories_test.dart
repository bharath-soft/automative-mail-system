import 'package:automated_mail_system/app/app_services.dart';
import 'package:automated_mail_system/models/activity_models.dart';
import 'package:automated_mail_system/models/automation_models.dart';
import 'package:automated_mail_system/models/notification_models.dart';
import 'package:automated_mail_system/models/scheduled_email.dart';
import 'package:automated_mail_system/providers/app_providers.dart';
import 'package:automated_mail_system/providers/notification_controller.dart';
import 'package:automated_mail_system/providers/schedule_controller.dart';
import 'package:automated_mail_system/providers/settings_controllers.dart';
import 'package:automated_mail_system/repositories/automation_repository.dart';
import 'package:automated_mail_system/repositories/notification_repository.dart';
import 'package:automated_mail_system/repositories/schedule_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/recording_push_messaging.dart';

ScheduledEmailDraft _draft({
  String subject = 'Quarterly report',
  DateTime? scheduledAt,
  String to = 'client@example.com',
}) {
  return ScheduledEmailDraft(
    recipientEmail: to,
    cc: 'copy@example.com',
    subject: subject,
    body: 'Hello from AutoMail',
    attachments: const <Map<String, dynamic>>[
      <String, dynamic>{
        'filename': 'report.pdf',
        'mimeType': 'application/pdf',
        'data': 'QUJD',
      },
    ],
    scheduledAt: scheduledAt ?? DateTime.now().add(const Duration(hours: 2)),
    timezone: 'Asia/Kolkata',
  );
}

void main() {
  group('InMemoryScheduleRepository lifecycle', () {
    test('creates, updates and sorts scheduled emails', () async {
      final InMemoryScheduleRepository repo = InMemoryScheduleRepository();
      final ScheduledEmail later = await repo.create(
        _draft(subject: 'Later', scheduledAt: DateTime(2026, 12, 21, 9)),
      );
      final ScheduledEmail _ = await repo.create(
        _draft(subject: 'Sooner', scheduledAt: DateTime(2026, 12, 20, 9)),
      );
      expect(later.status, ScheduledEmailStatus.scheduled);
      expect(later.attachments, hasLength(1));
      expect(later.cc, 'copy@example.com');

      final List<ScheduledEmail> all = await repo.fetchAll();
      expect(all.map((ScheduledEmail e) => e.subject).toList(),
          <String>['Later', 'Sooner']);

      final ScheduledEmail edited = await repo.update(
        later.id,
        ScheduledEmailDraft.fromScheduled(
          later,
          recipientEmail: 'finance@example.com',
          subject: 'Moved report',
          scheduledAt: DateTime(2026, 12, 22, 10, 30),
        ),
      );
      expect(edited.subject, 'Moved report');
      expect(edited.recipientEmail, 'finance@example.com');
      expect(edited.attachments, later.attachments);
      expect(edited.scheduledAt, DateTime(2026, 12, 22, 10, 30));
      expect(
        (await repo.fetchAll()).firstWhere((ScheduledEmail e) => e.id == later.id)
            .subject,
        'Moved report',
      );
    });

    test('simulates retry backoff and gives up after failure', () async {
      final InMemoryScheduleRepository repo = InMemoryScheduleRepository();
      final ScheduledEmail item = await repo.create(_draft());

      final ScheduledEmail retry1 = repo.simulateAttempt(
        item.id,
        status: ScheduledEmailStatus.scheduled,
        retryDelay: const Duration(seconds: 60),
      );
      expect(retry1.attempts, 1);
      expect(retry1.status, ScheduledEmailStatus.scheduled);
      expect(retry1.errorMessage, isNull);
      expect(retry1.nextAttemptAt, isNotNull);
      expect(retry1.lastAttemptAt, isNotNull);
      expect(retry1.canEdit, isTrue);

      final ScheduledEmail retry2 = repo.simulateAttempt(
        item.id,
        status: ScheduledEmailStatus.scheduled,
        retryDelay: const Duration(minutes: 5),
      );
      expect(retry2.attempts, 2);
      expect(
        retry2.nextAttemptAt!.difference(retry2.lastAttemptAt!).inMinutes,
        5,
      );

      final ScheduledEmail failed = repo.simulateAttempt(
        item.id,
        status: ScheduledEmailStatus.failed,
        errorMessage: 'Gmail quota exceeded',
      );
      expect(failed.attempts, 3);
      expect(failed.status, ScheduledEmailStatus.failed);
      expect(failed.errorMessage, 'Gmail quota exceeded');
      expect(failed.nextAttemptAt, isNull);
      expect(failed.canRetry, isTrue);
      expect(failed.canEdit, isFalse);

      final ScheduledEmail retried = await repo.retry(item.id);
      expect(retried.status, ScheduledEmailStatus.scheduled);
      expect(retried.attempts, 0);
      expect(retried.errorMessage, isNull);
      expect(retried.lastAttemptAt, isNull);
      expect(retried.nextAttemptAt, isNull);
      expect(
        retried.scheduledAt.isAfter(DateTime.now().subtract(const Duration(minutes: 1))),
        isTrue,
      );
    });

    test('sent attempt records message id and marks delivery complete',
        () async {
      final InMemoryScheduleRepository repo = InMemoryScheduleRepository();
      final ScheduledEmail item = await repo.create(_draft());
      final ScheduledEmail sent =
          repo.simulateAttempt(item.id, status: ScheduledEmailStatus.sent);
      expect(sent.attempts, 1);
      expect(sent.status, ScheduledEmailStatus.sent);
      expect(sent.sentAt, isNotNull);
      expect(sent.gmailMessageId, isNotNull);
      expect(sent.canDelete, isTrue);
      expect(sent.canEdit, isFalse);
      await expectLater(repo.retry(item.id), throwsException);
    });

    test('cancels, refuses edits and deletes', () async {
      final InMemoryScheduleRepository repo = InMemoryScheduleRepository();
      final ScheduledEmail item = await repo.create(_draft());
      final ScheduledEmail cancelled =
          await repo.updateStatus(item.id, ScheduledEmailStatus.cancelled);
      expect(cancelled.status, ScheduledEmailStatus.cancelled);
      expect(cancelled.canRetry, isTrue);
      await expectLater(
        repo.update(item.id, _draft(subject: 'Nope')),
        throwsException,
      );
      await repo.delete(item.id);
      expect(await repo.fetchAll(), isEmpty);
    });
  });

  group('ScheduleController', () {
    test('edits, cancels, retries and deletes through the provider', () async {
      final AppServices services = AppServices.inMemory();
      final InMemoryScheduleRepository repo =
          services.schedule as InMemoryScheduleRepository;
      final ScheduledEmail created = await repo.create(_draft());
      final ProviderContainer container = ProviderContainer.test(
        overrides: [
          appServicesProvider.overrideWithValue(services),
        ],
      );
      await container.read(scheduleControllerProvider.future);
      final ScheduleController controller =
          container.read(scheduleControllerProvider.notifier);

      final ScheduledEmail pending = (await repo.fetchAll()).single;
      expect(pending.isPending, isTrue);

      final String? editError = await controller.editScheduled(
        pending,
        ScheduledEmailDraft.fromScheduled(pending, subject: 'Edited subject'),
      );
      expect(editError, isNull);
      ScheduledEmail current =
          container.read(scheduleControllerProvider).value!.single;
      expect(current.subject, 'Edited subject');

      expect(await controller.cancel(current), isNull);
      current = container.read(scheduleControllerProvider).value!.single;
      expect(current.status, ScheduledEmailStatus.cancelled);
      expect(await controller.editScheduled(current, _draft()), isNotNull);
      expect(await controller.retry(current), isNull);
      current = container.read(scheduleControllerProvider).value!.single;
      expect(current.status, ScheduledEmailStatus.scheduled);
      expect(await controller.retry(current), contains('Only failed'));
      expect(await controller.delete(current), isNull);
      expect(container.read(scheduleControllerProvider).value, isEmpty);
      expect(created.id, isNotEmpty);
    });
  });

  group('InMemoryNotificationRepository and NotificationController', () {
    AppNotification notification({
      required String id,
      required bool isRead,
      String type = 'new_email',
      String? route,
      DateTime? createdAt,
    }) {
      return AppNotification(
        id: id,
        userId: 'local-user',
        title: 'Title $id',
        body: 'Body $id',
        type: type,
        isRead: isRead,
        actionRoute: route,
        createdAt: createdAt ?? DateTime(2026, 12, 19, 10),
      );
    }

    test('marks notifications read, marks all read and registers tokens',
        () async {
      final InMemoryNotificationRepository repo =
          InMemoryNotificationRepository();
      repo.addNotification(notification(
        id: 'n-2',
        isRead: false,
        createdAt: DateTime(2026, 12, 19, 11),
      ));
      repo.addNotification(notification(
        id: 'n-1',
        isRead: true,
        createdAt: DateTime(2026, 12, 19, 9),
      ));

      final List<AppNotification> recent = await repo.fetchRecent();
      expect(recent.first.id, 'n-2');
      expect(await repo.fetchRecent(limit: 1), hasLength(1));

      await repo.markRead('n-2');
      expect(
        (await repo.fetchRecent())
            .firstWhere((AppNotification n) => n.id == 'n-2')
            .isRead,
        isTrue,
      );
      await repo.markRead('n-2');
      await repo.markRead('missing');

      repo.addNotification(notification(
        id: 'n-3',
        isRead: false,
        createdAt: DateTime(2026, 12, 19, 12),
      ));
      await repo.markAllRead();
      expect(
        (await repo.fetchRecent()).every((AppNotification n) => n.isRead),
        isTrue,
      );

      expect(repo.registeredDeviceCount, 0);
      await repo.registerDeviceToken(
        token: ' fcm-token-1 ',
        platform: 'android',
        deviceLabel: 'Android',
        appVersion: '1.0.0',
      );
      await repo.registerDeviceToken(token: '   ', platform: 'android');
      await repo.registerDeviceToken(token: 'fcm-token-2', platform: 'web');
      expect(repo.registeredDeviceCount, 2);
      await repo.unregisterDeviceToken('fcm-token-1');
      expect(repo.registeredDeviceCount, 1);
    });

    test('NotificationController exposes unread count and mark-read actions',
        () async {
      final AppServices services = AppServices.inMemory();
      final InMemoryNotificationRepository repo =
          services.notifications as InMemoryNotificationRepository;
      repo.addNotification(notification(
        id: 'n-unread',
        isRead: false,
        route: '/message/m-1',
        type: 'new_email',
      ));

      final ProviderContainer container = ProviderContainer.test(
        overrides: [
          appServicesProvider.overrideWithValue(services),
        ],
      );
      await container.read(notificationControllerProvider.future);
      expect(container.read(unreadNotificationCountProvider), 2);

      final NotificationController controller =
          container.read(notificationControllerProvider.notifier);
      final List<AppNotification> items =
          container.read(notificationControllerProvider).value!;
      final AppNotification unread =
          items.firstWhere((AppNotification n) => n.id == 'n-unread');
      expect(await controller.markRead(unread), isNull);
      expect(container.read(unreadNotificationCountProvider), 1);
      expect(await controller.markRead(unread), isNull);

      expect(await controller.markAllRead(), isNull);
      expect(container.read(unreadNotificationCountProvider), 0);
      expect(
        repo.registeredDeviceCount,
        0,
      );
    });
  });

  group('NotificationPreferencesController', () {
    test('persists categories, quiet hours, timezone and push token registration',
        () async {
      final RecordingPushMessaging push = RecordingPushMessaging()
        ..requestedToken = 'fcm-token-abc';
      final AppServices services = AppServices.inMemory(pushMessaging: push);
      final InMemoryNotificationRepository notifications =
          services.notifications as InMemoryNotificationRepository;
      final ProviderContainer container = ProviderContainer.test(
        overrides: [
          appServicesProvider.overrideWithValue(services),
        ],
      );
      await container.read(notificationPreferencesControllerProvider.future);
      final NotificationPreferencesController controller =
          container.read(notificationPreferencesControllerProvider.notifier);

      expect(
        await controller.save(newEmail: false, automationActivity: false),
        isNull,
      );
      NotificationPreferences prefs = container
          .read(notificationPreferencesControllerProvider)
          .value!;
      expect(prefs.newEmail, isFalse);
      expect(prefs.automationActivity, isFalse);
      expect(prefs.scheduledEmail, isTrue);
      expect(prefs.pushEnabled, isFalse);

      expect(await controller.save(quietHoursEnabled: true), isNull);
      prefs = container.read(notificationPreferencesControllerProvider).value!;
      expect(prefs.quietHoursStart, '22:00:00');
      expect(prefs.quietHoursEnd, '07:00:00');
      expect(prefs.hasQuietHours, isTrue);
      expect(prefs.utcOffsetMinutes, DateTime.now().timeZoneOffset.inMinutes);
      expect(push.requestTokenCalls, 0);

      expect(
        await controller.save(
          quietHoursStart: '23:30:00',
          quietHoursEnd: '06:15:00',
        ),
        isNull,
      );
      expect(await controller.save(utcOffsetMinutes: 330), isNull);
      prefs = container.read(notificationPreferencesControllerProvider).value!;
      expect(prefs.quietHoursStart, '23:30:00');
      expect(prefs.quietHoursEnd, '06:15:00');
      expect(prefs.utcOffsetMinutes, 330);

      // Enabling push asks for permission/token and registers the device.
      expect(await controller.save(pushEnabled: true), isNull);
      expect(push.requestTokenCalls, 1);
      expect(notifications.registeredDeviceCount, 1);
      expect(
        container.read(notificationPreferencesControllerProvider).value!.pushEnabled,
        isTrue,
      );

      // Turning quiet hours off clears the window but keeps the timezone.
      expect(await controller.save(quietHoursEnabled: false), isNull);
      prefs = container.read(notificationPreferencesControllerProvider).value!;
      expect(prefs.quietHoursStart, isNull);
      expect(prefs.quietHoursEnd, isNull);
      expect(prefs.hasQuietHours, isFalse);
      expect(prefs.utcOffsetMinutes, 330);
    });

    test('push registration is skipped when permission or Firebase is unavailable',
        () async {
      final RecordingPushMessaging push = RecordingPushMessaging();
      final AppServices services = AppServices.inMemory(pushMessaging: push);
      final InMemoryNotificationRepository notifications =
          services.notifications as InMemoryNotificationRepository;
      final ProviderContainer container = ProviderContainer.test(
        overrides: [
          appServicesProvider.overrideWithValue(services),
        ],
      );
      await container.read(notificationPreferencesControllerProvider.future);
      final NotificationPreferencesController controller =
          container.read(notificationPreferencesControllerProvider.notifier);

      expect(await controller.save(pushEnabled: true), isNull);
      expect(push.requestTokenCalls, 1);
      expect(notifications.registeredDeviceCount, 0);
      expect(
        container.read(notificationPreferencesControllerProvider).value!.pushEnabled,
        isTrue,
      );
    });
  });

  group('InMemoryAutomationRepository', () {
    test('keeps one active template and tracks rules, runs and history',
        () async {
      final InMemoryAutomationRepository repo = InMemoryAutomationRepository();
      AutomationState state = await repo.fetchState();
      expect(state.templates, hasLength(1));
      expect(state.templates.single.isActive, isFalse);

      final AutoReplyTemplate active = await repo.createTemplate(
        const AutoReplyTemplateDraft(
          name: 'Holiday',
          subject: 'Away',
          body: 'Back next week',
          isActive: true,
          conditions: <String, dynamic>{
            'senders': <String>['clients@'],
          },
        ),
      );
      state = await repo.fetchState();
      expect(state.templates.where((AutoReplyTemplate t) => t.isActive),
          hasLength(1));
      expect(state.templates.last.id, active.id);

      final AutoReplyTemplate activated = await repo.updateTemplate(
        state.templates.first.id,
        const AutoReplyTemplateDraft(
          name: 'Out of office',
          subject: 'OOO',
          body: 'Away',
          isActive: true,
        ),
      );
      state = await repo.fetchState();
      expect(activated.isActive, isTrue);
      expect(
        state.templates
            .where((AutoReplyTemplate t) => t.isActive)
            .single
            .id,
        state.templates.first.id,
      );
      expect(
        state.templates.firstWhere((AutoReplyTemplate t) => t.id == active.id).isActive,
        isFalse,
      );

      final AutomationRule rule = await repo.createRule(
        const AutomationRuleDraft(
          name: 'Invoices',
          isEnabled: true,
          conditions: <String, dynamic>{'from_contains': 'billing@'},
          actions: <String, dynamic>{'add_label': 'Invoices', 'mark_read': true},
        ),
      );
      final AutomationRule updated = await repo.updateRule(
        rule.id,
        const AutomationRuleDraft(
          name: 'Invoices v2',
          isEnabled: false,
          conditions: <String, dynamic>{'subject_contains': 'invoice'},
          actions: <String, dynamic>{'star': true},
        ),
      );
      expect(updated.name, 'Invoices v2');
      expect(updated.isEnabled, isFalse);

      final AutomationRuleRun run = AutomationRuleRun(
        id: 'run-1',
        ruleId: rule.id,
        ruleName: 'Invoices',
        gmailMessageId: 'gmail-1',
        senderEmail: 'billing@shop.example',
        subject: 'Invoice 42',
        actionsApplied: const <Map<String, dynamic>>[
          <String, dynamic>{
            'action': 'add_label',
            'label': 'Invoices',
            'status': 'succeeded',
          },
        ],
        status: 'succeeded',
        executedAt: DateTime.now(),
      );
      repo.addRuleRun(run);
      repo.addHistory(
        AutoReplyHistoryEntry(
          id: 'history-1',
          senderEmail: 'client@example.com',
          subject: 'Question',
          repliedAt: DateTime.now(),
          status: 'sent',
          replyMessageId: 'reply-1',
        ),
      );
      state = await repo.fetchState();
      expect(state.rules.single.id, rule.id);
      expect(state.ruleRuns, hasLength(1));
      expect(state.ruleRuns.single.actionsSummary, 'Label "Invoices"');
      expect(state.history, hasLength(1));
      expect(state.history.single.succeeded, isTrue);

      await repo.deleteRule(rule.id);
      await repo.deleteTemplate(active.id);
      state = await repo.fetchState();
      expect(state.rules, isEmpty);
      expect(state.templates.map((AutoReplyTemplate t) => t.id),
          isNot(contains(active.id)));
    });
  });

  group('AppServices.inMemory', () {
    test('wires demo services and Gmail scopes safely', () {
      final RecordingPushMessaging push = RecordingPushMessaging();
      final AppServices services = AppServices.inMemory(pushMessaging: push);
      expect(services.demoMode, isTrue);
      expect(services.autoConnectGmail, isTrue);
      expect(services.gmailScopes, contains('https://www.googleapis.com/auth/gmail.modify'));
      expect(services.gmailScopes, isNot(contains(contains('mail.google.com'))));
      expect(services.pushMessaging, same(push));
      expect(services.gmailSession.hasToken, isFalse);
      services.gmailSession.accessToken = 'temp';
      expect(services.gmailSession.hasToken, isTrue);
      services.gmailSession.clear();
      expect(services.gmailSession.hasToken, isFalse);
    });
  });
}
