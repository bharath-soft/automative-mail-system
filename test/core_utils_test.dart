import 'package:automated_mail_system/core/utils/formatters.dart';
import 'package:automated_mail_system/core/utils/validators.dart';
import 'package:automated_mail_system/services/push_messaging.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Validators', () {
    test('accepts ordinary email addresses and rejects malformed ones', () {
      expect(Validators.isValidEmail('anita.sharma@example.com'), isTrue);
      expect(Validators.isValidEmail('  billing+alerts@sub.example.co.in '), isTrue);
      expect(Validators.isValidEmail('missing-at.example.com'), isFalse);
      expect(Validators.isValidEmail('name@domain'), isFalse);
      expect(Validators.isValidEmail('two@@example.com'), isFalse);
      expect(Validators.isValidEmail('with space@example.com'), isFalse);
      expect(Validators.isValidEmail(''), isFalse);
    });

    test('splits recipient lists on commas and semicolons', () {
      expect(
        Validators.splitEmails(' a@example.com , b@example.com;c@example.com '),
        <String>['a@example.com', 'b@example.com', 'c@example.com'],
      );
      expect(Validators.splitEmails(' , ; '), isEmpty);
      expect(Validators.hasAnyRecipient(' , '), isFalse);
      expect(Validators.hasAnyRecipient('a@example.com'), isTrue);
    });

    test('invalidEmails reports every bad entry', () {
      expect(
        Validators.invalidEmails('good@example.com, bad-address, also@ok.org; nope'),
        <String>['bad-address', 'nope'],
      );
      expect(Validators.invalidEmails('good@example.com'), isEmpty);
    });

    test('compose validates recipients, subject and body', () {
      String? validate({
        String to = 'client@example.com',
        String cc = '',
        String bcc = '',
        String subject = 'Hello',
        String body = 'Body text',
        bool hasAttachments = false,
        bool requireSubject = true,
      }) {
        return Validators.compose(
          to: to,
          cc: cc,
          bcc: bcc,
          subject: subject,
          body: body,
          hasAttachments: hasAttachments,
          requireSubject: requireSubject,
        );
      }

      expect(validate(), isNull);
      expect(validate(to: ''), contains('at least one recipient'));
      expect(validate(to: 'bad'), 'Check the recipient address: bad');
      expect(validate(cc: 'bad'), 'Check the Cc address: bad');
      expect(validate(bcc: 'bad'), 'Check the Bcc address: bad');
      expect(validate(subject: '  '), contains('Add a subject'));
      expect(validate(subject: '  ', requireSubject: false), isNull);
      expect(validate(body: ' '), contains('Write a message'));
      expect(validate(body: ' ', hasAttachments: true), isNull);
    });

    test('sanitizeHeaderValue strips line breaks and trims', () {
      expect(
        Validators.sanitizeHeaderValue('  Hello\r\nBcc: evil@example.com  '),
        'Hello Bcc: evil@example.com',
      );
      expect(Validators.sanitizeHeaderValue('plain'), 'plain');
    });
  });

  group('AppFormatters', () {
    test('mailListTime shows time today, Yesterday and dated formats', () {
      final DateTime now = DateTime(2026, 12, 19, 18, 0);
      expect(
        AppFormatters.mailListTime(DateTime(2026, 12, 19, 9, 5), now: now),
        '9:05 AM',
      );
      expect(
        AppFormatters.mailListTime(DateTime(2026, 12, 18, 23, 59), now: now),
        'Yesterday',
      );
      expect(
        AppFormatters.mailListTime(DateTime(2026, 11, 2, 8, 0), now: now),
        '2 Nov',
      );
      expect(
        AppFormatters.mailListTime(DateTime(2025, 1, 15, 8, 0), now: now),
        '15 Jan 2025',
      );
    });

    test('relativeActivity reports friendly elapsed buckets', () {
      final DateTime now = DateTime(2026, 12, 19, 12, 0);
      expect(AppFormatters.relativeActivity(now, now: now), 'Just now');
      expect(
        AppFormatters.relativeActivity(
          now.subtract(const Duration(seconds: 120)),
          now: now,
        ),
        '2m ago',
      );
      expect(
        AppFormatters.relativeActivity(
          now.subtract(const Duration(hours: 5)),
          now: now,
        ),
        '5h ago',
      );
      expect(
        AppFormatters.relativeActivity(
          now.subtract(const Duration(days: 1, hours: 2)),
          now: now,
        ),
        'Yesterday',
      );
      expect(
        AppFormatters.relativeActivity(
          now.subtract(const Duration(days: 4)),
          now: now,
        ),
        '4d ago',
      );
      expect(
        AppFormatters.relativeActivity(DateTime(2026, 11, 1, 12, 0), now: now),
        '1 Nov 2026',
      );
    });

    test('greeting follows the time of day', () {
      expect(AppFormatters.greeting(now: DateTime(2026, 1, 1, 2)), 'Good night');
      expect(
        AppFormatters.greeting(now: DateTime(2026, 1, 1, 8)),
        'Good morning',
      );
      expect(
        AppFormatters.greeting(now: DateTime(2026, 1, 1, 14)),
        'Good afternoon',
      );
      expect(
        AppFormatters.greeting(now: DateTime(2026, 1, 1, 19)),
        'Good evening',
      );
    });

    test('fileSize formats bytes, KB and MB', () {
      expect(AppFormatters.fileSize(512), '512 B');
      expect(AppFormatters.fileSize(2048), '2.0 KB');
      expect(AppFormatters.fileSize(5 * 1024 * 1024), '5.0 MB');
    });

    test('formatDbTime parses Postgres HH:mm:ss values', () {
      expect(AppFormatters.formatDbTime('22:00:00'), '10:00 PM');
      expect(AppFormatters.formatDbTime('07:30:00'), '7:30 AM');
      expect(AppFormatters.formatDbTime('00:05:00'), '12:05 AM');
      expect(AppFormatters.formatDbTime('not-a-time'), 'not-a-time');
      expect(AppFormatters.formatDbTime(''), isNull);
      expect(AppFormatters.formatDbTime(null), isNull);
    });

    test('date formatters return readable labels', () {
      final DateTime date = DateTime(2026, 12, 19, 14, 5);
      expect(AppFormatters.scheduledDateTime(date), contains('19 Dec 2026'));
      expect(AppFormatters.fullDateTime(date), contains('19 Dec 2026'));
      expect(AppFormatters.shortDate(date), '19 Dec 2026');
      expect(AppFormatters.timeOnly(date), isNotEmpty);
    });
  });

  group('PushMessaging.routeFromData', () {
    test('allows only known in-app routes starting with a slash', () {
      expect(
        PushMessaging.routeFromData(<String, dynamic>{
          'route': '/message/abc123',
        }),
        '/message/abc123',
      );
      expect(
        PushMessaging.routeFromData(<String, dynamic>{
          'route': ' /more/settings ',
        }),
        '/more/settings',
      );
      expect(
        PushMessaging.routeFromData(<String, dynamic>{'route': '/schedule'}),
        '/schedule',
      );
      expect(
        PushMessaging.routeFromData(<String, dynamic>{
          'route': '/notifications',
        }),
        '/notifications',
      );
      expect(
        PushMessaging.routeFromData(<String, dynamic>{
          'route': '/inbox?folder=sent',
        }),
        '/inbox?folder=sent',
      );
      expect(
        PushMessaging.routeFromData(<String, dynamic>{'route': '/home'}),
        '/home',
      );
      expect(
        PushMessaging.routeFromData(<String, dynamic>{'route': '/compose'}),
        '/compose',
      );
    });

    test('rejects missing, relative, external and unknown routes', () {
      expect(PushMessaging.routeFromData(const <String, dynamic>{}), isNull);
      expect(
        PushMessaging.routeFromData(<String, dynamic>{'route': '   '}),
        isNull,
      );
      expect(
        PushMessaging.routeFromData(<String, dynamic>{
          'route': 'https://evil.example/phish',
        }),
        isNull,
      );
      expect(
        PushMessaging.routeFromData(<String, dynamic>{
          'route': 'schedule',
        }),
        isNull,
      );
      expect(
        PushMessaging.routeFromData(<String, dynamic>{
          'route': '/admin/users',
        }),
        isNull,
      );
      expect(
        PushMessaging.routeFromData(<String, dynamic>{'route': 42}),
        isNull,
      );
    });
  });
}
