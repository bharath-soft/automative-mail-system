import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/errors/app_exception.dart';
import '../models/scheduled_email.dart';
import 'supabase_repository_utils.dart';

abstract class ScheduleRepository {
  Future<List<ScheduledEmail>> fetchAll();
  Future<ScheduledEmail> create(ScheduledEmailDraft draft);
  Future<ScheduledEmail> update(String id, ScheduledEmailDraft draft);
  Future<ScheduledEmail> updateStatus(String id, ScheduledEmailStatus status);
  Future<ScheduledEmail> retry(String id);
  Future<void> delete(String id);
}

class SupabaseScheduleRepository implements ScheduleRepository {
  SupabaseScheduleRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<ScheduledEmail>> fetchAll() async {
    try {
      final String userId = requireUserId(_client);
      final List<dynamic> rows = await _client
          .from('scheduled_emails')
          .select('*')
          .eq('user_id', userId)
          .order('scheduled_at', ascending: false);
      return rows
          .whereType<Map>()
          .map((Map row) =>
              ScheduledEmail.fromMap(Map<String, dynamic>.from(row)))
          .toList(growable: false);
    } catch (error) {
      throw mapBackendError(error, action: 'load scheduled emails');
    }
  }

  @override
  Future<ScheduledEmail> create(ScheduledEmailDraft draft) async {
    try {
      final String userId = requireUserId(_client);
      final Map<String, dynamic> row = await _client
          .from('scheduled_emails')
          .insert(<String, dynamic>{
            'user_id': userId,
            'recipient_email': draft.recipientEmail,
            'cc': draft.cc,
            'bcc': draft.bcc,
            'subject': draft.subject,
            'body': draft.body,
            'attachments': draft.attachments,
            'scheduled_at': draft.scheduledAt.toUtc().toIso8601String(),
            'timezone': draft.timezone,
            'status': ScheduledEmailStatus.scheduled.value,
          })
          .select()
          .single();
      return ScheduledEmail.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'schedule this email');
    }
  }

  @override
  Future<ScheduledEmail> update(String id, ScheduledEmailDraft draft) async {
    try {
      final String userId = requireUserId(_client);
      final Map<String, dynamic>? row = await _client
          .from('scheduled_emails')
          .update(<String, dynamic>{
            'recipient_email': draft.recipientEmail,
            'cc': draft.cc,
            'bcc': draft.bcc,
            'subject': draft.subject,
            'body': draft.body,
            'attachments': draft.attachments,
            'scheduled_at': draft.scheduledAt.toUtc().toIso8601String(),
            'timezone': draft.timezone,
          })
          .eq('id', id)
          .eq('user_id', userId)
          .eq('status', ScheduledEmailStatus.scheduled.value)
          .select()
          .maybeSingle();
      if (row == null) {
        throw const BackendException(
          'This email was already sent or cancelled and can no longer be edited. Refresh your schedule to see its status.',
          debugDetail: 'scheduled-email-not-pending',
        );
      }
      return ScheduledEmail.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'update this scheduled email');
    }
  }

  @override
  Future<ScheduledEmail> updateStatus(
    String id,
    ScheduledEmailStatus status,
  ) async {
    try {
      final String userId = requireUserId(_client);
      final Map<String, dynamic> row = await _client
          .from('scheduled_emails')
          .update(<String, dynamic>{
            'status': status.value,
            if (status == ScheduledEmailStatus.sent)
              'sent_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', id)
          .eq('user_id', userId)
          .select()
          .single();
      return ScheduledEmail.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'update this scheduled email');
    }
  }

  @override
  Future<ScheduledEmail> retry(String id) async {
    try {
      requireUserId(_client);
      final dynamic row = await _client.rpc<dynamic>(
        'retry_scheduled_email',
        params: <String, dynamic>{'p_id': id},
      );
      final dynamic first = row is List && row.isNotEmpty ? row.first : row;
      if (first is! Map) {
        throw StateError('Scheduled email was not returned');
      }
      return ScheduledEmail.fromMap(Map<String, dynamic>.from(first));
    } catch (error) {
      if (error is PostgrestException && error.code == 'P0002') {
        throw const BackendException(
          'Only failed or cancelled scheduled emails can be retried. Refresh to see the latest status.',
          debugDetail: 'scheduled-email-not-retryable',
        );
      }
      throw mapBackendError(error, action: 'retry this scheduled email');
    }
  }

  @override
  Future<void> delete(String id) async {
    try {
      final String userId = requireUserId(_client);
      await _client
          .from('scheduled_emails')
          .delete()
          .eq('id', id)
          .eq('user_id', userId);
    } catch (error) {
      throw mapBackendError(error, action: 'delete this scheduled email');
    }
  }
}

class InMemoryScheduleRepository implements ScheduleRepository {
  final List<ScheduledEmail> _items = <ScheduledEmail>[];
  int _sequence = 0;
  int _attempts = 0;

  @override
  Future<List<ScheduledEmail>> fetchAll() async {
    final List<ScheduledEmail> copy = List<ScheduledEmail>.of(_items)
      ..sort((ScheduledEmail a, ScheduledEmail b) =>
          b.scheduledAt.compareTo(a.scheduledAt));
    return copy;
  }

  @override
  Future<ScheduledEmail> create(ScheduledEmailDraft draft) async {
    final ScheduledEmail item = ScheduledEmail(
      id: 'scheduled-${++_sequence}',
      recipientEmail: draft.recipientEmail,
      cc: draft.cc,
      bcc: draft.bcc,
      subject: draft.subject,
      body: draft.body,
      attachments: draft.attachments,
      scheduledAt: draft.scheduledAt,
      timezone: draft.timezone,
      status: ScheduledEmailStatus.scheduled,
      createdAt: DateTime.now(),
    );
    _items.add(item);
    return item;
  }

  @override
  Future<ScheduledEmail> update(String id, ScheduledEmailDraft draft) async {
    final int index = _items.indexWhere((ScheduledEmail e) => e.id == id);
    if (index == -1) throw StateError('Scheduled email not found');
    final ScheduledEmail current = _items[index];
    if (current.status != ScheduledEmailStatus.scheduled) {
      throw Exception('This email is no longer pending.');
    }
    final ScheduledEmail updated = _copy(
      current,
      recipientEmail: draft.recipientEmail,
      cc: draft.cc,
      bcc: draft.bcc,
      subject: draft.subject,
      body: draft.body,
      attachments: draft.attachments,
      scheduledAt: draft.scheduledAt,
      timezone: draft.timezone,
      clearNextAttempt: true,
    );
    _items[index] = updated;
    return updated;
  }

  @override
  Future<ScheduledEmail> updateStatus(
    String id,
    ScheduledEmailStatus status,
  ) async {
    final int index = _items.indexWhere((ScheduledEmail e) => e.id == id);
    if (index == -1) {
      throw StateError('Scheduled email not found');
    }
    final ScheduledEmail current = _items[index];
    final ScheduledEmail updated = _copy(
      current,
      status: status,
      sentAt: status == ScheduledEmailStatus.sent
          ? DateTime.now()
          : current.sentAt,
      clearNextAttempt: status == ScheduledEmailStatus.cancelled,
    );
    _items[index] = updated;
    return updated;
  }

  @override
  Future<ScheduledEmail> retry(String id) async {
    final int index = _items.indexWhere((ScheduledEmail e) => e.id == id);
    if (index == -1) throw StateError('Scheduled email not found');
    final ScheduledEmail current = _items[index];
    if (!current.canRetry) {
      throw Exception('Only failed or cancelled scheduled emails can be retried.');
    }
    final DateTime now = DateTime.now();
    final DateTime scheduled = current.scheduledAt.isBefore(now)
        ? now
        : current.scheduledAt;
    final ScheduledEmail updated = _copy(
      current,
      status: ScheduledEmailStatus.scheduled,
      attempts: 0,
      clearLastAttempt: true,
      clearNextAttempt: true,
      clearError: true,
      clearSentAt: true,
      clearGmailMessageId: true,
      scheduledAt: scheduled,
    );
    _items[index] = updated;
    return updated;
  }

  @override
  Future<void> delete(String id) async {
    _items.removeWhere((ScheduledEmail e) => e.id == id);
  }

  /// Test helper that simulates a delivery attempt by the backend engine.
  ScheduledEmail simulateAttempt(
    String id, {
    required ScheduledEmailStatus status,
    String? errorMessage,
    Duration retryDelay = const Duration(minutes: 1),
  }) {
    final int index = _items.indexWhere((ScheduledEmail e) => e.id == id);
    if (index == -1) throw StateError('Scheduled email not found');
    final ScheduledEmail current = _items[index];
    final DateTime now = DateTime.now();
    final ScheduledEmail updated = _copy(
      current,
      status: status,
      attempts: current.attempts + 1,
      lastAttemptAt: now,
      errorMessage: errorMessage,
      clearError: status == ScheduledEmailStatus.sent,
      nextAttemptAt: status == ScheduledEmailStatus.scheduled
          ? now.add(retryDelay)
          : null,
      clearNextAttempt: status != ScheduledEmailStatus.scheduled,
      sentAt: status == ScheduledEmailStatus.sent ? now : current.sentAt,
      gmailMessageId: status == ScheduledEmailStatus.sent
          ? 'gmail-${++_attempts}'
          : current.gmailMessageId,
    );
    _items[index] = updated;
    return updated;
  }

  static ScheduledEmail _copy(
    ScheduledEmail current, {
    String? recipientEmail,
    String? cc,
    String? bcc,
    String? subject,
    String? body,
    List<Map<String, dynamic>>? attachments,
    DateTime? scheduledAt,
    String? timezone,
    ScheduledEmailStatus? status,
    int? attempts,
    DateTime? lastAttemptAt,
    DateTime? nextAttemptAt,
    bool clearLastAttempt = false,
    bool clearNextAttempt = false,
    String? errorMessage,
    bool clearError = false,
    DateTime? sentAt,
    bool clearSentAt = false,
    String? gmailMessageId,
    bool clearGmailMessageId = false,
  }) {
    return ScheduledEmail(
      id: current.id,
      recipientEmail: recipientEmail ?? current.recipientEmail,
      cc: cc ?? current.cc,
      bcc: bcc ?? current.bcc,
      subject: subject ?? current.subject,
      body: body ?? current.body,
      attachments: attachments ?? current.attachments,
      scheduledAt: scheduledAt ?? current.scheduledAt,
      timezone: timezone ?? current.timezone,
      status: status ?? current.status,
      gmailMessageId: clearGmailMessageId
          ? null
          : gmailMessageId ?? current.gmailMessageId,
      errorMessage:
          clearError ? null : errorMessage ?? current.errorMessage,
      sentAt: clearSentAt ? null : sentAt ?? current.sentAt,
      attempts: attempts ?? current.attempts,
      lastAttemptAt: clearLastAttempt
          ? null
          : lastAttemptAt ?? current.lastAttemptAt,
      nextAttemptAt: clearNextAttempt
          ? null
          : nextAttemptAt ?? current.nextAttemptAt,
      createdAt: current.createdAt,
    );
  }
}
