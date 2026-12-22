import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../core/config/app_config.dart';
import '../core/errors/app_exception.dart';
import '../core/utils/validators.dart';
import '../models/mail_models.dart';

/// Low-level Gmail REST API service.
///
/// Uses the access token supplied by [accessTokenProvider] in memory only.
/// Every response is mapped into domain models or a user-safe
/// [GmailApiException]; raw tokens and response bodies are never surfaced or
/// logged by this service.
class GmailService {
  GmailService({
    required Future<String?> Function() accessTokenProvider,
    http.Client? httpClient,
    String? baseUrl,
  })  : _accessTokenProvider = accessTokenProvider,
        _client = httpClient ?? http.Client(),
        _ownsClient = httpClient == null,
        _baseUrl = baseUrl ?? '${AppConfig.gmailApiBaseUrl}/users/me';

  final Future<String?> Function() _accessTokenProvider;
  final http.Client _client;
  final bool _ownsClient;
  final String _baseUrl;

  static const int defaultPageSize = 20;

  void dispose() {
    if (_ownsClient) _client.close();
  }

  // ---------------------------------------------------------------------------
  // Profile & labels
  // ---------------------------------------------------------------------------

  Future<GmailProfile> getProfile() async {
    final Map<String, dynamic> json = await _request('GET', '/profile');
    return GmailProfile(
      emailAddress: (json['emailAddress'] ?? '').toString(),
      messagesTotal: _asInt(json['messagesTotal']),
      threadsTotal: _asInt(json['threadsTotal']),
    );
  }

  Future<List<MailLabel>> listLabels() async {
    final Map<String, dynamic> json = await _request('GET', '/labels');
    final List<dynamic> raw = (json['labels'] as List?) ?? const <dynamic>[];
    final List<Map<String, dynamic>> rawLabels = raw
        .whereType<Map>()
        .map((Map value) => Map<String, dynamic>.from(value))
        .where((Map<String, dynamic> label) =>
            (label['id'] ?? '').toString().isNotEmpty &&
            (label['name'] ?? '').toString().isNotEmpty)
        .toList(growable: false);

    // `users.labels.list` omits message counters; fetch the individual
    // resources for the system labels whose totals the dashboard displays.
    const Set<String> counterLabelIds = <String>{'INBOX', 'SENT', 'STARRED'};
    final List<MailLabel> labels = await Future.wait<MailLabel>(
      rawLabels.map((Map<String, dynamic> rawLabel) async {
        final String id = rawLabel['id'].toString();
        if (counterLabelIds.contains(id)) {
          try {
            final Map<String, dynamic> detail = await _request(
              'GET',
              '/labels/${Uri.encodeComponent(id)}',
            );
            return MailLabel.fromJson(<String, dynamic>{
              ...rawLabel,
              ...detail,
            });
          } catch (_) {
            // Keep the label even if its counter lookup fails.
          }
        }
        return MailLabel.fromJson(rawLabel);
      }),
    );
    labels.sort((MailLabel a, MailLabel b) =>
        a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase()));
    return labels;
  }

  Future<MailLabel> createLabel(String name) async {
    final Map<String, dynamic> json = await _request(
      'POST',
      '/labels',
      body: <String, dynamic>{
        'name': name,
        'labelListVisibility': 'labelShow',
        'messageListVisibility': 'show',
      },
    );
    return MailLabel.fromJson(json);
  }

  Future<void> deleteLabel(String labelId) async {
    await _request('DELETE', '/labels/${Uri.encodeComponent(labelId)}');
  }

  // ---------------------------------------------------------------------------
  // Messages: list / search / read
  // ---------------------------------------------------------------------------

  /// Lists messages for a folder, label and optional Gmail search query.
  ///
  /// [pageToken] is passed straight through to Gmail for real pagination.
  Future<MailPage> listMessages({
    MailFolder folder = MailFolder.inbox,
    String? labelId,
    String query = '',
    int maxResults = defaultPageSize,
    String? pageToken,
    bool includeSpamTrash = false,
  }) async {
    final Map<String, dynamic> params = <String, dynamic>{
      'maxResults': '$maxResults',
      if (pageToken != null && pageToken.isNotEmpty) 'pageToken': pageToken,
      if (query.trim().isNotEmpty) 'q': query.trim(),
      if (includeSpamTrash ||
          folder == MailFolder.trash ||
          folder == MailFolder.spam ||
          folder == MailFolder.allMail)
        'includeSpamTrash': 'true',
    };

    final List<String> labelIds = _labelIdsForFolder(folder, labelId);
    if (labelIds.isNotEmpty) params['labelIds'] = labelIds;

    final Map<String, dynamic> listJson =
        await _request('GET', '/messages', query: params);
    final List<dynamic> rawMessages =
        (listJson['messages'] as List?) ?? const <dynamic>[];
    final List<Map<String, dynamic>> refs = rawMessages
        .whereType<Map>()
        .map((Map value) => Map<String, dynamic>.from(value))
        .where((Map<String, dynamic> ref) => (ref['id'] ?? '').isNotEmpty)
        .toList(growable: false);

    if (refs.isEmpty) {
      return MailPage(
        messages: const <EmailMessage>[],
        nextPageToken: listJson['nextPageToken']?.toString(),
      );
    }

    final List<EmailMessage> messages = await Future.wait<EmailMessage>(
      refs.map((Map<String, dynamic> ref) => getMessageMetadata(
            ref['id'].toString(),
            threadHint: ref['threadId']?.toString(),
            folderOverride: folder,
          )),
    );

    return MailPage(
      messages: messages,
      nextPageToken: listJson['nextPageToken']?.toString(),
    );
  }

  /// Fetches lightweight metadata used for message list rows.
  Future<EmailMessage> getMessageMetadata(
    String id, {
    String? threadHint,
    MailFolder? folderOverride,
  }) async {
    final Map<String, dynamic> json = await _request(
      'GET',
      '/messages/${Uri.encodeComponent(id)}',
      query: const <String, dynamic>{
        'format': 'metadata',
        'metadataHeaders': <String>[
          'From',
          'To',
          'Cc',
          'Bcc',
          'Subject',
          'Date',
          'Message-ID',
          'References',
        ],
      },
    );
    return _parseMessage(
      json,
      idFallback: id,
      threadHint: threadHint,
      folderOverride: folderOverride,
    );
  }

  /// Fetches a complete message including decoded body and attachment metadata.
  Future<EmailMessage> getMessage(
    String id, {
    String? threadHint,
    MailFolder? folderOverride,
  }) async {
    final Map<String, dynamic> json = await _request(
      'GET',
      '/messages/${Uri.encodeComponent(id)}',
      query: const <String, dynamic>{'format': 'full'},
    );
    return _parseMessage(
      json,
      idFallback: id,
      threadHint: threadHint,
      folderOverride: folderOverride,
    );
  }

  Future<EmailMessage> modifyMessage(
    String id, {
    List<String> addLabelIds = const <String>[],
    List<String> removeLabelIds = const <String>[],
    String? threadHint,
    MailFolder? folderOverride,
  }) async {
    final Map<String, dynamic> json = await _request(
      'POST',
      '/messages/${Uri.encodeComponent(id)}/modify',
      body: <String, dynamic>{
        if (addLabelIds.isNotEmpty) 'addLabelIds': addLabelIds,
        if (removeLabelIds.isNotEmpty) 'removeLabelIds': removeLabelIds,
      },
    );
    return _parseMessage(
      json,
      idFallback: id,
      threadHint: threadHint,
      folderOverride: folderOverride,
    );
  }

  Future<void> trashMessage(String id) async {
    await _request('POST', '/messages/${Uri.encodeComponent(id)}/trash');
  }

  Future<void> untrashMessage(String id) async {
    await _request('POST', '/messages/${Uri.encodeComponent(id)}/untrash');
  }

  Future<void> deleteMessage(String id) async {
    await _request('DELETE', '/messages/${Uri.encodeComponent(id)}');
  }

  Future<Uint8List> getAttachment({
    required String messageId,
    required String attachmentId,
  }) async {
    final Map<String, dynamic> json = await _request(
      'GET',
      '/messages/${Uri.encodeComponent(messageId)}'
      '/attachments/${Uri.encodeComponent(attachmentId)}',
    );
    final String data = (json['data'] ?? '').toString();
    if (data.isEmpty) return Uint8List(0);
    return _decodeBase64UrlBytes(data);
  }

  // ---------------------------------------------------------------------------
  // Sending & drafts
  // ---------------------------------------------------------------------------

  /// Sends a MIME message through Gmail and returns the Gmail message id.
  Future<String> sendEmail(EmailDraft draft) async {
    final String raw = buildRawMessage(draft);
    final Map<String, dynamic> json = await _request(
      'POST',
      '/messages/send',
      body: <String, dynamic>{
        'raw': raw,
        if (draft.threadId != null && draft.threadId!.isNotEmpty)
          'threadId': draft.threadId,
      },
    );
    final String id = (json['id'] ?? '').toString();
    if (id.isEmpty) {
      throw const GmailApiException(
        'Gmail did not confirm that the message was sent. Please check Sent.',
        kind: GmailErrorKind.unknown,
        debugDetail: 'gmail-send-missing-id',
      );
    }
    return id;
  }

  Future<MailPage> listDrafts({
    int maxResults = defaultPageSize,
    String? pageToken,
    String query = '',
  }) async {
    final Map<String, dynamic> json = await _request(
      'GET',
      '/drafts',
      query: <String, dynamic>{
        'maxResults': '$maxResults',
        if (pageToken != null && pageToken.isNotEmpty) 'pageToken': pageToken,
        if (query.trim().isNotEmpty) 'q': query.trim(),
      },
    );
    final List<dynamic> raw = (json['drafts'] as List?) ?? const <dynamic>[];
    final List<EmailMessage> messages = <EmailMessage>[];
    for (final dynamic item in raw) {
      if (item is! Map) continue;
      final Map<String, dynamic> draft = Map<String, dynamic>.from(item);
      final Map<String, dynamic>? messageRef =
          draft['message'] is Map
              ? Map<String, dynamic>.from(draft['message'] as Map)
              : null;
      final String draftId = (draft['id'] ?? '').toString();
      final String messageId = (messageRef?['id'] ?? '').toString();
      if (messageId.isEmpty) continue;
      final EmailMessage message = await getMessageMetadata(
        messageId,
        threadHint: messageRef?['threadId']?.toString(),
        folderOverride: MailFolder.drafts,
      );
      messages.add(message.copyWith(isDraft: true, draftId: draftId));
    }
    return MailPage(
      messages: messages,
      nextPageToken: json['nextPageToken']?.toString(),
    );
  }

  Future<String> saveDraft(EmailDraft draft) async {
    final Map<String, dynamic> json = await _request(
      'POST',
      '/drafts',
      body: <String, dynamic>{
        'message': <String, dynamic>{
          'raw': buildRawMessage(draft),
          if (draft.threadId != null && draft.threadId!.isNotEmpty)
            'threadId': draft.threadId,
        },
      },
    );
    final String id = (json['id'] ?? '').toString();
    if (id.isEmpty) {
      throw const GmailApiException(
        'Gmail did not return a draft id.',
        kind: GmailErrorKind.unknown,
        debugDetail: 'gmail-draft-missing-id',
      );
    }
    return id;
  }

  Future<void> updateDraft(String draftId, EmailDraft draft) async {
    await _request(
      'PUT',
      '/drafts/${Uri.encodeComponent(draftId)}',
      body: <String, dynamic>{
        'message': <String, dynamic>{
          'raw': buildRawMessage(draft),
          if (draft.threadId != null && draft.threadId!.isNotEmpty)
            'threadId': draft.threadId,
        },
      },
    );
  }

  Future<void> deleteDraft(String draftId) async {
    await _request('DELETE', '/drafts/${Uri.encodeComponent(draftId)}');
  }

  // ---------------------------------------------------------------------------
  // MIME builder
  // ---------------------------------------------------------------------------

  /// Builds a URL-safe base64 Gmail raw payload with MIME-encoded headers,
  /// UTF-8 safe base64 body parts, reply headers and optional attachments.
  String buildRawMessage(EmailDraft draft) {
    final String mime = buildMimeMessage(draft);
    return base64Url.encode(utf8.encode(mime)).replaceAll('=', '');
  }

  /// Exposed for tests and diagnostics. Returns the RFC 2822 MIME message.
  String buildMimeMessage(EmailDraft draft) {
    final String boundaryMixed =
        'automail_mixed_${DateTime.now().microsecondsSinceEpoch}';
    final String boundaryAlt =
        'automail_alt_${DateTime.now().microsecondsSinceEpoch}';
    final StringBuffer out = StringBuffer();

    void header(String name, String value) {
      out.writeln('$name: ${Validators.sanitizeHeaderValue(value)}');
    }

    if (draft.fromEmail != null && draft.fromEmail!.trim().isNotEmpty) {
      header('From', draft.fromEmail!.trim());
    }
    header('To', _encodeAddressList(draft.to));
    if (draft.cc.trim().isNotEmpty) header('Cc', _encodeAddressList(draft.cc));
    if (draft.bcc.trim().isNotEmpty) {
      header('Bcc', _encodeAddressList(draft.bcc));
    }
    header('Subject', _encodeHeaderText(draft.subject));
    header('Date', _formatRfc2822(DateTime.now().toUtc()));
    if (draft.inReplyTo != null && draft.inReplyTo!.trim().isNotEmpty) {
      header('In-Reply-To', draft.inReplyTo!.trim());
      final String references = (draft.references?.trim().isNotEmpty ?? false)
          ? draft.references!.trim()
          : draft.inReplyTo!.trim();
      header('References', references);
    }
    out.writeln('MIME-Version: 1.0');

    final List<EmailAttachmentUpload> attachments = draft.attachments;
    final bool hasAttachments = attachments.isNotEmpty;

    if (hasAttachments) {
      header('Content-Type', 'multipart/mixed; boundary="$boundaryMixed"');
      out.writeln();
      out.writeln('--$boundaryMixed');
      _writeBodyPart(out, draft.body, boundaryAlt);
      for (final EmailAttachmentUpload attachment in attachments) {
        out.writeln('--$boundaryMixed');
        _writeAttachmentPart(out, attachment);
      }
      out.writeln('--$boundaryMixed--');
    } else {
      _writeBodyPart(out, draft.body, boundaryAlt);
    }

    return out.toString();
  }

  void _writeBodyPart(
    StringBuffer out,
    String body,
    String boundaryAlt,
  ) {
    out.writeln('Content-Type: text/plain; charset="UTF-8"');
    out.writeln('Content-Transfer-Encoding: base64');
    out.writeln();
    out.writeln(_wrapBase64(base64.encode(utf8.encode(body))));
  }

  void _writeAttachmentPart(
    StringBuffer out,
    EmailAttachmentUpload attachment,
  ) {
    final String safeName = _sanitizeFilename(attachment.filename);
    final String asciiFallback = safeName.replaceAll(RegExp(r'[^\x20-\x7E]'), '_');
    final String mimeType = attachment.mimeType.trim().isEmpty
        ? 'application/octet-stream'
        : Validators.sanitizeHeaderValue(attachment.mimeType);
    out.writeln('Content-Type: $mimeType; name="$asciiFallback"');
    out.writeln(
      "Content-Disposition: attachment; filename=\"$asciiFallback\"; "
      "filename*=UTF-8''${Uri.encodeComponent(safeName)}",
    );
    out.writeln('Content-Transfer-Encoding: base64');
    out.writeln();
    out.writeln(_wrapBase64(base64.encode(attachment.bytes)));
  }

  String _sanitizeFilename(String name) {
    final String cleaned =
        Validators.sanitizeHeaderValue(name).replaceAll(RegExp(r'["\\/]'), '_');
    return cleaned.isEmpty ? 'attachment' : cleaned;
  }

  String _encodeHeaderText(String value) {
    final String sanitized = Validators.sanitizeHeaderValue(value);
    bool ascii = true;
    for (final int unit in sanitized.codeUnits) {
      if (unit > 126 || (unit < 32 && unit != 9)) {
        ascii = false;
        break;
      }
    }
    if (ascii) return sanitized;
    return '=?UTF-8?B?${base64.encode(utf8.encode(sanitized))}?=';
  }

  /// Splits addresses safely and encodes any non-ASCII display names.
  String _encodeAddressList(String raw) {
    final List<String> parts = raw
        .replaceAll(RegExp(r'[\r\n]+'), ' ')
        .split(',')
        .map((String value) => value.trim())
        .where((String value) => value.isNotEmpty)
        .toList(growable: false);
    if (parts.isEmpty) return '';
    return parts.map((String part) {
      final RegExpMatch? match =
          RegExp(r'^(.*)<([^<>]+)>$').firstMatch(part);
      if (match == null) return Validators.sanitizeHeaderValue(part);
      String name = match.group(1)!.trim();
      if (name.length >= 2 && name.startsWith('"') && name.endsWith('"')) {
        name = name.substring(1, name.length - 1);
      }
      final String email = Validators.sanitizeHeaderValue(match.group(2)!);
      if (name.isEmpty) return email;
      final String encodedName = _encodeHeaderText(name);
      return encodedName == name
          ? '"${name.replaceAll('"', r'\"')}" <$email>'
          : '$encodedName <$email>';
    }).join(', ');
  }

  String _wrapBase64(String value) {
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < value.length; i += 76) {
      final int end = i + 76 < value.length ? i + 76 : value.length;
      out.writeln(value.substring(i, end));
    }
    return out.toString().trimRight();
  }

  String _formatRfc2822(DateTime utc) {
    const List<String> weekdays = <String>[
      'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun',
    ];
    const List<String> months = <String>[
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    String two(int value) => value.toString().padLeft(2, '0');
    return '${weekdays[utc.weekday - 1]}, ${utc.day} ${months[utc.month - 1]} '
        '${utc.year} ${two(utc.hour)}:${two(utc.minute)}:${two(utc.second)} +0000';
  }

  // ---------------------------------------------------------------------------
  // Message parsing
  // ---------------------------------------------------------------------------

  EmailMessage _parseMessage(
    Map<String, dynamic> json, {
    required String idFallback,
    String? threadHint,
    MailFolder? folderOverride,
  }) {
    final String id = (json['id'] ?? idFallback).toString();
    final String threadId =
        (json['threadId'] ?? threadHint ?? '').toString();
    final List<String> labelIds =
        ((json['labelIds'] as List?) ?? const <dynamic>[])
            .map((dynamic value) => value.toString())
            .toList(growable: false);
    final List<dynamic> rawHeaders =
        ((json['payload'] as Map?)?['headers'] as List?) ?? const <dynamic>[];
    final Map<String, String> headers = <String, String>{};
    for (final dynamic item in rawHeaders) {
      if (item is! Map) continue;
      final String key = (item['name'] ?? '').toString().toLowerCase();
      if (key.isEmpty) continue;
      headers.putIfAbsent(key, () => (item['value'] ?? '').toString());
    }

    final int? internalMs = int.tryParse((json['internalDate'] ?? '').toString());
    final DateTime timestamp = internalMs == null
        ? DateTime.now()
        : DateTime.fromMillisecondsSinceEpoch(internalMs);

    final _ParsedBody parsed = _extractBody(json['payload'] as Map?);
    final bool isDraft =
        labelIds.contains('DRAFT') || folderOverride == MailFolder.drafts;
    final MailFolder folder = folderOverride ?? _folderFromLabels(labelIds);
    final String snippet = (json['snippet'] ?? '').toString();
    final String body = parsed.plainText.trim().isNotEmpty
        ? parsed.plainText.trim()
        : _htmlToText(parsed.htmlText).trim();

    final MailAddress from = headers['from'] == null
        ? const MailAddress(email: 'unknown@example.com', name: 'Unknown sender')
        : MailAddress.parse(headers['from']!);

    final String subject = headers['subject'] ?? '';

    return EmailMessage(
      id: id,
      threadId: threadId,
      subject: subject,
      from: from,
      to: MailAddress.parseList(headers['to']),
      cc: MailAddress.parseList(headers['cc']),
      bcc: MailAddress.parseList(headers['bcc']),
      snippet: snippet.isNotEmpty
          ? snippet
          : body.replaceAll(RegExp(r'\s+'), ' ').trim(),
      body: body,
      timestamp: timestamp,
      labelIds: labelIds,
      attachments: parsed.attachments,
      folder: folder,
      isDraft: isDraft,
      rfcMessageId: headers['message-id'],
      references: headers['references'],
    );
  }

  MailFolder _folderFromLabels(List<String> labelIds) {
    if (labelIds.contains('DRAFT')) return MailFolder.drafts;
    if (labelIds.contains('SENT')) return MailFolder.sent;
    if (labelIds.contains('TRASH')) return MailFolder.trash;
    if (labelIds.contains('SPAM')) return MailFolder.spam;
    if (labelIds.contains('STARRED')) return MailFolder.starred;
    return MailFolder.inbox;
  }

  List<String> _labelIdsForFolder(MailFolder folder, String? labelId) {
    switch (folder) {
      case MailFolder.inbox:
        return const <String>['INBOX'];
      case MailFolder.starred:
        return const <String>['STARRED'];
      case MailFolder.sent:
        return const <String>['SENT'];
      case MailFolder.drafts:
        return const <String>['DRAFT'];
      case MailFolder.spam:
        return const <String>['SPAM'];
      case MailFolder.trash:
        return const <String>['TRASH'];
      case MailFolder.allMail:
        return const <String>[];
      case MailFolder.label:
        return labelId == null || labelId.isEmpty
            ? const <String>[]
            : <String>[labelId];
    }
  }

  _ParsedBody _extractBody(Map<dynamic, dynamic>? payload) {
    String? plain;
    String? html;
    final List<MailAttachment> attachments = <MailAttachment>[];

    void walk(Map<dynamic, dynamic>? part, bool parentIsAttachment) {
      if (part == null) return;
      final String mimeType = (part['mimeType'] ?? '').toString().toLowerCase();
      final String filename = (part['filename'] ?? '').toString();
      final Map<dynamic, dynamic>? body =
          part['body'] is Map ? part['body'] as Map : null;
      final String? attachmentId = body?['attachmentId']?.toString();
      final bool isAttachment = filename.isNotEmpty && attachmentId != null;

      if (isAttachment) {
        attachments.add(
          MailAttachment(
            filename: filename,
            mimeType: mimeType.isEmpty ? 'application/octet-stream' : mimeType,
            size: _asInt(body?['size']),
            attachmentId: attachmentId,
          ),
        );
      } else if (!parentIsAttachment) {
        final String data = (body?['data'] ?? '').toString();
        if (data.isNotEmpty) {
          if (mimeType == 'text/plain' && plain == null) {
            plain = _decodeBase64UrlText(data);
          } else if (mimeType == 'text/html' && html == null) {
            html = _decodeBase64UrlText(data);
          } else if (mimeType.isEmpty) {
            final String decoded = _decodeBase64UrlText(data);
            if (decoded.trimLeft().startsWith('<')) {
              html ??= decoded;
            } else {
              plain ??= decoded;
            }
          }
        }
      }

      final List<dynamic>? children = part['parts'] as List?;
      if (children != null) {
        for (final dynamic child in children) {
          if (child is Map) {
            walk(child, parentIsAttachment || isAttachment);
          }
        }
      }
    }

    walk(payload, false);
    return _ParsedBody(
      plainText: plain ?? '',
      htmlText: html ?? '',
      attachments: attachments,
    );
  }

  String _decodeBase64UrlText(String data) {
    try {
      return utf8.decode(_decodeBase64UrlBytes(data), allowMalformed: true);
    } catch (_) {
      return '';
    }
  }

  Uint8List _decodeBase64UrlBytes(String data) {
    String normalized = data.replaceAll(RegExp(r'\s+'), '');
    final int remainder = normalized.length % 4;
    if (remainder == 2) normalized = '$normalized==';
    if (remainder == 3) normalized = '$normalized=';
    return base64Url.decode(normalized);
  }

  String _htmlToText(String html) {
    if (html.trim().isEmpty) return '';
    String text = html
        .replaceAll(
          RegExp(r'<(script|style)[^>]*>[\s\S]*?</\1>', caseSensitive: false),
          ' ',
        )
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(
          RegExp(r'</(p|div|tr|li|h[1-6]|blockquote)>', caseSensitive: false),
          '\n',
        )
        .replaceAll(RegExp(r'<[^>]+>'), ' ');
    text = text
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&apos;', "'");
    text = text.replaceAllMapped(RegExp(r'&#(\d+);'), (Match m) {
      final int? code = int.tryParse(m.group(1)!);
      return code == null ? m.group(0)! : String.fromCharCode(code);
    });
    text = text.replaceAllMapped(RegExp(r'&#x([0-9a-fA-F]+);'), (Match m) {
      final int? code = int.tryParse(m.group(1)!, radix: 16);
      return code == null ? m.group(0)! : String.fromCharCode(code);
    });
    return text
        .split('\n')
        .map((String line) => line.replaceAll(RegExp(r'[ \t]+'), ' ').trim())
        .join('\n')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n');
  }

  // ---------------------------------------------------------------------------
  // HTTP plumbing
  // ---------------------------------------------------------------------------

  Future<Map<String, dynamic>> _request(
    String method,
    String path, {
    Map<String, dynamic>? query,
    Object? body,
  }) async {
    final String? token = await _accessTokenProvider();
    if (token == null || token.isEmpty) {
      throw GmailApiException.unauthenticated();
    }

    Uri uri = Uri.parse('$_baseUrl$path');
    if (query != null && query.isNotEmpty) {
      uri = uri.replace(queryParameters: query);
    }

    late http.Response response;
    try {
      final http.Request request = http.Request(method, uri)
        ..headers.addAll(<String, String>{
          'Authorization': 'Bearer $token',
          'Accept': 'application/json',
          if (body != null) 'Content-Type': 'application/json; charset=utf-8',
        });
      if (body != null) request.body = jsonEncode(body);
      final http.StreamedResponse streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 35));
      response = await http.Response.fromStream(streamed);
    } on TimeoutException {
      throw GmailApiException.network();
    } on GmailApiException {
      rethrow;
    } catch (_) {
      throw GmailApiException.network();
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.body.trim().isEmpty) return <String, dynamic>{};
      try {
        final Object? decoded = jsonDecode(response.body);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
        return <String, dynamic>{};
      } catch (_) {
        throw const GmailApiException(
          'Gmail returned an unexpected response. Please try again.',
          kind: GmailErrorKind.unknown,
          debugDetail: 'gmail-invalid-json',
        );
      }
    }

    throw _errorForResponse(response);
  }

  GmailApiException _errorForResponse(http.Response response) {
    final int status = response.statusCode;
    String? apiMessage;
    String? reason;
    try {
      final Object? decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['error'] is Map) {
        final Map<dynamic, dynamic> error = decoded['error'] as Map;
        apiMessage = error['message']?.toString();
        final Object? errors = error['errors'];
        if (errors is List && errors.isNotEmpty && errors.first is Map) {
          reason = (errors.first as Map)['reason']?.toString();
        }
      }
    } catch (_) {
      // Ignore malformed error bodies; fall back to a safe message.
    }

    final String debug = 'gmail-$status${reason == null ? '' : '-$reason'}';
    if (status == 401) {
      return GmailApiException.unauthenticated();
    }
    if (status == 403) {
      final bool rateLimited = (reason ?? '').toLowerCase().contains('rate') ||
          (reason ?? '').toLowerCase().contains('quota') ||
          (apiMessage ?? '').toLowerCase().contains('quota');
      if (rateLimited) {
        return GmailApiException(
          'Gmail is temporarily rate limiting requests. Please wait a moment and try again.',
          kind: GmailErrorKind.rateLimited,
          statusCode: status,
          debugDetail: debug,
        );
      }
      return GmailApiException(
        'Gmail did not allow this action for your account.',
        kind: GmailErrorKind.forbidden,
        statusCode: status,
        debugDetail: debug,
      );
    }
    if (status == 404) {
      return GmailApiException(
        'That email could not be found. It may have been moved or deleted.',
        kind: GmailErrorKind.notFound,
        statusCode: status,
        debugDetail: debug,
      );
    }
    if (status == 429) {
      return GmailApiException(
        'Gmail is temporarily rate limiting requests. Please wait a moment and try again.',
        kind: GmailErrorKind.rateLimited,
        statusCode: status,
        debugDetail: debug,
      );
    }
    if (status >= 500) {
      return GmailApiException(
        'Gmail is having trouble right now. Please try again shortly.',
        kind: GmailErrorKind.server,
        statusCode: status,
        debugDetail: debug,
      );
    }
    if (status == 400) {
      final String detail =
          apiMessage != null && apiMessage.length <= 160 ? apiMessage : '';
      return GmailApiException(
        'Gmail could not process this request.'
        '${detail.isEmpty ? ' Check the recipients and try again.' : ' $detail'}',
        kind: GmailErrorKind.invalidRequest,
        statusCode: status,
        debugDetail: debug,
      );
    }
    return GmailApiException(
      'Gmail request failed. Please try again.',
      kind: GmailErrorKind.unknown,
      statusCode: status,
      debugDetail: debug,
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}

class _ParsedBody {
  const _ParsedBody({
    required this.plainText,
    required this.htmlText,
    required this.attachments,
  });

  final String plainText;
  final String htmlText;
  final List<MailAttachment> attachments;
}
