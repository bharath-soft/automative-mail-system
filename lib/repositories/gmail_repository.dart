import 'dart:typed_data';

import '../models/mail_models.dart';
import '../services/gmail_service.dart';

/// Repository boundary for mailbox operations.
///
/// Production uses [GmailApiRepository] backed by the real Gmail API; widget
/// tests can substitute an in-memory implementation.
abstract class GmailRepository {
  Future<GmailProfile> getProfile();

  Future<List<MailLabel>> listLabels();
  Future<MailLabel> createLabel(String name);
  Future<void> deleteLabel(String labelId);

  Future<MailPage> listMessages({
    MailFolder folder = MailFolder.inbox,
    String? labelId,
    String query = '',
    int maxResults = GmailService.defaultPageSize,
    String? pageToken,
    bool includeSpamTrash = false,
  });

  Future<MailPage> listDrafts({
    int maxResults = GmailService.defaultPageSize,
    String? pageToken,
    String query = '',
  });

  Future<EmailMessage> getMessage(
    String id, {
    String? threadHint,
    MailFolder? folderOverride,
  });

  Future<EmailMessage> modifyMessage(
    String id, {
    List<String> addLabelIds = const <String>[],
    List<String> removeLabelIds = const <String>[],
    String? threadHint,
    MailFolder? folderOverride,
  });

  Future<void> trashMessage(String id);
  Future<void> untrashMessage(String id);
  Future<void> deleteMessage(String id);

  Future<Uint8List> getAttachment({
    required String messageId,
    required String attachmentId,
  });

  Future<String> sendEmail(EmailDraft draft);
  Future<String> saveDraft(EmailDraft draft);
  Future<void> updateDraft(String draftId, EmailDraft draft);
  Future<void> deleteDraft(String draftId);
}

class GmailApiRepository implements GmailRepository {
  GmailApiRepository(this._service);

  final GmailService _service;

  @override
  Future<GmailProfile> getProfile() => _service.getProfile();

  @override
  Future<List<MailLabel>> listLabels() => _service.listLabels();

  @override
  Future<MailLabel> createLabel(String name) => _service.createLabel(name);

  @override
  Future<void> deleteLabel(String labelId) => _service.deleteLabel(labelId);

  @override
  Future<MailPage> listMessages({
    MailFolder folder = MailFolder.inbox,
    String? labelId,
    String query = '',
    int maxResults = GmailService.defaultPageSize,
    String? pageToken,
    bool includeSpamTrash = false,
  }) {
    return _service.listMessages(
      folder: folder,
      labelId: labelId,
      query: query,
      maxResults: maxResults,
      pageToken: pageToken,
      includeSpamTrash: includeSpamTrash,
    );
  }

  @override
  Future<MailPage> listDrafts({
    int maxResults = GmailService.defaultPageSize,
    String? pageToken,
    String query = '',
  }) {
    return _service.listDrafts(
      maxResults: maxResults,
      pageToken: pageToken,
      query: query,
    );
  }

  @override
  Future<EmailMessage> getMessage(
    String id, {
    String? threadHint,
    MailFolder? folderOverride,
  }) {
    return _service.getMessage(
      id,
      threadHint: threadHint,
      folderOverride: folderOverride,
    );
  }

  @override
  Future<EmailMessage> modifyMessage(
    String id, {
    List<String> addLabelIds = const <String>[],
    List<String> removeLabelIds = const <String>[],
    String? threadHint,
    MailFolder? folderOverride,
  }) {
    return _service.modifyMessage(
      id,
      addLabelIds: addLabelIds,
      removeLabelIds: removeLabelIds,
      threadHint: threadHint,
      folderOverride: folderOverride,
    );
  }

  @override
  Future<void> trashMessage(String id) => _service.trashMessage(id);

  @override
  Future<void> untrashMessage(String id) => _service.untrashMessage(id);

  @override
  Future<void> deleteMessage(String id) => _service.deleteMessage(id);

  @override
  Future<Uint8List> getAttachment({
    required String messageId,
    required String attachmentId,
  }) {
    return _service.getAttachment(
      messageId: messageId,
      attachmentId: attachmentId,
    );
  }

  @override
  Future<String> sendEmail(EmailDraft draft) => _service.sendEmail(draft);

  @override
  Future<String> saveDraft(EmailDraft draft) => _service.saveDraft(draft);

  @override
  Future<void> updateDraft(String draftId, EmailDraft draft) =>
      _service.updateDraft(draftId, draft);

  @override
  Future<void> deleteDraft(String draftId) => _service.deleteDraft(draftId);
}
