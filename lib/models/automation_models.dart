List<String> _stringList(Object? value) {
  if (value is List) {
    return value
        .map((Object? entry) => entry?.toString().trim() ?? '')
        .where((String entry) => entry.isNotEmpty)
        .toList(growable: false);
  }
  if (value is String) {
    return value
        .split(RegExp(r'[\n,;]+'))
        .map((String entry) => entry.trim())
        .where((String entry) => entry.isNotEmpty)
        .toList(growable: false);
  }
  return const <String>[];
}

String _asText(Object? value) => value?.toString().trim() ?? '';

/// Human-readable summary of a rule or template's `conditions` JSON. Mirrors
/// the server-side engine (`engine_logic.ts`) condition keys.
String describeAutomationConditions(
  Map<String, dynamic> conditions, {
  String noneLabel = 'Matches all incoming mail',
}) {
  final List<String> parts = <String>[];
  final String fromContains = _asText(conditions['from_contains']);
  if (fromContains.isNotEmpty) parts.add('From contains "$fromContains"');
  final List<String> senders = _stringList(conditions['senders']);
  if (senders.isNotEmpty) parts.add('Senders: ${senders.join(', ')}');
  final String subjectContains = _asText(conditions['subject_contains']);
  if (subjectContains.isNotEmpty) {
    parts.add('Subject contains "$subjectContains"');
  }
  final List<String> subjectKeywords =
      _stringList(conditions['subject_keywords']);
  if (subjectKeywords.isNotEmpty) {
    parts.add('Subject keywords: ${subjectKeywords.join(', ')}');
  }
  final List<String> messageKeywords =
      _stringList(conditions['message_keywords']);
  if (messageKeywords.isNotEmpty) {
    parts.add('Message keywords: ${messageKeywords.join(', ')}');
  }
  final List<String> labels = _stringList(conditions['labels']);
  if (labels.isNotEmpty) parts.add('Labels: ${labels.join(', ')}');
  final List<String> excludeLabels = _stringList(conditions['exclude_labels']);
  if (excludeLabels.isNotEmpty) {
    parts.add('Exclude labels: ${excludeLabels.join(', ')}');
  }
  final Object? hasAttachment = conditions['has_attachment'];
  if (hasAttachment is bool) {
    parts.add(hasAttachment ? 'Has attachment' : 'No attachment');
  }
  return parts.isEmpty ? noneLabel : parts.join(' • ');
}

/// Human-readable summary of a rule's `actions` JSON. Mirrors
/// `normalizeRuleActions`/`describeRuleActions` in `engine_logic.ts`.
String describeAutomationActions(Map<String, dynamic> actions) {
  final List<String> parts = <String>[];
  final String label = _asText(actions['add_label']).isNotEmpty
      ? _asText(actions['add_label'])
      : _asText(actions['label']);
  if (label.isNotEmpty) parts.add('Apply label "$label"');
  final String category = _asText(actions['category']);
  if (category.isNotEmpty) parts.add('Categorise as $category');
  if (actions['mark_read'] == true) parts.add('Mark as read');
  if (actions['star'] == true) parts.add('Star message');
  if (actions['archive'] == true) parts.add('Archive from inbox');
  return parts.isEmpty ? 'No actions configured' : parts.join(' • ');
}

class AutomationRule {
  const AutomationRule({
    required this.id,
    required this.name,
    required this.isEnabled,
    required this.conditions,
    required this.actions,
    required this.matchCount,
    this.lastMatchedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final bool isEnabled;
  final Map<String, dynamic> conditions;
  final Map<String, dynamic> actions;
  final int matchCount;
  final DateTime? lastMatchedAt;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory AutomationRule.fromMap(Map<String, dynamic> map) {
    return AutomationRule(
      id: map['id'].toString(),
      name: (map['name'] ?? '').toString(),
      isEnabled: map['is_enabled'] == true,
      conditions: Map<String, dynamic>.from(
        (map['conditions'] as Map?) ?? const <String, dynamic>{},
      ),
      actions: Map<String, dynamic>.from(
        (map['actions'] as Map?) ?? const <String, dynamic>{},
      ),
      matchCount: _asInt(map['match_count']),
      lastMatchedAt: map['last_matched_at'] == null
          ? null
          : DateTime.parse(map['last_matched_at'].toString()).toLocal(),
      createdAt: DateTime.parse(map['created_at'].toString()).toLocal(),
      updatedAt: DateTime.parse(map['updated_at'].toString()).toLocal(),
    );
  }

  String get conditionSummary => describeAutomationConditions(conditions);

  String get actionSummary => describeAutomationActions(actions);

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}

class AutomationRuleDraft {
  const AutomationRuleDraft({
    required this.name,
    required this.isEnabled,
    required this.conditions,
    required this.actions,
  });

  final String name;
  final bool isEnabled;
  final Map<String, dynamic> conditions;
  final Map<String, dynamic> actions;
}

class AutomationRuleRun {
  const AutomationRuleRun({
    required this.id,
    this.ruleId,
    required this.ruleName,
    required this.gmailMessageId,
    this.threadId,
    this.senderEmail,
    this.subject,
    required this.actionsApplied,
    required this.status,
    this.errorMessage,
    required this.executedAt,
  });

  final String id;
  final String? ruleId;
  final String ruleName;
  final String gmailMessageId;
  final String? threadId;
  final String? senderEmail;
  final String? subject;
  final List<Map<String, dynamic>> actionsApplied;
  final String status;
  final String? errorMessage;
  final DateTime executedAt;

  bool get succeeded => status == 'succeeded';

  String get statusLabel {
    switch (status) {
      case 'succeeded':
        return 'Succeeded';
      case 'partial':
        return 'Partial';
      case 'failed':
        return 'Failed';
      default:
        return status;
    }
  }

  String get actionsSummary {
    final List<String> parts = <String>[];
    for (final Map<String, dynamic> entry in actionsApplied) {
      final String action = _asText(entry['action']);
      final String entryStatus = _asText(entry['status']);
      String label;
      switch (action) {
        case 'add_label':
          final String value = _asText(entry['label']);
          label = value.isEmpty ? 'Apply label' : 'Label "$value"';
          break;
        case 'categorize':
          final String value = _asText(entry['category']);
          label = value.isEmpty ? 'Categorise' : 'Categorise as $value';
          break;
        case 'mark_read':
          label = 'Mark as read';
          break;
        case 'star':
          label = 'Star message';
          break;
        case 'archive':
          label = 'Archive from inbox';
          break;
        case 'error':
          final String message = _asText(entry['message']);
          label = message.isEmpty ? 'Action failed' : 'Error: $message';
          break;
        default:
          label = action.isEmpty ? 'Action' : action;
      }
      if (entryStatus == 'failed' && action != 'error') {
        label = '$label (failed)';
      }
      parts.add(label);
    }
    return parts.isEmpty ? 'No actions recorded' : parts.join(' • ');
  }

  factory AutomationRuleRun.fromMap(Map<String, dynamic> map) {
    return AutomationRuleRun(
      id: map['id'].toString(),
      ruleId: map['rule_id']?.toString(),
      ruleName: (map['rule_name'] ?? '').toString(),
      gmailMessageId: (map['gmail_message_id'] ?? '').toString(),
      threadId: map['thread_id']?.toString(),
      senderEmail: map['sender_email']?.toString(),
      subject: map['subject']?.toString(),
      actionsApplied: ((map['actions_applied'] as List?) ??
              const <dynamic>[])
          .whereType<Map>()
          .map((Map entry) => Map<String, dynamic>.from(entry))
          .toList(growable: false),
      status: (map['status'] ?? 'succeeded').toString(),
      errorMessage: map['error_message']?.toString(),
      executedAt: DateTime.parse(map['executed_at'].toString()).toLocal(),
    );
  }
}

class AutoReplyTemplate {
  const AutoReplyTemplate({
    required this.id,
    required this.name,
    required this.subject,
    required this.body,
    required this.isActive,
    this.startAt,
    this.endAt,
    required this.conditions,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String subject;
  final String body;
  final bool isActive;
  final DateTime? startAt;
  final DateTime? endAt;
  final Map<String, dynamic> conditions;
  final DateTime createdAt;
  final DateTime updatedAt;

  String get conditionSummary =>
      describeAutomationConditions(conditions, noneLabel: 'Replies to any sender');

  factory AutoReplyTemplate.fromMap(Map<String, dynamic> map) {
    return AutoReplyTemplate(
      id: map['id'].toString(),
      name: (map['name'] ?? '').toString(),
      subject: (map['subject'] ?? '').toString(),
      body: (map['body'] ?? '').toString(),
      isActive: map['is_active'] == true,
      startAt: map['start_at'] == null
          ? null
          : DateTime.parse(map['start_at'].toString()).toLocal(),
      endAt: map['end_at'] == null
          ? null
          : DateTime.parse(map['end_at'].toString()).toLocal(),
      conditions: Map<String, dynamic>.from(
        (map['conditions'] as Map?) ?? const <String, dynamic>{},
      ),
      createdAt: DateTime.parse(map['created_at'].toString()).toLocal(),
      updatedAt: DateTime.parse(map['updated_at'].toString()).toLocal(),
    );
  }
}

class AutoReplyTemplateDraft {
  const AutoReplyTemplateDraft({
    required this.name,
    required this.subject,
    required this.body,
    required this.isActive,
    this.startAt,
    this.endAt,
    this.conditions = const <String, dynamic>{},
  });

  final String name;
  final String subject;
  final String body;
  final bool isActive;
  final DateTime? startAt;
  final DateTime? endAt;
  final Map<String, dynamic> conditions;
}

class AutoReplyHistoryEntry {
  const AutoReplyHistoryEntry({
    required this.id,
    this.templateId,
    this.threadId,
    this.gmailMessageId,
    required this.senderEmail,
    this.subject,
    required this.repliedAt,
    required this.status,
    this.errorMessage,
    this.attempts = 1,
    this.replyMessageId,
  });

  final String id;
  final String? templateId;
  final String? threadId;
  final String? gmailMessageId;
  final String senderEmail;
  final String? subject;
  final DateTime repliedAt;
  final String status;
  final String? errorMessage;
  final int attempts;
  final String? replyMessageId;

  bool get succeeded => status == 'sent';
  bool get failed => status == 'failed';
  bool get inFlight => status == 'sending';

  String get statusLabel {
    switch (status) {
      case 'sent':
        return 'Sent';
      case 'sending':
        return 'Sending';
      case 'skipped':
        return 'Skipped';
      case 'failed':
        return 'Failed';
      default:
        return status;
    }
  }

  factory AutoReplyHistoryEntry.fromMap(Map<String, dynamic> map) {
    return AutoReplyHistoryEntry(
      id: map['id'].toString(),
      templateId: map['template_id']?.toString(),
      threadId: map['thread_id']?.toString(),
      gmailMessageId: map['gmail_message_id']?.toString(),
      senderEmail: (map['sender_email'] ?? '').toString(),
      subject: map['subject']?.toString(),
      repliedAt: DateTime.parse(map['replied_at'].toString()).toLocal(),
      status: (map['status'] ?? 'sent').toString(),
      errorMessage: map['error_message']?.toString(),
      attempts: _asInt(map['attempts'], fallback: 1),
      replyMessageId: map['reply_message_id']?.toString(),
    );
  }

  static int _asInt(Object? value, {int fallback = 0}) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? fallback;
  }
}

class AutomationState {
  const AutomationState({
    required this.templates,
    required this.rules,
    required this.history,
    this.ruleRuns = const <AutomationRuleRun>[],
  });

  final List<AutoReplyTemplate> templates;
  final List<AutomationRule> rules;
  final List<AutoReplyHistoryEntry> history;
  final List<AutomationRuleRun> ruleRuns;

  AutoReplyTemplate? get primaryTemplate =>
      templates.isEmpty ? null : templates.first;

  AutomationState copyWith({
    List<AutoReplyTemplate>? templates,
    List<AutomationRule>? rules,
    List<AutoReplyHistoryEntry>? history,
    List<AutomationRuleRun>? ruleRuns,
  }) {
    return AutomationState(
      templates: templates ?? this.templates,
      rules: rules ?? this.rules,
      history: history ?? this.history,
      ruleRuns: ruleRuns ?? this.ruleRuns,
    );
  }
}
