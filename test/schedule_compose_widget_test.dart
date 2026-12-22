import 'package:automated_mail_system/models/mail_models.dart';
import 'package:automated_mail_system/models/scheduled_email.dart';
import 'package:automated_mail_system/repositories/schedule_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/widget_harness.dart';

ScheduledEmailDraft _draft({
  required String subject,
  DateTime? scheduledAt,
}) {
  return ScheduledEmailDraft(
    recipientEmail: 'client@example.com',
    cc: 'copy@example.com',
    subject: subject,
    body: 'Hello from AutoMail',
    attachments: const <Map<String, dynamic>>[],
    scheduledAt: scheduledAt ?? DateTime.now().add(const Duration(hours: 3)),
    timezone: 'Asia/Kolkata',
  );
}

void main() {
  testWidgets('Schedule shows retry metadata and supports edit, cancel, retry',
      (WidgetTester tester) async {
    final WidgetHarness harness = WidgetHarness();
    addTearDown(harness.dispose);
    final InMemoryScheduleRepository repo =
        harness.services.schedule as InMemoryScheduleRepository;
    final ScheduledEmail pending =
        await repo.create(_draft(subject: 'Quarterly report'));
    final ScheduledEmail failed = await repo.create(
      _draft(
        subject: 'Failed invoice',
        scheduledAt: DateTime.now().add(const Duration(hours: 1)),
      ),
    );
    repo.simulateAttempt(
      failed.id,
      status: ScheduledEmailStatus.failed,
      errorMessage: 'Gmail quota exceeded',
    );

    await harness.pump(tester);
    await tester.tap(navDestination('Schedule'));
    await tester.pumpAndSettle();

    expect(find.text('Scheduled emails'), findsOneWidget);
    expect(find.text('Quarterly report'), findsOneWidget);
    expect(find.text('Failed invoice'), findsOneWidget);
    expect(find.text('Gmail quota exceeded'), findsOneWidget);
    expect(find.text('1 pending • 1 failed • 2 total'), findsOneWidget);
    expect(find.text('Failed'), findsOneWidget);
    expect(find.text('1 attempt'), findsOneWidget);

    // Edit the pending email from the full-screen root-navigator dialog.
    await tapVisible(
      tester,
      find.byKey(ValueKey<String>('edit-scheduled-${pending.id}')),
    );
    expect(find.text('Edit scheduled email'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('schedule_edit_subject_field')),
      'Updated quarterly report',
    );
    await tester.enterText(
      find.byKey(const Key('schedule_edit_cc_field')),
      'finance@example.com',
    );
    await tapVisible(
      tester,
      find.byKey(const Key('schedule_edit_save_button')),
    );

    expect(find.text('Updated quarterly report'), findsOneWidget);
    expect(find.text('Scheduled email updated'), findsOneWidget);
    expect(find.textContaining('Cc finance@example.com'), findsOneWidget);
    ScheduledEmail stored = (await repo.fetchAll())
        .firstWhere((ScheduledEmail e) => e.id == pending.id);
    expect(stored.subject, 'Updated quarterly report');
    expect(stored.cc, 'finance@example.com');
    expect(stored.status, ScheduledEmailStatus.scheduled);

    // Cancel the pending email after confirming the dialog.
    await tapVisible(
      tester,
      find.byKey(ValueKey<String>('cancel-scheduled-${pending.id}')),
    );
    expect(find.text('Cancel scheduled email?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm_dialog_button')));
    await tester.pumpAndSettle();

    stored = (await repo.fetchAll())
        .firstWhere((ScheduledEmail e) => e.id == pending.id);
    expect(stored.status, ScheduledEmailStatus.cancelled);
    expect(find.text('Scheduled email cancelled'), findsOneWidget);
    expect(find.text('Cancelled'), findsOneWidget);
    expect(
      find.byKey(ValueKey<String>('edit-scheduled-${pending.id}')),
      findsNothing,
    );

    // Retry the failed email; it returns to the queue with fresh attempts.
    await tapVisible(
      tester,
      find.byKey(ValueKey<String>('retry-scheduled-${failed.id}')),
    );
    expect(find.text('Retry scheduled email?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('confirm_dialog_button')));
    await tester.pumpAndSettle();

    expect(find.text('Email queued for retry'), findsOneWidget);
    final ScheduledEmail retried = (await repo.fetchAll())
        .firstWhere((ScheduledEmail e) => e.id == failed.id);
    expect(retried.status, ScheduledEmailStatus.scheduled);
    expect(retried.attempts, 0);
    expect(retried.errorMessage, isNull);

    // A cancelled email can also be retried back into the queue.
    stored = (await repo.fetchAll())
        .firstWhere((ScheduledEmail e) => e.id == pending.id);
    await tapVisible(
      tester,
      find.byKey(ValueKey<String>('retry-scheduled-${pending.id}')),
    );
    await tester.tap(find.byKey(const Key('confirm_dialog_button')));
    await tester.pumpAndSettle();
    stored = (await repo.fetchAll())
        .firstWhere((ScheduledEmail e) => e.id == pending.id);
    expect(stored.status, ScheduledEmailStatus.scheduled);
    expect(stored.attempts, 0);
    expect(retried.id, failed.id);
  });

  testWidgets('Compose validates, schedules and sends mail from the UI',
      (WidgetTester tester) async {
    final WidgetHarness harness = WidgetHarness();
    addTearDown(harness.dispose);
    await harness.pump(tester);

    await tester.tap(navDestination('Compose'));
    await tester.pumpAndSettle();
    expect(find.text('Sending as anita.sharma@example.com'), findsOneWidget);

    // Empty form is rejected with user-safe validation feedback.
    await tapVisible(tester, find.byKey(const Key('compose_send_button')));
    expect(find.textContaining('at least one recipient'), findsWidgets);

    // Fill the form and queue it through the schedule pickers.
    await tester.enterText(
      find.byKey(const Key('compose_to_field')),
      'client@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('compose_subject_field')),
      'Scheduled follow-up',
    );
    await tester.enterText(
      find.byKey(const Key('compose_body_field')),
      'This message is queued for later delivery.',
    );
    await tester.pump();

    await tapVisible(tester, find.byKey(const Key('compose_schedule_button')));
    expect(find.text('Select delivery date'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.text('Select delivery time'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Email queued for'), findsOneWidget);
    final InMemoryScheduleRepository schedule =
        harness.services.schedule as InMemoryScheduleRepository;
    final List<ScheduledEmail> queued = await schedule.fetchAll();
    expect(queued, hasLength(1));
    expect(queued.single.subject, 'Scheduled follow-up');
    expect(queued.single.recipientEmail, 'client@example.com');
    expect(
      queued.single.scheduledAt.isAfter(DateTime.now()),
      isTrue,
    );

    // After scheduling the composer is reset; write and send another message.
    await tester.enterText(
      find.byKey(const Key('compose_to_field')),
      'friend@example.com',
    );
    await tester.enterText(
      find.byKey(const Key('compose_subject_field')),
      'Sent from UI',
    );
    await tester.enterText(
      find.byKey(const Key('compose_body_field')),
      'Sent immediately through the in-memory Gmail repository.',
    );
    await tester.pump();
    await tapVisible(tester, find.byKey(const Key('compose_send_button')));

    expect(find.text('Email sent via Gmail'), findsOneWidget);
    final MailPage sent = await harness.services.gmail.listMessages(
      folder: MailFolder.sent,
    );
    expect(
      sent.messages.any((EmailMessage m) => m.subject == 'Sent from UI'),
      isTrue,
    );
  });
}
