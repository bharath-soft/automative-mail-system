import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/automation_models.dart';
import 'supabase_repository_utils.dart';

abstract class AutomationRepository {
  Future<AutomationState> fetchState();
  Future<AutoReplyTemplate> createTemplate(AutoReplyTemplateDraft draft);
  Future<AutoReplyTemplate> updateTemplate(
    String id,
    AutoReplyTemplateDraft draft,
  );
  Future<void> deleteTemplate(String id);
  Future<AutomationRule> createRule(AutomationRuleDraft draft);
  Future<AutomationRule> updateRule(String id, AutomationRuleDraft draft);
  Future<void> deleteRule(String id);
}

class SupabaseAutomationRepository implements AutomationRepository {
  SupabaseAutomationRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<AutomationState> fetchState() async {
    try {
      final String userId = requireUserId(_client);
      List<AutoReplyTemplate> templates = await _fetchTemplates(userId);
      if (templates.isEmpty) {
        await createTemplate(const AutoReplyTemplateDraft(
          name: 'Out of office',
          subject: 'Thanks for your email',
          body: 'Thank you for your email. I am currently unavailable and will '
              'respond as soon as possible.',
          isActive: false,
        ));
        templates = await _fetchTemplates(userId);
      }
      final List<dynamic> ruleRows = await _client
          .from('email_automation_rules')
          .select('*')
          .eq('user_id', userId)
          .order('created_at', ascending: true);
      final List<dynamic> historyRows = await _client
          .from('auto_reply_history')
          .select('*')
          .eq('user_id', userId)
          .order('replied_at', ascending: false)
          .limit(20);
      final List<dynamic> ruleRunRows = await _client
          .from('automation_rule_runs')
          .select('*')
          .eq('user_id', userId)
          .order('executed_at', ascending: false)
          .limit(30);
      return AutomationState(
        templates: templates,
        rules: ruleRows
            .whereType<Map>()
            .map((Map row) =>
                AutomationRule.fromMap(Map<String, dynamic>.from(row)))
            .toList(growable: false),
        history: historyRows
            .whereType<Map>()
            .map((Map row) =>
                AutoReplyHistoryEntry.fromMap(Map<String, dynamic>.from(row)))
            .toList(growable: false),
        ruleRuns: ruleRunRows
            .whereType<Map>()
            .map((Map row) =>
                AutomationRuleRun.fromMap(Map<String, dynamic>.from(row)))
            .toList(growable: false),
      );
    } catch (error) {
      throw mapBackendError(error, action: 'load automation settings');
    }
  }

  Future<List<AutoReplyTemplate>> _fetchTemplates(String userId) async {
    final List<dynamic> rows = await _client
        .from('auto_reply_templates')
        .select('*')
        .eq('user_id', userId)
        .order('created_at', ascending: true);
    return rows
        .whereType<Map>()
        .map((Map row) =>
            AutoReplyTemplate.fromMap(Map<String, dynamic>.from(row)))
        .toList(growable: false);
  }

  @override
  Future<AutoReplyTemplate> createTemplate(AutoReplyTemplateDraft draft) async {
    try {
      final String userId = requireUserId(_client);
      final Map<String, dynamic> row = await _client
          .from('auto_reply_templates')
          .insert(<String, dynamic>{
            'user_id': userId,
            'name': draft.name,
            'subject': draft.subject,
            'body': draft.body,
            'is_active': draft.isActive,
            'start_at': draft.startAt?.toUtc().toIso8601String(),
            'end_at': draft.endAt?.toUtc().toIso8601String(),
            'conditions': draft.conditions,
          })
          .select()
          .single();
      return AutoReplyTemplate.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'create this auto-reply template');
    }
  }

  @override
  Future<AutoReplyTemplate> updateTemplate(
    String id,
    AutoReplyTemplateDraft draft,
  ) async {
    try {
      final String userId = requireUserId(_client);
      if (draft.isActive) {
        await _client
            .from('auto_reply_templates')
            .update(<String, dynamic>{'is_active': false})
            .eq('user_id', userId)
            .neq('id', id);
      }
      final Map<String, dynamic> row = await _client
          .from('auto_reply_templates')
          .update(<String, dynamic>{
            'name': draft.name,
            'subject': draft.subject,
            'body': draft.body,
            'is_active': draft.isActive,
            'start_at': draft.startAt?.toUtc().toIso8601String(),
            'end_at': draft.endAt?.toUtc().toIso8601String(),
            'conditions': draft.conditions,
          })
          .eq('id', id)
          .eq('user_id', userId)
          .select()
          .single();
      return AutoReplyTemplate.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'save this auto-reply template');
    }
  }

  @override
  Future<void> deleteTemplate(String id) async {
    try {
      final String userId = requireUserId(_client);
      await _client
          .from('auto_reply_templates')
          .delete()
          .eq('id', id)
          .eq('user_id', userId);
    } catch (error) {
      throw mapBackendError(error, action: 'delete this auto-reply template');
    }
  }

  @override
  Future<AutomationRule> createRule(AutomationRuleDraft draft) async {
    try {
      final String userId = requireUserId(_client);
      final Map<String, dynamic> row = await _client
          .from('email_automation_rules')
          .insert(<String, dynamic>{
            'user_id': userId,
            'name': draft.name,
            'is_enabled': draft.isEnabled,
            'conditions': draft.conditions,
            'actions': draft.actions,
          })
          .select()
          .single();
      return AutomationRule.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'create this rule');
    }
  }

  @override
  Future<AutomationRule> updateRule(
    String id,
    AutomationRuleDraft draft,
  ) async {
    try {
      final String userId = requireUserId(_client);
      final Map<String, dynamic> row = await _client
          .from('email_automation_rules')
          .update(<String, dynamic>{
            'name': draft.name,
            'is_enabled': draft.isEnabled,
            'conditions': draft.conditions,
            'actions': draft.actions,
          })
          .eq('id', id)
          .eq('user_id', userId)
          .select()
          .single();
      return AutomationRule.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'save this rule');
    }
  }

  @override
  Future<void> deleteRule(String id) async {
    try {
      final String userId = requireUserId(_client);
      await _client
          .from('email_automation_rules')
          .delete()
          .eq('id', id)
          .eq('user_id', userId);
    } catch (error) {
      throw mapBackendError(error, action: 'delete this rule');
    }
  }
}

class InMemoryAutomationRepository implements AutomationRepository {
  final List<AutoReplyTemplate> _templates = <AutoReplyTemplate>[];
  final List<AutomationRule> _rules = <AutomationRule>[];
  final List<AutoReplyHistoryEntry> _history = <AutoReplyHistoryEntry>[];
  final List<AutomationRuleRun> _ruleRuns = <AutomationRuleRun>[];
  int _sequence = 0;

  InMemoryAutomationRepository() {
    final DateTime now = DateTime.now();
    _templates.add(AutoReplyTemplate(
      id: 'reply-1',
      name: 'Out of office',
      subject: 'Thanks for your email',
      body: 'Thank you for your email. I am currently unavailable and will '
          'respond as soon as possible.',
      isActive: false,
      conditions: const <String, dynamic>{},
      createdAt: now,
      updatedAt: now,
    ));
    _sequence = 1;
  }

  @override
  Future<AutomationState> fetchState() async {
    return AutomationState(
      templates: List<AutoReplyTemplate>.unmodifiable(_templates),
      rules: List<AutomationRule>.unmodifiable(_rules),
      history: List<AutoReplyHistoryEntry>.unmodifiable(_history),
      ruleRuns: List<AutomationRuleRun>.unmodifiable(_ruleRuns),
    );
  }

  /// Test helper: records a rule execution as the backend engine would.
  void addRuleRun(AutomationRuleRun run) => _ruleRuns.insert(0, run);

  /// Test helper: records an auto-reply history entry.
  void addHistory(AutoReplyHistoryEntry entry) => _history.insert(0, entry);

  @override
  Future<AutoReplyTemplate> createTemplate(AutoReplyTemplateDraft draft) async {
    final DateTime now = DateTime.now();
    final AutoReplyTemplate template = AutoReplyTemplate(
      id: 'reply-${++_sequence}',
      name: draft.name,
      subject: draft.subject,
      body: draft.body,
      isActive: draft.isActive,
      startAt: draft.startAt,
      endAt: draft.endAt,
      conditions: draft.conditions,
      createdAt: now,
      updatedAt: now,
    );
    if (draft.isActive) {
      for (int i = 0; i < _templates.length; i++) {
        _templates[i] = _copyTemplate(_templates[i], isActive: false);
      }
    }
    _templates.add(template);
    return template;
  }

  @override
  Future<AutoReplyTemplate> updateTemplate(
    String id,
    AutoReplyTemplateDraft draft,
  ) async {
    final int index = _templates.indexWhere((AutoReplyTemplate t) => t.id == id);
    if (index == -1) throw StateError('Auto-reply template not found');
    if (draft.isActive) {
      for (int i = 0; i < _templates.length; i++) {
        if (_templates[i].id != id) {
          _templates[i] = _copyTemplate(_templates[i], isActive: false);
        }
      }
    }
    final DateTime now = DateTime.now();
    final AutoReplyTemplate updated = AutoReplyTemplate(
      id: id,
      name: draft.name,
      subject: draft.subject,
      body: draft.body,
      isActive: draft.isActive,
      startAt: draft.startAt,
      endAt: draft.endAt,
      conditions: draft.conditions,
      createdAt: _templates[index].createdAt,
      updatedAt: now,
    );
    _templates[index] = updated;
    return updated;
  }

  AutoReplyTemplate _copyTemplate(
    AutoReplyTemplate template, {
    required bool isActive,
  }) {
    return AutoReplyTemplate(
      id: template.id,
      name: template.name,
      subject: template.subject,
      body: template.body,
      isActive: isActive,
      startAt: template.startAt,
      endAt: template.endAt,
      conditions: template.conditions,
      createdAt: template.createdAt,
      updatedAt: DateTime.now(),
    );
  }

  @override
  Future<void> deleteTemplate(String id) async {
    _templates.removeWhere((AutoReplyTemplate t) => t.id == id);
  }

  @override
  Future<AutomationRule> createRule(AutomationRuleDraft draft) async {
    final DateTime now = DateTime.now();
    final AutomationRule rule = AutomationRule(
      id: 'rule-${++_sequence}',
      name: draft.name,
      isEnabled: draft.isEnabled,
      conditions: draft.conditions,
      actions: draft.actions,
      matchCount: 0,
      createdAt: now,
      updatedAt: now,
    );
    _rules.add(rule);
    return rule;
  }

  @override
  Future<AutomationRule> updateRule(
    String id,
    AutomationRuleDraft draft,
  ) async {
    final int index = _rules.indexWhere((AutomationRule r) => r.id == id);
    if (index == -1) throw StateError('Rule not found');
    final AutomationRule current = _rules[index];
    final AutomationRule updated = AutomationRule(
      id: id,
      name: draft.name,
      isEnabled: draft.isEnabled,
      conditions: draft.conditions,
      actions: draft.actions,
      matchCount: current.matchCount,
      lastMatchedAt: current.lastMatchedAt,
      createdAt: current.createdAt,
      updatedAt: DateTime.now(),
    );
    _rules[index] = updated;
    return updated;
  }

  @override
  Future<void> deleteRule(String id) async {
    _rules.removeWhere((AutomationRule r) => r.id == id);
  }
}
