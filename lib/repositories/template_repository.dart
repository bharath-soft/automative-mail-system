import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/template_models.dart';
import 'supabase_repository_utils.dart';

abstract class EmailTemplateRepository {
  Future<List<EmailTemplate>> fetchAll();
  Future<EmailTemplate> create(EmailTemplateDraft draft);
  Future<EmailTemplate> update(String id, EmailTemplateDraft draft);
  Future<void> delete(String id);
}

class SupabaseEmailTemplateRepository implements EmailTemplateRepository {
  SupabaseEmailTemplateRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<EmailTemplate>> fetchAll() async {
    try {
      final String userId = requireUserId(_client);
      final List<dynamic> rows = await _client
          .from('email_templates')
          .select('*')
          .eq('user_id', userId)
          .order('created_at', ascending: true);
      return rows
          .whereType<Map>()
          .map((Map row) =>
              EmailTemplate.fromMap(Map<String, dynamic>.from(row)))
          .toList(growable: false);
    } catch (error) {
      throw mapBackendError(error, action: 'load templates');
    }
  }

  @override
  Future<EmailTemplate> create(EmailTemplateDraft draft) async {
    try {
      final String userId = requireUserId(_client);
      final Map<String, dynamic> row = await _client
          .from('email_templates')
          .insert(<String, dynamic>{
            'user_id': userId,
            'name': draft.name,
            'subject': draft.subject,
            'body': draft.body,
          })
          .select()
          .single();
      return EmailTemplate.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'save this template');
    }
  }

  @override
  Future<EmailTemplate> update(String id, EmailTemplateDraft draft) async {
    try {
      final String userId = requireUserId(_client);
      final Map<String, dynamic> row = await _client
          .from('email_templates')
          .update(<String, dynamic>{
            'name': draft.name,
            'subject': draft.subject,
            'body': draft.body,
          })
          .eq('id', id)
          .eq('user_id', userId)
          .select()
          .single();
      return EmailTemplate.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'update this template');
    }
  }

  @override
  Future<void> delete(String id) async {
    try {
      final String userId = requireUserId(_client);
      await _client
          .from('email_templates')
          .delete()
          .eq('id', id)
          .eq('user_id', userId);
    } catch (error) {
      throw mapBackendError(error, action: 'delete this template');
    }
  }
}

class InMemoryEmailTemplateRepository implements EmailTemplateRepository {
  final List<EmailTemplate> _items = <EmailTemplate>[];
  int _sequence = 0;

  InMemoryEmailTemplateRepository({bool seedDefaults = true}) {
    if (seedDefaults) {
      final DateTime now = DateTime.now();
      _items.addAll(<EmailTemplate>[
        EmailTemplate(
          id: 'tpl-1',
          name: 'Internship application',
          subject: 'Application for Internship',
          body: 'Dear Sir/Madam,\n\nI am writing to express my interest in '
              'the internship opportunity. Please find my details attached.\n\n'
              'Thank you.',
          createdAt: now,
          updatedAt: now,
        ),
        EmailTemplate(
          id: 'tpl-2',
          name: 'Meeting request',
          subject: 'Request for a Meeting',
          body: 'Hello,\n\nI would like to request a meeting to discuss the '
              'following topic. Please let me know your availability.\n\n'
              'Regards,',
          createdAt: now,
          updatedAt: now,
        ),
        EmailTemplate(
          id: 'tpl-3',
          name: 'Leave request',
          subject: 'Leave Request',
          body: 'Dear Sir/Madam,\n\nI kindly request leave for the mentioned '
              'date due to personal reasons.\n\nThank you.',
          createdAt: now,
          updatedAt: now,
        ),
      ]);
      _sequence = 3;
    }
  }

  @override
  Future<List<EmailTemplate>> fetchAll() async =>
      List<EmailTemplate>.unmodifiable(_items);

  @override
  Future<EmailTemplate> create(EmailTemplateDraft draft) async {
    final DateTime now = DateTime.now();
    final EmailTemplate template = EmailTemplate(
      id: 'tpl-${++_sequence}',
      name: draft.name,
      subject: draft.subject,
      body: draft.body,
      createdAt: now,
      updatedAt: now,
    );
    _items.add(template);
    return template;
  }

  @override
  Future<EmailTemplate> update(String id, EmailTemplateDraft draft) async {
    final int index = _items.indexWhere((EmailTemplate t) => t.id == id);
    if (index == -1) throw StateError('Template not found');
    final EmailTemplate current = _items[index];
    final EmailTemplate updated = EmailTemplate(
      id: current.id,
      name: draft.name,
      subject: draft.subject,
      body: draft.body,
      createdAt: current.createdAt,
      updatedAt: DateTime.now(),
    );
    _items[index] = updated;
    return updated;
  }

  @override
  Future<void> delete(String id) async {
    _items.removeWhere((EmailTemplate t) => t.id == id);
  }
}
