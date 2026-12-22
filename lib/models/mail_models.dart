import 'dart:typed_data';

/// Mail folders exposed in the inbox UI.
enum MailFolder {
  inbox,
  starred,
  sent,
  drafts,
  allMail,
  spam,
  trash,
  label,
}

extension MailFolderX on MailFolder {
  String get title {
    switch (this) {
      case MailFolder.inbox:
        return 'Inbox';
      case MailFolder.starred:
        return 'Starred';
      case MailFolder.sent:
        return 'Sent';
      case MailFolder.drafts:
        return 'Drafts';
      case MailFolder.allMail:
        return 'All mail';
      case MailFolder.spam:
        return 'Spam';
      case MailFolder.trash:
        return 'Bin';
      case MailFolder.label:
        return 'Label';
    }
  }

  String get id {
    switch (this) {
      case MailFolder.inbox:
        return 'INBOX';
      case MailFolder.starred:
        return 'STARRED';
      case MailFolder.sent:
        return 'SENT';
      case MailFolder.drafts:
        return 'DRAFT';
      case MailFolder.allMail:
        return 'ALL';
      case MailFolder.spam:
        return 'SPAM';
      case MailFolder.trash:
        return 'TRASH';
      case MailFolder.label:
        return 'LABEL';
    }
  }
}

class MailAddress {
  const MailAddress({required this.email, this.name = ''});

  final String email;
  final String name;

  String get displayName {
    final String trimmed = name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    final String local = email.split('@').first;
    return local.isEmpty ? email : local;
  }

  String get initial {
    final String value = displayName.trim();
    return value.isEmpty ? '?' : value[0].toUpperCase();
  }

  /// Parses a single RFC 5322 style address (`Name <a@b.com>` or `a@b.com`).
  factory MailAddress.parse(String raw) {
    final String value = raw.trim();
    final RegExpMatch? match =
        RegExp(r'^(.*)<([^<>]+)>$').firstMatch(value);
    if (match != null) {
      String name = match.group(1)!.trim();
      if (name.length >= 2 &&
          name.startsWith('"') &&
          name.endsWith('"')) {
        name = name.substring(1, name.length - 1).replaceAll(r'\"', '"');
      }
      return MailAddress(email: match.group(2)!.trim(), name: name);
    }
    return MailAddress(email: value, name: '');
  }

  static List<MailAddress> parseList(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <MailAddress>[];
    return _splitAddresses(raw)
        .where((String value) => value.trim().isNotEmpty)
        .map(MailAddress.parse)
        .toList(growable: false);
  }

  static List<String> _splitAddresses(String raw) {
    final List<String> result = <String>[];
    final StringBuffer current = StringBuffer();
    bool inQuotes = false;
    bool escaped = false;
    int angleDepth = 0;

    for (int i = 0; i < raw.length; i++) {
      final String ch = raw[i];
      if (escaped) {
        current.write(ch);
        escaped = false;
        continue;
      }
      if (ch == r'\' && inQuotes) {
        current.write(ch);
        escaped = true;
        continue;
      }
      if (ch == '"') {
        inQuotes = !inQuotes;
        current.write(ch);
        continue;
      }
      if (!inQuotes) {
        if (ch == '<') angleDepth++;
        if (ch == '>' && angleDepth > 0) angleDepth--;
        if ((ch == ',' || ch == ';') && angleDepth == 0) {
          result.add(current.toString().trim());
          current.clear();
          continue;
        }
      }
      current.write(ch);
    }
    if (current.toString().trim().isNotEmpty) {
      result.add(current.toString().trim());
    }
    return result;
  }

  @override
  String toString() => name.trim().isEmpty ? email : '$name <$email>';
}

class MailAttachment {
  const MailAttachment({
    required this.filename,
    required this.mimeType,
    required this.size,
    this.attachmentId,
  });

  final String filename;
  final String mimeType;
  final int size;

  /// Gmail attachment identifier. Null for attachments that only exist on an
  /// outgoing draft before it is sent.
  final String? attachmentId;
}

class EmailAttachmentUpload {
  const EmailAttachmentUpload({
    required this.filename,
    required this.mimeType,
    required this.bytes,
  });

  final String filename;
  final String mimeType;
  final Uint8List bytes;

  int get size => bytes.length;
}

class EmailMessage {
  const EmailMessage({
    required this.id,
    required this.threadId,
    required this.subject,
    required this.from,
    required this.to,
    required this.snippet,
    required this.body,
    required this.timestamp,
    required this.labelIds,
    this.cc = const <MailAddress>[],
    this.bcc = const <MailAddress>[],
    this.attachments = const <MailAttachment>[],
    this.folder = MailFolder.inbox,
    this.draftId,
    this.rfcMessageId,
    this.references,
    this.isDraft = false,
  });

  final String id;
  final String threadId;
  final String subject;
  final MailAddress from;
  final List<MailAddress> to;
  final List<MailAddress> cc;
  final List<MailAddress> bcc;
  final String snippet;
  final String body;
  final DateTime timestamp;
  final List<String> labelIds;
  final List<MailAttachment> attachments;
  final MailFolder folder;

  /// Gmail draft id when [isDraft] is true.
  final String? draftId;
  final String? rfcMessageId;
  final String? references;
  final bool isDraft;

  bool get isRead => !labelIds.contains('UNREAD');
  bool get isStarred => labelIds.contains('STARRED');
  bool get isInInbox => labelIds.contains('INBOX');
  bool get isInTrash => labelIds.contains('TRASH');
  bool get hasAttachments => attachments.isNotEmpty;

  String get displaySubject {
    final String value = subject.trim();
    return value.isEmpty ? '(No subject)' : value;
  }

  EmailMessage copyWith({
    String? id,
    String? threadId,
    String? subject,
    MailAddress? from,
    List<MailAddress>? to,
    List<MailAddress>? cc,
    List<MailAddress>? bcc,
    String? snippet,
    String? body,
    DateTime? timestamp,
    List<String>? labelIds,
    List<MailAttachment>? attachments,
    MailFolder? folder,
    String? draftId,
    String? rfcMessageId,
    String? references,
    bool? isDraft,
  }) {
    return EmailMessage(
      id: id ?? this.id,
      threadId: threadId ?? this.threadId,
      subject: subject ?? this.subject,
      from: from ?? this.from,
      to: to ?? this.to,
      cc: cc ?? this.cc,
      bcc: bcc ?? this.bcc,
      snippet: snippet ?? this.snippet,
      body: body ?? this.body,
      timestamp: timestamp ?? this.timestamp,
      labelIds: labelIds ?? this.labelIds,
      attachments: attachments ?? this.attachments,
      folder: folder ?? this.folder,
      draftId: draftId ?? this.draftId,
      rfcMessageId: rfcMessageId ?? this.rfcMessageId,
      references: references ?? this.references,
      isDraft: isDraft ?? this.isDraft,
    );
  }
}

class MailPage {
  const MailPage({required this.messages, this.nextPageToken});

  final List<EmailMessage> messages;
  final String? nextPageToken;

  bool get hasMore => nextPageToken != null && nextPageToken!.isNotEmpty;
}

class EmailDraft {
  const EmailDraft({
    required this.to,
    this.cc = '',
    this.bcc = '',
    required this.subject,
    required this.body,
    this.attachments = const <EmailAttachmentUpload>[],
    this.fromEmail,
    this.inReplyTo,
    this.references,
    this.threadId,
  });

  final String to;
  final String cc;
  final String bcc;
  final String subject;
  final String body;
  final List<EmailAttachmentUpload> attachments;
  final String? fromEmail;
  final String? inReplyTo;
  final String? references;
  final String? threadId;
}

class GmailProfile {
  const GmailProfile({
    required this.emailAddress,
    required this.messagesTotal,
    required this.threadsTotal,
    this.displayName,
  });

  final String emailAddress;
  final int messagesTotal;
  final int threadsTotal;
  final String? displayName;
}

class MailLabel {
  const MailLabel({
    required this.id,
    required this.name,
    required this.type,
    required this.messagesTotal,
    required this.messagesUnread,
  });

  final String id;
  final String name;
  final String type;
  final int messagesTotal;
  final int messagesUnread;

  bool get isSystem => type == 'system';

  String get displayName {
    if (name == 'CATEGORY_PERSONAL') return 'Primary';
    if (name == 'CATEGORY_SOCIAL') return 'Social';
    if (name == 'CATEGORY_PROMOTIONS') return 'Promotions';
    if (name == 'CATEGORY_UPDATES') return 'Updates';
    if (name == 'CATEGORY_FORUMS') return 'Forums';
    return name;
  }

  factory MailLabel.fromJson(Map<String, dynamic> json) {
    return MailLabel(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      type: (json['type'] ?? 'user').toString(),
      messagesTotal: _asInt(json['messagesTotal']),
      messagesUnread: _asInt(json['messagesUnread']),
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}
