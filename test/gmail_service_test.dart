import 'dart:convert';
import 'dart:typed_data';

import 'package:automated_mail_system/core/errors/app_exception.dart';
import 'package:automated_mail_system/models/mail_models.dart';
import 'package:automated_mail_system/services/gmail_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

String _b64u(String value) =>
    base64Url.encode(utf8.encode(value)).replaceAll('=', '');

String _decodeRawMime(String raw) {
  String normalized = raw.replaceAll(RegExp(r'\s+'), '');
  if (normalized.length % 4 == 2) normalized += '==';
  if (normalized.length % 4 == 3) normalized += '=';
  return utf8.decode(base64Url.decode(normalized));
}

void main() {
  GmailService serviceWith(
    MockClient client, {
    String? token = 'test-access-token',
  }) {
    return GmailService(
      accessTokenProvider: () async => token,
      httpClient: client,
    );
  }

  group('GmailService request plumbing and error mapping', () {
    test('throws unauthenticated without calling Gmail when no token exists',
        () async {
      int calls = 0;
      final GmailService service = serviceWith(
        MockClient((http.Request request) async {
          calls++;
          return http.Response('{}', 200);
        }),
        token: null,
      );

      await expectLater(
        service.getProfile(),
        throwsA(
          isA<GmailApiException>()
              .having((GmailApiException e) => e.kind, 'kind',
                  GmailErrorKind.unauthorized)
              .having((GmailApiException e) => e.isUnauthorized, 'isUnauthorized',
                  isTrue),
        ),
      );
      expect(calls, 0);
    });

    test('sends bearer token and parses profile', () async {
      late http.Request captured;
      final GmailService service = serviceWith(
        MockClient((http.Request request) async {
          captured = request;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'emailAddress': 'anita.sharma@example.com',
              'messagesTotal': 120,
              'threadsTotal': 118,
            }),
            200,
          );
        }),
      );

      final GmailProfile profile = await service.getProfile();
      expect(profile.emailAddress, 'anita.sharma@example.com');
      expect(profile.messagesTotal, 120);
      expect(profile.threadsTotal, 118);
      expect(captured.method, 'GET');
      expect(captured.url.path, endsWith('/users/me/profile'));
      expect(captured.headers['Authorization'], 'Bearer test-access-token');
    });

    test('maps HTTP errors to safe GmailApiException kinds', () async {
      Future<GmailApiException> failureFor(
        int status,
        String body,
      ) async {
        final GmailService service = serviceWith(
          MockClient((http.Request request) async =>
              http.Response(body, status)),
        );
        try {
          await service.getProfile();
          fail('Expected GmailApiException for status $status');
        } on GmailApiException catch (error) {
          return error;
        }
      }

      final GmailApiException unauthorized = await failureFor(401, '{}');
      expect(unauthorized.kind, GmailErrorKind.unauthorized);
      expect(unauthorized.statusCode, 401);
      expect(unauthorized.message, contains('Reconnect Gmail'));

      final GmailApiException rateLimited403 = await failureFor(
        403,
        jsonEncode(<String, dynamic>{
          'error': <String, dynamic>{
            'message': 'Rate limit exceeded',
            'errors': <Map<String, dynamic>>[
              <String, dynamic>{'reason': 'rateLimitExceeded'},
            ],
          },
        }),
      );
      expect(rateLimited403.kind, GmailErrorKind.rateLimited);
      expect(rateLimited403.message, contains('rate limiting'));

      final GmailApiException forbidden = await failureFor(
        403,
        jsonEncode(<String, dynamic>{
          'error': <String, dynamic>{
            'message': 'Forbidden',
            'errors': <Map<String, dynamic>>[
              <String, dynamic>{'reason': 'insufficientPermissions'},
            ],
          },
        }),
      );
      expect(forbidden.kind, GmailErrorKind.forbidden);
      expect(forbidden.message, contains('did not allow this action'));

      final GmailApiException notFound = await failureFor(404, '{}');
      expect(notFound.kind, GmailErrorKind.notFound);
      expect(notFound.message, contains('could not be found'));

      final GmailApiException tooMany = await failureFor(429, '');
      expect(tooMany.kind, GmailErrorKind.rateLimited);
      expect(tooMany.statusCode, 429);

      final GmailApiException serverError = await failureFor(503, 'oops');
      expect(serverError.kind, GmailErrorKind.server);
      expect(serverError.message, contains('trouble right now'));

      final GmailApiException invalidRequest = await failureFor(
        400,
        jsonEncode(<String, dynamic>{
          'error': <String, dynamic>{'message': 'Invalid To header'},
        }),
      );
      expect(invalidRequest.kind, GmailErrorKind.invalidRequest);
      expect(invalidRequest.message, contains('Invalid To header'));

      final GmailApiException invalidWithoutDetail =
          await failureFor(400, 'not json');
      expect(invalidWithoutDetail.kind, GmailErrorKind.invalidRequest);
      expect(invalidWithoutDetail.message, isNot(contains('not json')));

      final GmailApiException unknown = await failureFor(418, '{}');
      expect(unknown.kind, GmailErrorKind.unknown);
      expect(unknown.statusCode, 418);
    });

    test('maps malformed success bodies and transport failures safely',
        () async {
      final GmailService invalidJson = serviceWith(
        MockClient((http.Request request) async =>
            http.Response('<html>not json</html>', 200)),
      );
      await expectLater(
        invalidJson.getProfile(),
        throwsA(
          isA<GmailApiException>()
              .having((GmailApiException e) => e.kind, 'kind',
                  GmailErrorKind.unknown)
              .having((GmailApiException e) => e.debugDetail, 'detail',
                  'gmail-invalid-json'),
        ),
      );

      final GmailService networkFailure = serviceWith(
        MockClient((http.Request request) async {
          throw http.ClientException('connection refused');
        }),
      );
      await expectLater(
        networkFailure.getProfile(),
        throwsA(
          isA<GmailApiException>()
              .having((GmailApiException e) => e.kind, 'kind',
                  GmailErrorKind.network)
              .having((GmailApiException e) => e.message, 'message',
                  contains('Could not reach Gmail')),
        ),
      );

      final GmailService emptyBody = serviceWith(
        MockClient((http.Request request) async => http.Response('', 204)),
      );
      await expectLater(emptyBody.deleteMessage('m1'), completes);
    });
  });

  group('GmailService labels and messages', () {
    test('listLabels merges counter details and sorts by display name',
        () async {
      final List<String> requestedPaths = <String>[];
      final GmailService service = serviceWith(
        MockClient((http.Request request) async {
          requestedPaths.add(request.url.path);
          if (request.url.path.endsWith('/labels')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'labels': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'INBOX',
                    'name': 'INBOX',
                    'type': 'system',
                  },
                  <String, dynamic>{
                    'id': 'Label_7',
                    'name': 'Clients',
                    'type': 'user',
                  },
                  <String, dynamic>{
                    'id': 'SENT',
                    'name': 'SENT',
                    'type': 'system',
                  },
                  <String, dynamic>{
                    'id': 'Label_9',
                    'name': 'CATEGORY_UPDATES',
                    'type': 'system',
                  },
                ],
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/labels/INBOX')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'messagesTotal': 10,
                'messagesUnread': 3,
                'threadsTotal': 8,
              }),
              200,
            );
          }
          if (request.url.path.endsWith('/labels/SENT')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'messagesTotal': 4,
                'messagesUnread': 0,
              }),
              200,
            );
          }
          return http.Response('{}', 404);
        }),
      );

      final List<MailLabel> labels = await service.listLabels();
      expect(
        labels.map((MailLabel l) => l.displayName).toList(),
        <String>['Clients', 'INBOX', 'SENT', 'Updates'],
      );
      final MailLabel inbox =
          labels.firstWhere((MailLabel l) => l.id == 'INBOX');
      expect(inbox.messagesTotal, 10);
      expect(inbox.messagesUnread, 3);
      expect(inbox.isSystem, isTrue);
      final MailLabel sent =
          labels.firstWhere((MailLabel l) => l.id == 'SENT');
      expect(sent.messagesTotal, 4);
      final MailLabel updates =
          labels.firstWhere((MailLabel l) => l.id == 'Label_9');
      expect(updates.messagesTotal, 0);
      expect(
        requestedPaths.where((String p) => p.contains('/labels/')).length,
        2,
      );
    });

    test('listLabels keeps a label when its counter lookup fails', () async {
      final GmailService service = serviceWith(
        MockClient((http.Request request) async {
          if (request.url.path.endsWith('/labels')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'labels': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'INBOX',
                    'name': 'INBOX',
                    'type': 'system',
                  },
                ],
              }),
              200,
            );
          }
          return http.Response('{"error":{"message":"boom"}}', 500);
        }),
      );

      final List<MailLabel> labels = await service.listLabels();
      expect(labels, hasLength(1));
      expect(labels.single.id, 'INBOX');
      expect(labels.single.messagesTotal, 0);
    });

    test('listMessages forwards search, folder and pagination then loads metadata',
        () async {
      final List<Uri> messageRequests = <Uri>[];
      final GmailService service = serviceWith(
        MockClient((http.Request request) async {
          if (request.url.path.endsWith('/messages')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'messages': <Map<String, dynamic>>[
                  <String, dynamic>{'id': 'msg-1', 'threadId': 'thread-1'},
                  <String, dynamic>{'id': 'msg-2'},
                ],
                'nextPageToken': 'next-page',
              }),
              200,
            );
          }
          messageRequests.add(request.url);
          final String id = request.url.pathSegments.last;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'id': id,
              'threadId': 'thread-$id',
              'labelIds': <String>['INBOX', 'UNREAD'],
              'snippet': 'Preview for $id',
              'internalDate': '1734600000000',
              'payload': <String, dynamic>{
                'headers': <Map<String, String>>[
                  <String, String>{
                    'name': 'From',
                    'value': '"Priya Sharma" <priya@example.com>',
                  },
                  <String, String>{
                    'name': 'To',
                    'value': 'anita.sharma@example.com',
                  },
                  <String, String>{
                    'name': 'Subject',
                    'value': 'Status update $id',
                  },
                  <String, String>{
                    'name': 'Message-ID',
                    'value': '<$id@example.com>',
                  },
                ],
              },
            }),
            200,
          );
        }),
      );

      final MailPage page = await service.listMessages(
        folder: MailFolder.spam,
        query: '  from:priya  ',
        pageToken: 'page-1',
        maxResults: 10,
      );
      expect(page.messages, hasLength(2));
      expect(page.nextPageToken, 'next-page');
      expect(page.messages.first.id, 'msg-1');
      expect(page.messages.first.subject, 'Status update msg-1');
      expect(page.messages.first.from.name, 'Priya Sharma');
      expect(page.messages.first.from.email, 'priya@example.com');
      expect(page.messages.first.to.single.email, 'anita.sharma@example.com');
      expect(page.messages.first.isRead, isFalse);
      expect(page.messages.first.folder, MailFolder.spam);
      expect(page.messages.first.rfcMessageId, '<msg-1@example.com>');
      expect(page.messages.first.snippet, 'Preview for msg-1');

      expect(messageRequests, hasLength(2));
      expect(messageRequests.first.queryParameters['format'], 'metadata');
    });

    test('listMessages handles empty folders without metadata calls', () async {
      int metadataCalls = 0;
      final GmailService service = serviceWith(
        MockClient((http.Request request) async {
          if (request.url.path.endsWith('/messages')) {
            expect(request.url.queryParameters['labelIds'], 'INBOX');
            expect(request.url.queryParameters['maxResults'], '20');
            expect(request.url.queryParameters['q'], isNull);
            return http.Response(jsonEncode(<String, dynamic>{}), 200);
          }
          metadataCalls++;
          return http.Response('{}', 200);
        }),
      );

      final MailPage page = await service.listMessages();
      expect(page.messages, isEmpty);
      expect(page.nextPageToken, isNull);
      expect(metadataCalls, 0);
    });

    test('getMessage decodes multipart plain body and attachment metadata',
        () async {
      final GmailService service = serviceWith(
        MockClient((http.Request request) async {
          expect(request.url.queryParameters['format'], 'full');
          return http.Response(
            jsonEncode(<String, dynamic>{
              'id': 'msg-full',
              'threadId': 'thread-full',
              'labelIds': <String>['INBOX', 'UNREAD', 'STARRED'],
              'snippet': 'Snippet',
              'internalDate': '1734600000000',
              'payload': <String, dynamic>{
                'mimeType': 'multipart/mixed',
                'headers': <Map<String, String>>[
                  <String, String>{
                    'name': 'From',
                    'value': 'Priya Sharma <priya@example.com>',
                  },
                  <String, String>{
                    'name': 'To',
                    'value': 'anita@example.com, Bob <bob@example.com>',
                  },
                  <String, String>{
                    'name': 'Cc',
                    'value': 'copy@example.com',
                  },
                  <String, String>{
                    'name': 'Subject',
                    'value': 'Quarterly review',
                  },
                  <String, String>{
                    'name': 'Message-ID',
                    'value': '<full@example.com>',
                  },
                  <String, String>{
                    'name': 'References',
                    'value': '<root@example.com>',
                  },
                ],
                'parts': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'mimeType': 'multipart/alternative',
                    'parts': <Map<String, dynamic>>[
                      <String, dynamic>{
                        'mimeType': 'text/plain',
                        'body': <String, dynamic>{
                          'data': _b64u('Hello plain body'),
                        },
                      },
                      <String, dynamic>{
                        'mimeType': 'text/html',
                        'body': <String, dynamic>{
                          'data': _b64u('<p>Hello html body</p>'),
                        },
                      },
                    ],
                  },
                  <String, dynamic>{
                    'mimeType': 'application/pdf',
                    'filename': 'report.pdf',
                    'body': <String, dynamic>{
                      'attachmentId': 'att-1',
                      'size': 2048,
                    },
                  },
                ],
              },
            }),
            200,
          );
        }),
      );

      final EmailMessage message = await service.getMessage('msg-full');
      expect(message.body, 'Hello plain body');
      expect(message.isStarred, isTrue);
      expect(message.isRead, isFalse);
      expect(message.to, hasLength(2));
      expect(message.to.last.name, 'Bob');
      expect(message.cc.single.email, 'copy@example.com');
      expect(message.references, '<root@example.com>');
      expect(message.timestamp.millisecondsSinceEpoch, 1734600000000);
      expect(message.attachments, hasLength(1));
      expect(message.attachments.single.filename, 'report.pdf');
      expect(message.attachments.single.mimeType, 'application/pdf');
      expect(message.attachments.single.size, 2048);
      expect(message.attachments.single.attachmentId, 'att-1');
    });

    test('getMessage falls back to sanitized HTML when no plain part exists',
        () async {
      final GmailService service = serviceWith(
        MockClient((http.Request request) async {
          return http.Response(
            jsonEncode(<String, dynamic>{
              'id': 'msg-html',
              'threadId': 'thread-html',
              'labelIds': <String>['INBOX'],
              'payload': <String, dynamic>{
                'mimeType': 'text/html',
                'headers': <Map<String, String>>[
                  <String, String>{'name': 'From', 'value': 'sender@example.com'},
                  <String, String>{'name': 'Subject', 'value': 'HTML only'},
                ],
                'body': <String, dynamic>{
                  'data': _b64u(
                    '<p>Hi &amp; welcome</p><script>alert("x")</script><br>Thanks',
                  ),
                },
              },
            }),
            200,
          );
        }),
      );

      final EmailMessage message = await service.getMessage('msg-html');
      expect(message.body, contains('Hi & welcome'));
      expect(message.body, contains('Thanks'));
      expect(message.body, isNot(contains('alert')));
      // Snippet falls back to the cleaned body when Gmail sends none.
      expect(message.snippet, isNotEmpty);
    });

    test('listDrafts loads draft messages with draft metadata', () async {
      final GmailService service = serviceWith(
        MockClient((http.Request request) async {
          if (request.url.path.endsWith('/drafts')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'drafts': <Map<String, dynamic>>[
                  <String, dynamic>{
                    'id': 'draft-1',
                    'message': <String, dynamic>{
                      'id': 'msg-1',
                      'threadId': 'thread-1',
                    },
                  },
                ],
              }),
              200,
            );
          }
          return http.Response(
            jsonEncode(<String, dynamic>{
              'id': 'msg-1',
              'threadId': 'thread-1',
              'labelIds': <String>['DRAFT'],
              'payload': <String, dynamic>{
                'headers': <Map<String, String>>[
                  <String, String>{
                    'name': 'Subject',
                    'value': 'Saved draft',
                  },
                ],
              },
            }),
            200,
          );
        }),
      );

      final MailPage drafts = await service.listDrafts(query: 'draft');
      expect(drafts.messages, hasLength(1));
      expect(drafts.messages.single.isDraft, isTrue);
      expect(drafts.messages.single.draftId, 'draft-1');
      expect(drafts.messages.single.subject, 'Saved draft');
    });

    test('modifyMessage sends label changes and parses updated message',
        () async {
      late Map<String, dynamic> sentBody;
      final GmailService service = serviceWith(
        MockClient((http.Request request) async {
          expect(request.method, 'POST');
          expect(request.url.path, endsWith('/messages/msg-1/modify'));
          sentBody = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'id': 'msg-1',
              'threadId': 'thread-1',
              'labelIds': <String>['INBOX', 'STARRED'],
              'payload': <String, dynamic>{
                'headers': <Map<String, String>>[
                  <String, String>{'name': 'Subject', 'value': 'Updated'},
                ],
              },
            }),
            200,
          );
        }),
      );

      final EmailMessage message = await service.modifyMessage(
        'msg-1',
        addLabelIds: const <String>['STARRED'],
        removeLabelIds: const <String>['UNREAD'],
      );
      expect(sentBody['addLabelIds'], <String>['STARRED']);
      expect(sentBody['removeLabelIds'], <String>['UNREAD']);
      expect(message.isStarred, isTrue);
      expect(message.isRead, isTrue);
      expect(message.subject, 'Updated');
    });

    test('trash, untrash, delete and attachment endpoints call the right paths',
        () async {
      final List<String> calls = <String>[];
      final GmailService service = serviceWith(
        MockClient((http.Request request) async {
          calls.add('${request.method} ${request.url.path}');
          if (request.url.path.contains('/attachments/')) {
            return http.Response(
              jsonEncode(<String, dynamic>{
                'data': base64Url.encode(<int>[1, 2, 3, 250, 251]),
              }),
              200,
            );
          }
          return http.Response('{}', 200);
        }),
      );

      await service.trashMessage('m-1');
      await service.untrashMessage('m-1');
      await service.deleteMessage('m-1');
      final Uint8List bytes = await service.getAttachment(
        messageId: 'm-1',
        attachmentId: 'att/1',
      );
      expect(bytes, <int>[1, 2, 3, 250, 251]);
      expect(calls[0], 'POST /gmail/v1/users/me/messages/m-1/trash');
      expect(calls[1], 'POST /gmail/v1/users/me/messages/m-1/untrash');
      expect(calls[2], 'DELETE /gmail/v1/users/me/messages/m-1');
      expect(calls[3], contains('/messages/m-1/attachments/'));
    });
  });

  group('GmailService MIME builder', () {
    test('builds plain MIME headers, reply headers and UTF-8 body', () {
      final GmailService service = serviceWith(
        MockClient((_) async => http.Response('{}', 200)),
      );
      const EmailDraft draft = EmailDraft(
        fromEmail: 'anita.sharma@example.com',
        to: '"Priya Sharma" <priya@example.com>, bob@example.com',
        cc: 'copy@example.com',
        bcc: 'hidden@example.com',
        subject: 'Héllo wörld',
        body: 'Line one\nLine two — résumé',
        inReplyTo: '<parent@example.com>',
        references: '<root@example.com> <parent@example.com>',
        threadId: 'thread-9',
      );

      final String mime = service.buildMimeMessage(draft);
      expect(mime, contains('From: anita.sharma@example.com\n'));
      expect(
        mime,
        contains(
          'To: "Priya Sharma" <priya@example.com>, bob@example.com\n',
        ),
      );
      expect(mime, contains('Cc: copy@example.com\n'));
      expect(mime, contains('Bcc: hidden@example.com\n'));
      expect(mime, contains('Subject: =?UTF-8?B?'));
      expect(mime, contains('In-Reply-To: <parent@example.com>\n'));
      expect(
        mime,
        contains('References: <root@example.com> <parent@example.com>\n'),
      );
      expect(mime, contains('MIME-Version: 1.0\n'));
      expect(
        mime,
        contains('Content-Type: text/plain; charset="UTF-8"\n'),
      );

      final String bodySection = mime.split('Content-Transfer-Encoding: base64\n\n').last;
      final String decoded = utf8.decode(
        base64.decode(bodySection.replaceAll(RegExp(r'\s+'), '')),
      );
      expect(decoded, 'Line one\nLine two — résumé');

      final String raw = service.buildRawMessage(draft);
      expect(raw, isNot(contains('=')));
      expect(_decodeRawMime(raw), mime);

      // Non-ASCII display names are RFC 2047 encoded.
      final String encodedName = service.buildMimeMessage(
        const EmailDraft(
          to: 'Priya Sharma <priya@example.com>',
          subject: 'Ascii subject',
          body: 'Body',
        ),
      );
      expect(encodedName, contains('Subject: Ascii subject\n'));
      final String unicodeName = service.buildMimeMessage(
        const EmailDraft(
          to: '"Priya Śharma" <priya@example.com>',
          subject: 'Hi',
          body: 'Body',
        ),
      );
      expect(unicodeName, contains('=?UTF-8?B?'));
      expect(unicodeName, contains('<priya@example.com>'));
    });

    test('sanitizes header injection attempts', () {
      final GmailService service = serviceWith(
        MockClient((_) async => http.Response('{}', 200)),
      );
      final String mime = service.buildMimeMessage(
        const EmailDraft(
          to: 'client@example.com',
          subject: 'Report\r\nBcc: evil@example.com',
          body: 'Body',
        ),
      );
      expect(mime, isNot(contains('\nBcc: evil@example.com')));
      expect(mime, contains('Subject: Report Bcc: evil@example.com\n'));
    });

    test('builds multipart MIME with sanitized encoded attachments', () {
      final GmailService service = serviceWith(
        MockClient((_) async => http.Response('{}', 200)),
      );
      final String mime = service.buildMimeMessage(
        EmailDraft(
          to: 'client@example.com',
          subject: 'Files',
          body: 'Attached',
          attachments: <EmailAttachmentUpload>[
            EmailAttachmentUpload(
              filename: 'résumé "final".pdf',
              mimeType: 'application/pdf',
              bytes: Uint8List.fromList(<int>[1, 2, 3, 255]),
            ),
            EmailAttachmentUpload(
              filename: '',
              mimeType: '',
              bytes: Uint8List.fromList(<int>[9, 8]),
            ),
          ],
        ),
      );

      expect(mime, contains('Content-Type: multipart/mixed; boundary="automail_mixed_'));
      expect(
        mime,
        contains(
          "Content-Disposition: attachment; filename=\"r_sum_ _final_.pdf\"; filename*=UTF-8''r%C3%A9sum%C3%A9%20_final_.pdf",
        ),
      );
      expect(mime, contains('Content-Type: application/pdf; name="r_sum_ _final_.pdf"'));
      expect(mime, contains('Content-Type: application/octet-stream; name="attachment"'));
      expect(mime, contains('filename="attachment"'));

      final List<String> sections = mime.split('Content-Transfer-Encoding: base64\n\n');
      expect(sections, hasLength(4));
      final String attachmentData = sections[2].split('\n--automail_mixed_').first;
      expect(
        base64.decode(attachmentData.replaceAll(RegExp(r'\s+'), '')),
        <int>[1, 2, 3, 255],
      );
      final String secondAttachment =
          sections[3].split('\n--automail_mixed_').first;
      expect(
        base64.decode(secondAttachment.replaceAll(RegExp(r'\s+'), '')),
        <int>[9, 8],
      );
    });
  });

  group('GmailService send', () {
    test('posts base64url raw MIME with thread id and returns message id',
        () async {
      late Map<String, dynamic> payload;
      final GmailService service = serviceWith(
        MockClient((http.Request request) async {
          expect(request.method, 'POST');
          expect(request.url.path, endsWith('/messages/send'));
          payload = jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(<String, dynamic>{'id': 'sent-123'}),
            200,
          );
        }),
      );

      final String id = await service.sendEmail(
        const EmailDraft(
          fromEmail: 'anita@example.com',
          to: 'client@example.com',
          subject: 'Hello',
          body: 'Body text',
          threadId: 'thread-42',
        ),
      );
      expect(id, 'sent-123');
      expect(payload['threadId'], 'thread-42');
      final String decoded = _decodeRawMime(payload['raw'] as String);
      expect(decoded, contains('From: anita@example.com'));
      expect(decoded, contains('Subject: Hello'));
    });

    test('fails safely when Gmail omits the sent message id', () async {
      final GmailService service = serviceWith(
        MockClient((_) async => http.Response('{}', 200)),
      );
      await expectLater(
        service.sendEmail(
          const EmailDraft(
            to: 'client@example.com',
            subject: 'Hello',
            body: 'Body',
          ),
        ),
        throwsA(isA<GmailApiException>()),
      );
    });
  });
}
