import 'dart:typed_data';

import '../core/errors/app_exception.dart';
import '../models/mail_models.dart';
import '../services/gmail_service.dart';
import 'gmail_repository.dart';

/// In-memory mailbox used only by the automated widget tests and local demo
/// fallback when the app is pumped without production services.
class InMemoryGmailRepository implements GmailRepository {
  InMemoryGmailRepository({String ownerEmail = 'anita.sharma@example.com'})
      : _ownerEmail = ownerEmail {
    _seed();
  }

  final String _ownerEmail;
  final List<EmailMessage> _messages = <EmailMessage>[];
  final List<MailLabel> _labels = <MailLabel>[
    const MailLabel(
      id: 'INBOX',
      name: 'INBOX',
      type: 'system',
      messagesTotal: 4,
      messagesUnread: 2,
    ),
    const MailLabel(
      id: 'STARRED',
      name: 'STARRED',
      type: 'system',
      messagesTotal: 1,
      messagesUnread: 0,
    ),
    const MailLabel(
      id: 'SENT',
      name: 'SENT',
      type: 'system',
      messagesTotal: 0,
      messagesUnread: 0,
    ),
  ];
  int _sequence = 100;

  void _seed() {
    final DateTime now = DateTime.now();
    _messages.addAll(<EmailMessage>[
      EmailMessage(
        id: 'demo-1',
        threadId: 'thread-1',
        subject: 'Project review meeting',
        from: const MailAddress(
          email: 'priya@example.com',
          name: 'Priya Sharma',
        ),
        to: <MailAddress>[MailAddress(email: _ownerEmail, name: 'Anita Sharma')],
        snippet: 'Hi, can we meet tomorrow to review the project progress?',
        body: 'Hi Anita,\n\nCan we meet tomorrow at 11:00 AM to review the '
            'project progress? I have shared the updated milestone deck.\n\n'
            'Thanks,\nPriya',
        timestamp: now.subtract(const Duration(hours: 2)),
        labelIds: const <String>['INBOX', 'UNREAD'],
        folder: MailFolder.inbox,
      ),
      EmailMessage(
        id: 'demo-2',
        threadId: 'thread-2',
        subject: 'Symposium registration update',
        from: const MailAddress(
          email: 'office@example.edu',
          name: 'College Office',
        ),
        to: <MailAddress>[MailAddress(email: _ownerEmail, name: 'Anita Sharma')],
        snippet:
            'The registration deadline has been extended. Please complete your registration.',
        body: 'The registration deadline for the national symposium has been '
            'extended to 28 December. Please complete your registration on the '
            'student portal.',
        timestamp: now.subtract(const Duration(hours: 5)),
        labelIds: const <String>['INBOX', 'CATEGORY_UPDATES'],
        folder: MailFolder.inbox,
      ),
      EmailMessage(
        id: 'demo-3',
        threadId: 'thread-3',
        subject: 'Internship opportunity',
        from: const MailAddress(
          email: 'arun@example.com',
          name: 'Arun Kumar',
        ),
        to: <MailAddress>[MailAddress(email: _ownerEmail, name: 'Anita Sharma')],
        snippet: 'Sharing the internship details for your reference.',
        body: 'Hello,\n\nSharing the internship details for your reference. '
            'The application closes next Friday.\n\nBest,\nArun',
        timestamp: now.subtract(const Duration(days: 1, hours: 3)),
        labelIds: const <String>['INBOX', 'STARRED'],
        folder: MailFolder.inbox,
      ),
      EmailMessage(
        id: 'demo-4',
        threadId: 'thread-4',
        subject: 'Your weekly developer digest',
        from: const MailAddress(
          email: 'noreply@github.com',
          name: 'GitHub',
        ),
        to: <MailAddress>[MailAddress(email: _ownerEmail, name: 'Anita Sharma')],
        snippet: 'Here are updates from repositories you follow.',
        body: 'Here are updates from repositories you follow this week, '
            'including pull requests, issues and releases.',
        timestamp: now.subtract(const Duration(days: 2)),
        labelIds: const <String>['INBOX', 'CATEGORY_PROMOTIONS'],
        folder: MailFolder.inbox,
      ),
      EmailMessage(
        id: 'demo-5',
        threadId: 'thread-5',
        subject: 'Welcome to AutoMail',
        from: MailAddress(email: _ownerEmail, name: 'Anita Sharma'),
        to: const <MailAddress>[
          MailAddress(email: 'priya@example.com', name: 'Priya Sharma'),
        ],
        snippet: 'Glad to start using AutoMail for a calmer inbox.',
        body: 'Glad to start using AutoMail for a calmer inbox.',
        timestamp: now.subtract(const Duration(days: 3)),
        labelIds: const <String>['SENT'],
        folder: MailFolder.sent,
      ),
    ]);
  }

  List<EmailMessage> _inFolder(MailFolder folder, String? labelId) {
    switch (folder) {
      case MailFolder.inbox:
        return _messages
            .where((EmailMessage m) => m.labelIds.contains('INBOX'))
            .toList();
      case MailFolder.starred:
        return _messages
            .where((EmailMessage m) => m.labelIds.contains('STARRED'))
            .toList();
      case MailFolder.sent:
        return _messages
            .where((EmailMessage m) => m.labelIds.contains('SENT'))
            .toList();
      case MailFolder.drafts:
        return _messages.where((EmailMessage m) => m.isDraft).toList();
      case MailFolder.allMail:
        return _messages
            .where((EmailMessage m) =>
                !m.labelIds.contains('TRASH') && !m.labelIds.contains('SPAM'))
            .toList();
      case MailFolder.spam:
        return _messages
            .where((EmailMessage m) => m.labelIds.contains('SPAM'))
            .toList();
      case MailFolder.trash:
        return _messages
            .where((EmailMessage m) => m.labelIds.contains('TRASH'))
            .toList();
      case MailFolder.label:
        return _messages
            .where((EmailMessage m) =>
                labelId != null && m.labelIds.contains(labelId))
            .toList();
    }
  }

  @override
  Future<GmailProfile> getProfile() async {
    return GmailProfile(
      emailAddress: _ownerEmail,
      messagesTotal: _messages.length,
      threadsTotal: _messages.map((EmailMessage m) => m.threadId).toSet().length,
      displayName: 'Anita Sharma',
    );
  }

  @override
  Future<List<MailLabel>> listLabels() async {
    int total(String label) =>
        _messages.where((EmailMessage m) => m.labelIds.contains(label)).length;
    int unread(String label) => _messages
        .where((EmailMessage m) =>
            m.labelIds.contains(label) && !m.isRead)
        .length;
    final List<MailLabel> system = <MailLabel>[
      MailLabel(
        id: 'INBOX',
        name: 'INBOX',
        type: 'system',
        messagesTotal: total('INBOX'),
        messagesUnread: unread('INBOX'),
      ),
      MailLabel(
        id: 'STARRED',
        name: 'STARRED',
        type: 'system',
        messagesTotal: total('STARRED'),
        messagesUnread: unread('STARRED'),
      ),
      MailLabel(
        id: 'SENT',
        name: 'SENT',
        type: 'system',
        messagesTotal: total('SENT'),
        messagesUnread: 0,
      ),
      MailLabel(
        id: 'DRAFT',
        name: 'DRAFT',
        type: 'system',
        messagesTotal: _messages.where((EmailMessage m) => m.isDraft).length,
        messagesUnread: 0,
      ),
      MailLabel(
        id: 'TRASH',
        name: 'TRASH',
        type: 'system',
        messagesTotal: total('TRASH'),
        messagesUnread: 0,
      ),
    ];
    final List<MailLabel> custom = _labels
        .where((MailLabel label) =>
            label.id != 'INBOX' && label.id != 'STARRED' && label.id != 'SENT')
        .toList(growable: false);
    return List<MailLabel>.unmodifiable(<MailLabel>[...system, ...custom]);
  }

  @override
  Future<MailLabel> createLabel(String name) async {
    final String id = 'Label_${++_sequence}';
    final MailLabel label = MailLabel(
      id: id,
      name: name,
      type: 'user',
      messagesTotal: 0,
      messagesUnread: 0,
    );
    _labels.add(label);
    return label;
  }

  @override
  Future<void> deleteLabel(String labelId) async {
    _labels.removeWhere((MailLabel label) => label.id == labelId);
  }

  @override
  Future<MailPage> listMessages({
    MailFolder folder = MailFolder.inbox,
    String? labelId,
    String query = '',
    int maxResults = GmailService.defaultPageSize,
    String? pageToken,
    bool includeSpamTrash = false,
  }) async {
    final String normalized = query.toLowerCase().trim();
    Iterable<EmailMessage> items = _inFolder(folder, labelId);
    if (normalized.contains('is:unread')) {
      items = items.where((EmailMessage m) => !m.isRead);
    }
    if (normalized.contains('is:starred')) {
      items = items.where((EmailMessage m) => m.isStarred);
    }
    final String textQuery = normalized
        .replaceAll('is:unread', '')
        .replaceAll('is:starred', '')
        .trim();
    if (textQuery.isNotEmpty) {
      items = items.where((EmailMessage m) {
        return '${m.subject} ${m.snippet} ${m.body} ${m.from.name} ${m.from.email}'
            .toLowerCase()
            .contains(textQuery);
      });
    }
    List<EmailMessage> sorted = items.toList()
      ..sort((EmailMessage a, EmailMessage b) =>
          b.timestamp.compareTo(a.timestamp));
    final int offset = int.tryParse(pageToken ?? '') ?? 0;
    final int end = (offset + maxResults).clamp(0, sorted.length);
    final List<EmailMessage> page = offset >= sorted.length
        ? const <EmailMessage>[]
        : sorted.sublist(offset, end);
    return MailPage(
      messages: page,
      nextPageToken: end < sorted.length ? '$end' : null,
    );
  }

  @override
  Future<MailPage> listDrafts({
    int maxResults = GmailService.defaultPageSize,
    String? pageToken,
    String query = '',
  }) {
    return listMessages(
      folder: MailFolder.drafts,
      query: query,
      maxResults: maxResults,
      pageToken: pageToken,
    );
  }

  @override
  Future<EmailMessage> getMessage(
    String id, {
    String? threadHint,
    MailFolder? folderOverride,
  }) async {
    final int index = _messages.indexWhere((EmailMessage m) => m.id == id);
    if (index == -1) {
      throw const GmailApiException(
        'That email could not be found.',
        kind: GmailErrorKind.notFound,
      );
    }
    return _messages[index];
  }

  @override
  Future<EmailMessage> modifyMessage(
    String id, {
    List<String> addLabelIds = const <String>[],
    List<String> removeLabelIds = const <String>[],
    String? threadHint,
    MailFolder? folderOverride,
  }) async {
    final int index = _messages.indexWhere((EmailMessage m) => m.id == id);
    if (index == -1) {
      throw const GmailApiException(
        'That email could not be found.',
        kind: GmailErrorKind.notFound,
      );
    }
    final Set<String> labels = _messages[index].labelIds.toSet();
    labels.addAll(addLabelIds);
    labels.removeAll(removeLabelIds);
    final EmailMessage updated =
        _messages[index].copyWith(labelIds: labels.toList(growable: false));
    _messages[index] = updated;
    return updated;
  }

  @override
  Future<void> trashMessage(String id) async {
    final int index = _messages.indexWhere((EmailMessage m) => m.id == id);
    if (index == -1) return;
    final Set<String> labels = _messages[index].labelIds.toSet()
      ..remove('INBOX')
      ..add('TRASH');
    _messages[index] = _messages[index].copyWith(labelIds: labels.toList());
  }

  @override
  Future<void> untrashMessage(String id) async {
    final int index = _messages.indexWhere((EmailMessage m) => m.id == id);
    if (index == -1) return;
    final Set<String> labels = _messages[index].labelIds.toSet()
      ..remove('TRASH')
      ..add('INBOX');
    _messages[index] = _messages[index].copyWith(labelIds: labels.toList());
  }

  @override
  Future<void> deleteMessage(String id) async {
    _messages.removeWhere((EmailMessage m) => m.id == id);
  }

  @override
  Future<Uint8List> getAttachment({
    required String messageId,
    required String attachmentId,
  }) async {
    return Uint8List.fromList('Demo attachment content'.codeUnits);
  }

  @override
  Future<String> sendEmail(EmailDraft draft) async {
    final String id = 'sent-${++_sequence}';
    _messages.add(
      EmailMessage(
        id: id,
        threadId: draft.threadId ?? 'thread-$id',
        subject: draft.subject,
        from: MailAddress(email: _ownerEmail, name: 'Anita Sharma'),
        to: MailAddress.parseList(draft.to),
        cc: MailAddress.parseList(draft.cc),
        bcc: MailAddress.parseList(draft.bcc),
        snippet: draft.body.replaceAll(RegExp(r'\s+'), ' ').trim(),
        body: draft.body,
        timestamp: DateTime.now(),
        labelIds: const <String>['SENT'],
        folder: MailFolder.sent,
        attachments: draft.attachments
            .map((EmailAttachmentUpload a) => MailAttachment(
                  filename: a.filename,
                  mimeType: a.mimeType,
                  size: a.size,
                ))
            .toList(growable: false),
      ),
    );
    return id;
  }

  @override
  Future<String> saveDraft(EmailDraft draft) async {
    final String draftId = 'draft-${++_sequence}';
    final String messageId = 'msg-${++_sequence}';
    _messages.add(
      EmailMessage(
        id: messageId,
        threadId: draft.threadId ?? 'thread-$messageId',
        subject: draft.subject,
        from: MailAddress(email: _ownerEmail, name: 'Anita Sharma'),
        to: MailAddress.parseList(draft.to),
        cc: MailAddress.parseList(draft.cc),
        bcc: MailAddress.parseList(draft.bcc),
        snippet: draft.body.replaceAll(RegExp(r'\s+'), ' ').trim(),
        body: draft.body,
        timestamp: DateTime.now(),
        labelIds: const <String>['DRAFT'],
        folder: MailFolder.drafts,
        isDraft: true,
        draftId: draftId,
      ),
    );
    return draftId;
  }

  @override
  Future<void> updateDraft(String draftId, EmailDraft draft) async {
    final int index = _messages.indexWhere(
      (EmailMessage m) => m.draftId == draftId,
    );
    if (index == -1) {
      throw const GmailApiException(
        'That draft could not be found.',
        kind: GmailErrorKind.notFound,
      );
    }
    _messages[index] = _messages[index].copyWith(
      subject: draft.subject,
      body: draft.body,
      snippet: draft.body.replaceAll(RegExp(r'\s+'), ' ').trim(),
      to: MailAddress.parseList(draft.to),
      cc: MailAddress.parseList(draft.cc),
      bcc: MailAddress.parseList(draft.bcc),
      timestamp: DateTime.now(),
    );
  }

  @override
  Future<void> deleteDraft(String draftId) async {
    _messages.removeWhere((EmailMessage m) => m.draftId == draftId);
  }
}
