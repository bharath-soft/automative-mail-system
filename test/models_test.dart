import 'package:automated_mail_system/core/errors/app_exception.dart';
import 'package:automated_mail_system/models/activity_models.dart';
import 'package:automated_mail_system/models/automation_models.dart';
import 'package:automated_mail_system/models/mail_models.dart';
import 'package:automated_mail_system/models/notification_models.dart';
import 'package:automated_mail_system/models/scheduled_email.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AppNotification', () {
    test('parses backend rows with defaults', () {
      final AppNotification notification = AppNotification.fromMap(
        <String, dynamic>{
          'id': 'n-1',
          'user_id': 'u-1',
          'title': 'New email',
          'body': 'From Priya',
          'type': 'new_email',
          'is_read': false,
          'action_route': '/message/msg-1',
          'metadata': <String, dynamic>{'messageId': 'msg-1'},
          'created_at': '2026-12-19T10:00:00Z',
          'read_at': null,
        },
      );
      expect(notification.id, 'n-1');
      expect(notification.userId, 'u-1');
      expect(notification.title, 'New email');
      expect(notification.body, 'From Priya');
      expect(notification.type, 'new_email');
      expect(notification.isRead, isFalse);
      expect(notification.hasRoute, isTrue);
      expect(notification.actionRoute, '/message/msg-1');
      expect(notification.metadata['messageId'], 'msg-1');
      expect(notification.createdAt.toUtc(), DateTime.utc(2026, 12, 19, 10));
      expect(notification.readAt, isNull);
      expect(notification.categoryLabel, 'New email');
    });

    test('applies safe defaults and parses read timestamps', () {
      final AppNotification notification = AppNotification.fromMap(
        <String, dynamic>{
          'id': 'n-2',
          'user_id': 'u-1',
          'created_at': '2026-12-19T10:00:00Z',
          'is_read': true,
          'read_at': '2026-12-19T10:05:00Z',
        },
      );
      expect(notification.title, '');
      expect(notification.type, 'system');
      expect(notification.categoryLabel, 'AutoMail');
      expect(notification.hasRoute, isFalse);
      expect(notification.metadata, isEmpty);
      expect(notification.isRead, isTrue);
      expect(notification.readAt!.toUtc(), DateTime.utc(2026, 12, 19, 10, 5));
    });

    test('maps every notification type to a friendly category label', () {
      AppNotification withType(String type) => AppNotification(
            id: 'n',
            userId: 'u',
            title: 't',
            body: 'b',
            type: type,
            isRead: false,
            createdAt: DateTime(2026),
          );
      expect(withType('new_email').categoryLabel, 'New email');
      expect(withType('scheduled_email').categoryLabel, 'Scheduled email');
      expect(withType('automation_activity').categoryLabel, 'Automation');
      expect(withType('automation_failed').categoryLabel, 'Automation failed');
      expect(withType('reminder').categoryLabel, 'Reminder');
      expect(withType('unknown').categoryLabel, 'AutoMail');

      // Blank or non-absolute action routes are treated as missing.
      final AppNotification blankRoute = AppNotification.fromMap(
        <String, dynamic>{
          'id': 'n-3',
          'user_id': 'u',
          'created_at': '2026-12-19T10:00:00Z',
          'action_route': '   ',
        },
      );
      expect(blankRoute.hasRoute, isFalse);
    });
  });

  group('NotificationPreferences', () {
    test('fromMap uses notification defaults when columns are missing', () {
      final NotificationPreferences prefs =
          NotificationPreferences.fromMap(<String, dynamic>{
        'user_id': 'u-1',
      });
      expect(prefs.userId, 'u-1');
      expect(prefs.newEmail, isTrue);
      expect(prefs.scheduledEmail, isTrue);
      expect(prefs.automationActivity, isTrue);
      expect(prefs.pushEnabled, isFalse);
      expect(prefs.quietHoursStart, isNull);
      expect(prefs.quietHoursEnd, isNull);
      expect(prefs.utcOffsetMinutes, 0);
      expect(prefs.hasQuietHours, isFalse);
    });

    test('fromMap reads quiet hours, UTC offset and disabled categories', () {
      final NotificationPreferences prefs =
          NotificationPreferences.fromMap(<String, dynamic>{
        'user_id': 'u-1',
        'new_email': false,
        'scheduled_email': false,
        'automation_activity': false,
        'push_enabled': true,
        'quiet_hours_start': '22:00:00',
        'quiet_hours_end': '07:00:00',
        'utc_offset_minutes': 330,
      });
      expect(prefs.newEmail, isFalse);
      expect(prefs.scheduledEmail, isFalse);
      expect(prefs.automationActivity, isFalse);
      expect(prefs.pushEnabled, isTrue);
      expect(prefs.quietHoursStart, '22:00:00');
      expect(prefs.quietHoursEnd, '07:00:00');
      expect(prefs.utcOffsetMinutes, 330);
      expect(prefs.hasQuietHours, isTrue);

      final NotificationPreferences stringOffset =
          NotificationPreferences.fromMap(<String, dynamic>{
        'user_id': 'u-1',
        'utc_offset_minutes': '-300',
      });
      expect(stringOffset.utcOffsetMinutes, -300);
    });

    test('copyWith updates fields and distinguishes null from unchanged', () {
      const NotificationPreferences base = NotificationPreferences(
        userId: 'u-1',
        newEmail: true,
        scheduledEmail: true,
        automationActivity: true,
        pushEnabled: false,
        quietHoursStart: '22:00:00',
        quietHoursEnd: '07:00:00',
        utcOffsetMinutes: 60,
      );
      final NotificationPreferences updated = base.copyWith(
        newEmail: false,
        pushEnabled: true,
        utcOffsetMinutes: 120,
      );
      expect(updated.newEmail, isFalse);
      expect(updated.scheduledEmail, isTrue);
      expect(updated.pushEnabled, isTrue);
      expect(updated.quietHoursStart, '22:00:00');
      expect(updated.quietHoursEnd, '07:00:00');
      expect(updated.utcOffsetMinutes, 120);

      final NotificationPreferences cleared = updated.copyWith(
        quietHoursStart: null,
        quietHoursEnd: null,
      );
      expect(cleared.quietHoursStart, isNull);
      expect(cleared.quietHoursEnd, isNull);
      expect(cleared.hasQuietHours, isFalse);
      expect(cleared.utcOffsetMinutes, 120);
      expect(base.quietHoursStart, '22:00:00');
    });
  });

  group('ScheduledEmail', () {
    Map<String, dynamic> row({
      String status = 'scheduled',
      String? error,
      int attempts = 0,
    }) =>
        <String, dynamic>{
          'id': 's-1',
          'recipient_email': 'client@example.com',
          'cc': 'copy@example.com',
          'bcc': null,
          'subject': 'Quarterly report',
          'body': 'Attached is the report.',
          'attachments': <Map<String, dynamic>>[
            <String, dynamic>{
              'filename': 'report.pdf',
              'mimeType': 'application/pdf',
              'data': 'QUJD',
            },
          ],
          'scheduled_at': '2026-12-20T09:00:00Z',
          'timezone': 'Asia/Kolkata',
          'status': status,
          'gmail_message_id': null,
          'error_message': error,
          'sent_at': null,
          'attempts': attempts,
          'last_attempt_at': '2026-12-20T09:01:00Z',
          'next_attempt_at': '2026-12-20T09:02:00Z',
          'created_at': '2026-12-19T10:00:00Z',
        };

    test('parses scheduling, retry and delivery metadata', () {
      final ScheduledEmail email = ScheduledEmail.fromMap(row(attempts: 2));
      expect(email.id, 's-1');
      expect(email.recipientEmail, 'client@example.com');
      expect(email.cc, 'copy@example.com');
      expect(email.bcc, isNull);
      expect(email.attachments, hasLength(1));
      expect(email.scheduledAt.toUtc(), DateTime.utc(2026, 12, 20, 9));
      expect(email.timezone, 'Asia/Kolkata');
      expect(email.status, ScheduledEmailStatus.scheduled);
      expect(email.attempts, 2);
      expect(email.lastAttemptAt!.toUtc(), DateTime.utc(2026, 12, 20, 9, 1));
      expect(email.nextAttemptAt!.toUtc(), DateTime.utc(2026, 12, 20, 9, 2));
      expect(email.sentAt, isNull);
    });

    test('unknown status falls back to scheduled', () {
      final ScheduledEmail email = ScheduledEmail.fromMap(row(status: 'bogus'));
      expect(email.status, ScheduledEmailStatus.scheduled);
      expect(ScheduledEmailStatusX.fromValue(null), ScheduledEmailStatus.scheduled);
      expect(ScheduledEmailStatusX.fromValue('failed'), ScheduledEmailStatus.failed);
    });

    test('action flags follow the delivery status', () {
      final ScheduledEmail pending = ScheduledEmail.fromMap(row());
      expect(pending.isPending, isTrue);
      expect(pending.canEdit, isTrue);
      expect(pending.canCancel, isTrue);
      expect(pending.canRetry, isFalse);
      expect(pending.canDelete, isFalse);

      final ScheduledEmail failed =
          ScheduledEmail.fromMap(row(status: 'failed', error: 'Mailbox busy'));
      expect(failed.isPending, isFalse);
      expect(failed.canEdit, isFalse);
      expect(failed.canCancel, isFalse);
      expect(failed.canRetry, isTrue);
      expect(failed.canDelete, isTrue);
      expect(failed.errorMessage, 'Mailbox busy');

      final ScheduledEmail cancelled =
          ScheduledEmail.fromMap(row(status: 'cancelled'));
      expect(cancelled.canRetry, isTrue);
      expect(cancelled.canDelete, isTrue);

      final ScheduledEmail sent = ScheduledEmail.fromMap(<String, dynamic>{
        ...row(status: 'sent'),
        'sent_at': '2026-12-20T09:00:30Z',
        'gmail_message_id': 'gmail-1',
      });
      expect(sent.status, ScheduledEmailStatus.sent);
      expect(sent.canRetry, isFalse);
      expect(sent.canDelete, isTrue);
      expect(sent.gmailMessageId, 'gmail-1');
      expect(sent.sentAt!.toUtc(), DateTime.utc(2026, 12, 20, 9, 0, 30));

      final ScheduledEmail sending =
          ScheduledEmail.fromMap(row(status: 'sending'));
      expect(sending.canDelete, isFalse);
      expect(ScheduledEmailStatus.sending.label, 'Sending');
      expect(ScheduledEmailStatus.failed.label, 'Failed');
    });

    test('ScheduledEmailDraft.fromScheduled keeps attachments and identity',
        () {
      final ScheduledEmail item = ScheduledEmail.fromMap(row());
      final DateTime moved = DateTime.utc(2026, 12, 21, 8, 30);
      final ScheduledEmailDraft draft = ScheduledEmailDraft.fromScheduled(
        item,
        subject: 'Moved report',
        scheduledAt: moved,
      );
      expect(draft.recipientEmail, item.recipientEmail);
      expect(draft.cc, item.cc);
      expect(draft.bcc, item.bcc);
      expect(draft.subject, 'Moved report');
      expect(draft.body, item.body);
      expect(draft.attachments, same(item.attachments));
      expect(draft.scheduledAt, moved);
      expect(draft.timezone, item.timezone);
    });
  });

  group('Automation models', () {
    test('describeAutomationConditions covers every engine condition key', () {
      expect(describeAutomationConditions(const <String, dynamic>{}),
          'Matches all incoming mail');
      expect(
        describeAutomationConditions(
          const <String, dynamic>{},
          noneLabel: 'Replies to any sender',
        ),
        'Replies to any sender',
      );
      expect(
        describeAutomationConditions(<String, dynamic>{
          'from_contains': 'billing@',
          'senders': <String>['alerts@shop.example', ' invoices@shop.example '],
          'subject_contains': 'invoice',
          'subject_keywords': 'overdue, due; final',
          'message_keywords': <String>['payment', 'receipt'],
          'labels': 'INBOX,CATEGORY_UPDATES',
          'exclude_labels': <String>['SPAM', 'TRASH'],
          'has_attachment': true,
        }),
        'From contains "billing@" • '
        'Senders: alerts@shop.example, invoices@shop.example • '
        'Subject contains "invoice" • '
        'Subject keywords: overdue, due, final • '
        'Message keywords: payment, receipt • '
        'Labels: INBOX, CATEGORY_UPDATES • '
        'Exclude labels: SPAM, TRASH • '
        'Has attachment',
      );
      expect(
        describeAutomationConditions(
          const <String, dynamic>{'has_attachment': false},
        ),
        'No attachment',
      );
      // Strings and lists ignore blank entries.
      expect(
        describeAutomationConditions(<String, dynamic>{
          'senders': <String>[' ', 'a@b.c'],
          'labels': ' , ',
        }),
        'Senders: a@b.c',
      );
    });

    test('describeAutomationActions prefers add_label and summarises all', () {
      expect(describeAutomationActions(const <String, dynamic>{}),
          'No actions configured');
      expect(
        describeAutomationActions(<String, dynamic>{
          'label': 'Legacy',
          'mark_read': true,
          'star': true,
          'archive': true,
          'category': 'promotions',
        }),
        'Apply label "Legacy" • Categorise as promotions • '
        'Mark as read • Star message • Archive from inbox',
      );
      expect(
        describeAutomationActions(<String, dynamic>{
          'add_label': 'Invoices',
          'label': 'Legacy',
          'mark_read': false,
          'star': false,
        }),
        'Apply label "Invoices"',
      );
    });

    test('AutomationRule and AutoReplyTemplate parse rows and summaries', () {
      final AutomationRule rule = AutomationRule.fromMap(<String, dynamic>{
        'id': 'rule-1',
        'name': 'Invoice filing',
        'is_enabled': true,
        'conditions': <String, dynamic>{
          'from_contains': 'billing@',
          'has_attachment': true,
        },
        'actions': <String, dynamic>{
          'add_label': 'Invoices',
          'mark_read': true,
        },
        'match_count': 4,
        'last_matched_at': '2026-12-19T09:30:00Z',
        'created_at': '2026-12-18T10:00:00Z',
        'updated_at': '2026-12-19T09:30:00Z',
      });
      expect(rule.id, 'rule-1');
      expect(rule.isEnabled, isTrue);
      expect(rule.matchCount, 4);
      expect(rule.conditionSummary, 'From contains "billing@" • Has attachment');
      expect(rule.actionSummary, 'Apply label "Invoices" • Mark as read');
      expect(rule.lastMatchedAt!.toUtc(), DateTime.utc(2026, 12, 19, 9, 30));

      final AutoReplyTemplate template = AutoReplyTemplate.fromMap(
        <String, dynamic>{
          'id': 'tpl-1',
          'name': 'Out of office',
          'subject': 'Away',
          'body': 'Back soon',
          'is_active': true,
          'start_at': '2026-12-20T00:00:00Z',
          'end_at': '2026-12-31T23:59:00Z',
          'conditions': <String, dynamic>{
            'senders': <String>['clients@', 'customers@'],
          },
          'created_at': '2026-12-19T10:00:00Z',
          'updated_at': '2026-12-19T10:00:00Z',
        },
      );
      expect(template.isActive, isTrue);
      expect(template.startAt!.toUtc(), DateTime.utc(2026, 12, 20));
      expect(template.endAt!.toUtc(), DateTime.utc(2026, 12, 31, 23, 59));
      expect(template.conditionSummary,
          'Senders: clients@, customers@');

      final AutoReplyTemplate anySender = AutoReplyTemplate.fromMap(
        <String, dynamic>{
          'id': 'tpl-2',
          'name': 'Any',
          'subject': '',
          'body': 'Hi',
          'is_active': false,
          'conditions': <String, dynamic>{},
          'created_at': '2026-12-19T10:00:00Z',
          'updated_at': '2026-12-19T10:00:00Z',
        },
      );
      expect(anySender.conditionSummary, 'Replies to any sender');
    });

    test('AutoReplyHistoryEntry exposes statuses, attempts and reply id', () {
      AutoReplyHistoryEntry entry(Map<String, dynamic> overrides) =>
          AutoReplyHistoryEntry.fromMap(<String, dynamic>{
            'id': 'h-1',
            'sender_email': 'client@example.com',
            'replied_at': '2026-12-19T10:00:00Z',
            ...overrides,
          });

      final AutoReplyHistoryEntry sent = entry(<String, dynamic>{
        'status': 'sent',
        'attempts': 2,
        'reply_message_id': 'gmail-reply-1',
        'subject': 'Invoice',
      });
      expect(sent.statusLabel, 'Sent');
      expect(sent.succeeded, isTrue);
      expect(sent.failed, isFalse);
      expect(sent.inFlight, isFalse);
      expect(sent.attempts, 2);
      expect(sent.replyMessageId, 'gmail-reply-1');

      expect(entry(<String, dynamic>{'status': 'failed'}).failed, isTrue);
      expect(entry(<String, dynamic>{'status': 'failed'}).statusLabel, 'Failed');
      expect(entry(<String, dynamic>{'status': 'sending'}).inFlight, isTrue);
      expect(entry(<String, dynamic>{'status': 'sending'}).statusLabel, 'Sending');
      expect(entry(<String, dynamic>{'status': 'skipped'}).statusLabel, 'Skipped');
      expect(entry(<String, dynamic>{}).statusLabel, 'Sent');
      expect(entry(<String, dynamic>{}).attempts, 1);
    });

    test('AutomationRuleRun parses and summarizes applied actions', () {
      final AutomationRuleRun run = AutomationRuleRun.fromMap(<String, dynamic>{
        'id': 'run-1',
        'rule_id': 'rule-1',
        'rule_name': 'Invoice filing',
        'gmail_message_id': 'gmail-1',
        'thread_id': 'thread-1',
        'sender_email': 'billing@shop.example',
        'subject': 'Invoice 42',
        'actions_applied': <Map<String, dynamic>>[
          <String, dynamic>{
            'action': 'add_label',
            'label': 'Invoices',
            'label_id': 'Label_1',
            'status': 'succeeded',
          },
          <String, dynamic>{
            'action': 'categorize',
            'category': 'updates',
            'status': 'succeeded',
          },
          <String, dynamic>{'action': 'mark_read', 'status': 'succeeded'},
          <String, dynamic>{'action': 'star', 'status': 'failed'},
          <String, dynamic>{'action': 'archive', 'status': 'succeeded'},
          <String, dynamic>{
            'action': 'error',
            'status': 'failed',
            'message': 'Rate limited',
          },
        ],
        'status': 'partial',
        'executed_at': '2026-12-19T10:00:00Z',
      });
      expect(run.id, 'run-1');
      expect(run.ruleName, 'Invoice filing');
      expect(run.senderEmail, 'billing@shop.example');
      expect(run.subject, 'Invoice 42');
      expect(run.status, 'partial');
      expect(run.statusLabel, 'Partial');
      expect(run.succeeded, isFalse);
      expect(run.actionsApplied, hasLength(6));
      expect(
        run.actionsSummary,
        'Label "Invoices" • Categorise as updates • Mark as read • '
        'Star message (failed) • Archive from inbox • Error: Rate limited',
      );

      final AutomationRuleRun fallback = AutomationRuleRun.fromMap(
        <String, dynamic>{
          'id': 'run-2',
          'actions_applied': <Map<String, dynamic>>[
            <String, dynamic>{'action': 'add_label', 'status': 'succeeded'},
            <String, dynamic>{'action': 'custom_action'},
          ],
          'executed_at': '2026-12-19T10:00:00Z',
        },
      );
      expect(fallback.status, 'succeeded');
      expect(fallback.succeeded, isTrue);
      expect(fallback.statusLabel, 'Succeeded');
      expect(fallback.ruleName, '');
      expect(fallback.actionsSummary, 'Apply label • custom_action');

      final AutomationRuleRun failedRun = AutomationRuleRun.fromMap(
        <String, dynamic>{
          'id': 'run-3',
          'status': 'failed',
          'actions_applied': <Map<String, dynamic>>[],
          'error_message': 'Gmail unavailable',
          'executed_at': '2026-12-19T10:00:00Z',
        },
      );
      expect(failedRun.statusLabel, 'Failed');
      expect(failedRun.actionsSummary, 'No actions recorded');
      expect(failedRun.errorMessage, 'Gmail unavailable');
    });

    test('AutomationState copyWith preserves untouched collections', () {
      const AutomationState base = AutomationState(
        templates: <AutoReplyTemplate>[],
        rules: <AutomationRule>[],
        history: <AutoReplyHistoryEntry>[],
      );
      expect(base.primaryTemplate, isNull);
      expect(base.ruleRuns, isEmpty);
      final AutomationRuleRun run = AutomationRuleRun(
        id: 'run-1',
        ruleName: 'Rule',
        gmailMessageId: 'm',
        actionsApplied: const <Map<String, dynamic>>[],
        status: 'succeeded',
        executedAt: DateTime(2026),
      );
      final AutomationState updated = base.copyWith(
        ruleRuns: <AutomationRuleRun>[run],
      );
      expect(updated.ruleRuns, <AutomationRuleRun>[run]);
      expect(updated.templates, isEmpty);
      expect(base.ruleRuns, isEmpty);
    });
  });

  group('MailAddress and GmailApiException helpers', () {
    test('parses quoted and unquoted recipients', () {
      final MailAddress quoted =
          MailAddress.parse('"Priya \\"P\\" Sharma" <priya@example.com>');
      expect(quoted.name, 'Priya "P" Sharma');
      expect(quoted.email, 'priya@example.com');
      expect(quoted.displayName, 'Priya "P" Sharma');
      final MailAddress plain = MailAddress.parse('bob@example.com');
      expect(plain.name, '');
      expect(plain.displayName, 'bob');
      expect(plain.initial, 'B');
      final List<MailAddress> list = MailAddress.parseList(
        'Priya <priya@example.com>, "Doe, Jane" <jane@example.com>; bob@example.com',
      );
      expect(list.map((MailAddress a) => a.email).toList(), <String>[
        'priya@example.com',
        'jane@example.com',
        'bob@example.com',
      ]);
      expect(MailAddress.parseList(null), isEmpty);
    });

    test('GmailApiException factories produce user-safe messages', () {
      final GmailApiException unauthorized = GmailApiException.unauthenticated();
      expect(unauthorized.isUnauthorized, isTrue);
      expect(unauthorized.statusCode, 401);
      expect(unauthorized.message, isNot(contains('token')));
      final GmailApiException network = GmailApiException.network();
      expect(network.kind, GmailErrorKind.network);
      expect(network.isUnauthorized, isFalse);
    });
  });
}
