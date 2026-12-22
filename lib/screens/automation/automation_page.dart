import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/automation_models.dart';
import '../../providers/automation_controller.dart';
import '../../widgets/common/app_widgets.dart';

const List<String> _categoryValues = <String>[
  '',
  'personal',
  'social',
  'promotions',
  'forums',
  'updates',
];

String _categoryLabel(String value) {
  switch (value) {
    case 'personal':
      return 'Personal (Primary)';
    case 'social':
      return 'Social';
    case 'promotions':
      return 'Promotions';
    case 'forums':
      return 'Forums';
    case 'updates':
      return 'Updates';
    default:
      return 'No category change';
  }
}

String _listToText(Object? value) {
  if (value is List) {
    return value
        .map((Object? entry) => entry?.toString().trim() ?? '')
        .where((String entry) => entry.isNotEmpty)
        .join(', ');
  }
  return value?.toString().trim() ?? '';
}

List<String> _splitList(String raw) {
  final List<String> seen = <String>[];
  for (final String part in raw.split(RegExp(r'[\n,;]+'))) {
    final String trimmed = part.trim();
    if (trimmed.isEmpty) continue;
    final String key = trimmed.toLowerCase();
    if (seen.any((String existing) => existing.toLowerCase() == key)) continue;
    seen.add(trimmed);
  }
  return seen;
}

void _setListCondition(
  Map<String, dynamic> target,
  String key,
  String raw,
) {
  final List<String> values = _splitList(raw);
  if (values.isEmpty) {
    target.remove(key);
  } else {
    target[key] = values;
  }
}

void _setTextCondition(
  Map<String, dynamic> target,
  String key,
  String raw,
) {
  final String value = raw.trim();
  if (value.isEmpty) {
    target.remove(key);
  } else {
    target[key] = value;
  }
}

Future<DateTime?> _pickDateTime(
  BuildContext context, {
  DateTime? initial,
  required String helpText,
}) async {
  final DateTime now = DateTime.now();
  final DateTime seed = initial ?? now.add(const Duration(hours: 1));
  final DateTime? date = await showDatePicker(
    context: context,
    initialDate: DateTime(seed.year, seed.month, seed.day),
    firstDate: DateTime(now.year - 1),
    lastDate: DateTime(now.year + 3),
    helpText: '$helpText date',
  );
  if (date == null || !context.mounted) return null;
  final TimeOfDay? time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(seed),
    helpText: '$helpText time',
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

/// Manage auto-reply templates, mailbox automation rules and their execution
/// history. Configuration is persisted in Supabase and executed by the
/// server-side automation engine on every new inbox message.
class AutomationPage extends ConsumerWidget {
  const AutomationPage({super.key});

  String _errorMessage(Object error) {
    if (error is AppException) return error.message;
    return 'Please check your connection and try again.';
  }

  Future<void> _editTemplate(
    BuildContext context,
    WidgetRef ref, {
    AutoReplyTemplate? existing,
  }) async {
    final AutoReplyTemplateDraft? draft =
        await showDialog<AutoReplyTemplateDraft>(
      context: context,
      builder: (BuildContext dialogContext) =>
          _AutoReplyDialog(existing: existing),
    );
    if (draft == null || !context.mounted) return;
    final String? error = await ref
        .read(automationControllerProvider.notifier)
        .saveTemplate(id: existing?.id, draft: draft);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(
        context,
        existing == null
            ? 'Auto-reply template created'
            : 'Auto-reply template updated',
        isSuccess: true,
      );
    }
  }

  Future<void> _deleteTemplate(
    BuildContext context,
    WidgetRef ref,
    AutoReplyTemplate template,
  ) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Delete auto-reply template?',
      message:
          'Delete "${template.name}"? Existing auto-replies on the same thread keep their audit history.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !context.mounted) return;
    final String? error = await ref
        .read(automationControllerProvider.notifier)
        .deleteTemplate(template.id);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(context, 'Auto-reply template deleted', isSuccess: true);
    }
  }

  Future<void> _toggleTemplate(
    BuildContext context,
    WidgetRef ref,
    AutoReplyTemplate template,
    bool active,
  ) async {
    final String? error = await ref
        .read(automationControllerProvider.notifier)
        .setTemplateActive(template.id, active);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(
        context,
        active ? 'Auto-reply marked active' : 'Auto-reply paused',
        isSuccess: true,
      );
    }
  }

  Future<void> _editRule(
    BuildContext context,
    WidgetRef ref, {
    AutomationRule? existing,
  }) async {
    final AutomationRuleDraft? draft = await showDialog<AutomationRuleDraft>(
      context: context,
      builder: (BuildContext dialogContext) => _RuleDialog(existing: existing),
    );
    if (draft == null || !context.mounted) return;
    final String? error = await ref
        .read(automationControllerProvider.notifier)
        .saveRule(id: existing?.id, draft: draft);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(
        context,
        existing == null
            ? 'Automation rule created'
            : 'Automation rule updated',
        isSuccess: true,
      );
    }
  }

  Future<void> _deleteRule(
    BuildContext context,
    WidgetRef ref,
    AutomationRule rule,
  ) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Delete automation rule?',
      message: 'Delete "${rule.name}"? This cannot be undone.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !context.mounted) return;
    final String? error = await ref
        .read(automationControllerProvider.notifier)
        .deleteRule(rule.id);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(context, 'Automation rule deleted', isSuccess: true);
    }
  }

  Future<void> _toggleRule(
    BuildContext context,
    WidgetRef ref,
    AutomationRule rule,
    bool enabled,
  ) async {
    final String? error = await ref
        .read(automationControllerProvider.notifier)
        .setRuleEnabled(rule, enabled);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(
        context,
        enabled ? 'Rule enabled' : 'Rule paused',
        isSuccess: true,
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<AutomationState> automationAsync =
        ref.watch(automationControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Auto-reply & rules'),
        actions: <Widget>[
          IconButton(
            key: const Key('automation_refresh_button'),
            tooltip: 'Refresh automation',
            onPressed: () =>
                ref.read(automationControllerProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 4),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
      ),
      body: PageWidth(
        maxWidth: 920,
        child: automationAsync.when(
          loading: () =>
              const LoadingStateView(message: 'Loading automation settings…'),
          error: (Object error, StackTrace _) => ErrorStateView(
            title: 'Could not load automation',
            message: _errorMessage(error),
            onRetry: () =>
                ref.read(automationControllerProvider.notifier).refresh(),
          ),
          data: (AutomationState state) {
            return RefreshIndicator(
              onRefresh: () =>
                  ref.read(automationControllerProvider.notifier).refresh(),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                children: <Widget>[
                  const InlineNotice(
                    message:
                        'The server-side engine checks new inbox mail every minute. Enabled rules label, categorise and triage matching messages, and the active template replies once per Gmail thread with loop protection.',
                    icon: Icons.bolt_rounded,
                    foreground: Color(0xFF31536F),
                    background: AppColors.primarySoft,
                    border: Color(0xFFCFE0F7),
                  ),
                  const SizedBox(height: 20),
                  SectionHeader(
                    title: 'Auto-reply templates',
                    subtitle:
                        'Active within their schedule and matching conditions',
                    actionLabel: 'Add template',
                    onAction: () => _editTemplate(context, ref),
                  ),
                  const SizedBox(height: 12),
                  if (state.templates.isEmpty)
                    AppCard(
                      child: EmptyStateView(
                        compact: true,
                        icon: Icons.auto_awesome_outlined,
                        title: 'No auto-reply templates',
                        subtitle:
                            'Create a template such as an out-of-office reply.',
                        actionLabel: 'Add template',
                        onAction: () => _editTemplate(context, ref),
                      ),
                    )
                  else
                    ...state.templates.map(
                      (AutoReplyTemplate template) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _TemplateCard(
                          template: template,
                          onToggle: (bool value) =>
                              _toggleTemplate(context, ref, template, value),
                          onEdit: () =>
                              _editTemplate(context, ref, existing: template),
                          onDelete: () =>
                              _deleteTemplate(context, ref, template),
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),
                  SectionHeader(
                    title: 'Automation rules',
                    subtitle: 'Conditions and actions for incoming messages',
                    actionLabel: 'Add rule',
                    onAction: () => _editRule(context, ref),
                  ),
                  const SizedBox(height: 12),
                  if (state.rules.isEmpty)
                    AppCard(
                      child: EmptyStateView(
                        compact: true,
                        icon: Icons.rule_folder_outlined,
                        title: 'No automation rules yet',
                        subtitle:
                            'Rules describe which messages match and what actions to apply.',
                        actionLabel: 'Add rule',
                        onAction: () => _editRule(context, ref),
                      ),
                    )
                  else
                    ...state.rules.map(
                      (AutomationRule rule) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _RuleCard(
                          rule: rule,
                          onToggle: (bool value) =>
                              _toggleRule(context, ref, rule, value),
                          onEdit: () => _editRule(context, ref, existing: rule),
                          onDelete: () => _deleteRule(context, ref, rule),
                        ),
                      ),
                    ),
                  const SizedBox(height: 20),
                  const SectionHeader(
                    title: 'Rule execution history',
                    subtitle: 'Each match and the actions the engine applied',
                  ),
                  const SizedBox(height: 12),
                  if (state.ruleRuns.isEmpty)
                    const AppCard(
                      child: EmptyStateView(
                        compact: true,
                        icon: Icons.fact_check_outlined,
                        title: 'No rule runs yet',
                        subtitle:
                            'When an enabled rule matches an incoming message, the run and its outcome appear here.',
                      ),
                    )
                  else
                    AppCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 4,
                      ),
                      child: Column(
                        children: state.ruleRuns
                            .map(
                              (AutomationRuleRun run) =>
                                  _RuleRunRow(run: run),
                            )
                            .toList(growable: false),
                      ),
                    ),
                  const SizedBox(height: 20),
                  const SectionHeader(
                    title: 'Auto-reply history',
                    subtitle: 'Replies requested by the active template',
                  ),
                  const SizedBox(height: 12),
                  if (state.history.isEmpty)
                    const AppCard(
                      child: EmptyStateView(
                        compact: true,
                        icon: Icons.history_rounded,
                        title: 'No auto-reply activity yet',
                        subtitle:
                            'When automation replies to a message, the outcome will appear here.',
                      ),
                    )
                  else
                    AppCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 6,
                      ),
                      child: Column(
                        children: state.history
                            .map(
                              (AutoReplyHistoryEntry entry) =>
                                  _HistoryRow(entry: entry),
                            )
                            .toList(growable: false),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _TemplateCard extends StatelessWidget {
  const _TemplateCard({
    required this.template,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final AutoReplyTemplate template;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  String _scheduleSummary() {
    final DateTime? start = template.startAt;
    final DateTime? end = template.endAt;
    if (start == null && end == null) return 'No start or end date';
    if (start != null && end != null) {
      return '${AppFormatters.scheduledDateTime(start)} → ${AppFormatters.scheduledDateTime(end)}';
    }
    if (start != null) {
      return 'Starts ${AppFormatters.scheduledDateTime(start)}';
    }
    return 'Ends ${AppFormatters.scheduledDateTime(end!)}';
  }

  @override
  Widget build(BuildContext context) {
    final String bodyPreview = template.body.trim().replaceAll('\n', ' ');
    return AppCard(
      key: ValueKey<String>('auto-reply-${template.id}'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: template.isActive
                      ? AppColors.accentSoft
                      : const Color(0xFFEEF2F7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.auto_awesome_rounded,
                  color: template.isActive ? AppColors.accent : AppColors.muted,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      template.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      template.subject.trim().isEmpty
                          ? '(Subject built from the original message)'
                          : template.subject.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: AppColors.ink,
                          ),
                    ),
                  ],
                ),
              ),
              Switch(
                key: ValueKey<String>('auto-reply-toggle-${template.id}'),
                value: template.isActive,
                onChanged: onToggle,
              ),
            ],
          ),
          if (bodyPreview.isNotEmpty) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              bodyPreview,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                height: 1.45,
                color: AppColors.muted,
              ),
            ),
          ],
          const SizedBox(height: 12),
          _RuleLine(
            icon: Icons.event_outlined,
            label: 'When',
            value: _scheduleSummary(),
          ),
          const SizedBox(height: 6),
          _RuleLine(
            icon: Icons.filter_alt_outlined,
            label: 'If',
            value: template.conditionSummary,
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              StatusPill(
                label: template.isActive ? 'Active' : 'Paused',
                color: template.isActive ? AppColors.success : AppColors.muted,
                background: template.isActive
                    ? AppColors.successSoft
                    : const Color(0xFFEEF2F7),
                dense: true,
              ),
              const Spacer(),
              IconButton(
                tooltip: 'Edit template',
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 19),
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                tooltip: 'Delete template',
                onPressed: onDelete,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: AppColors.danger,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RuleCard extends StatelessWidget {
  const _RuleCard({
    required this.rule,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final AutomationRule rule;
  final ValueChanged<bool> onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      key: ValueKey<String>('automation-rule-${rule.id}'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: rule.isEnabled
                      ? AppColors.purpleSoft
                      : const Color(0xFFEEF2F7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.bolt_rounded,
                  color: rule.isEnabled ? AppColors.purple : AppColors.muted,
                  size: 21,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  rule.name,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: AppColors.ink,
                  ),
                ),
              ),
              Switch(
                key: ValueKey<String>('automation-rule-toggle-${rule.id}'),
                value: rule.isEnabled,
                onChanged: onToggle,
              ),
            ],
          ),
          const SizedBox(height: 10),
          _RuleLine(
            icon: Icons.filter_alt_outlined,
            label: 'When',
            value: rule.conditionSummary,
          ),
          const SizedBox(height: 6),
          _RuleLine(
            icon: Icons.playlist_add_check_rounded,
            label: 'Then',
            value: rule.actionSummary,
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              StatusPill(
                label: rule.isEnabled ? 'Enabled' : 'Paused',
                color: rule.isEnabled ? AppColors.success : AppColors.muted,
                background: rule.isEnabled
                    ? AppColors.successSoft
                    : const Color(0xFFEEF2F7),
                dense: true,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  rule.lastMatchedAt == null
                      ? '${rule.matchCount} matches'
                      : '${rule.matchCount} matches • last ${AppFormatters.relativeActivity(rule.lastMatchedAt!)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.muted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Edit rule',
                onPressed: onEdit,
                icon: const Icon(Icons.edit_outlined, size: 19),
                visualDensity: VisualDensity.compact,
              ),
              IconButton(
                tooltip: 'Delete rule',
                onPressed: onDelete,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 19,
                  color: AppColors.danger,
                ),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RuleLine extends StatelessWidget {
  const _RuleLine({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 16, color: AppColors.muted),
        const SizedBox(width: 7),
        SizedBox(
          width: 42,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.muted,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 13,
              height: 1.4,
              color: AppColors.ink,
            ),
          ),
        ),
      ],
    );
  }
}

class _RuleRunRow extends StatelessWidget {
  const _RuleRunRow({required this.run});

  final AutomationRuleRun run;

  @override
  Widget build(BuildContext context) {
    final Color statusColor = run.succeeded
        ? AppColors.success
        : run.status == 'partial'
            ? AppColors.amber
            : AppColors.danger;
    final Color statusBackground = run.succeeded
        ? AppColors.successSoft
        : run.status == 'partial'
            ? AppColors.amberSoft
            : AppColors.dangerSoft;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(
            run.succeeded
                ? Icons.rule_folder_rounded
                : Icons.error_outline_rounded,
            size: 19,
            color: statusColor,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        run.ruleName.isEmpty ? 'Automation rule' : run.ruleName,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    StatusPill(
                      label: run.statusLabel,
                      color: statusColor,
                      background: statusBackground,
                      dense: true,
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  <String>[
                    if ((run.senderEmail ?? '').trim().isNotEmpty)
                      'From ${run.senderEmail!.trim()}',
                    if ((run.subject ?? '').trim().isNotEmpty)
                      run.subject!.trim(),
                  ].join(' • '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 3),
                Text(
                  run.actionsSummary,
                  style: const TextStyle(
                    fontSize: 12.5,
                    height: 1.35,
                    color: AppColors.muted,
                  ),
                ),
                if ((run.errorMessage ?? '').trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      run.errorMessage!.trim(),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.danger,
                      ),
                    ),
                  ),
                const SizedBox(height: 3),
                Text(
                  AppFormatters.relativeActivity(run.executedAt),
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HistoryRow extends StatelessWidget {
  const _HistoryRow({required this.entry});

  final AutoReplyHistoryEntry entry;

  @override
  Widget build(BuildContext context) {
    final bool sent = entry.status == 'sent';
    final bool failed = entry.status == 'failed';
    final bool sending = entry.status == 'sending';
    final Color statusColor = sent
        ? AppColors.success
        : failed
            ? AppColors.danger
            : sending
                ? AppColors.amber
                : AppColors.muted;
    final Color statusBackground = sent
        ? AppColors.successSoft
        : failed
            ? AppColors.dangerSoft
            : sending
                ? AppColors.amberSoft
                : const Color(0xFFEEF2F7);
    final IconData icon = sent
        ? Icons.reply_rounded
        : failed
            ? Icons.error_outline_rounded
            : sending
                ? Icons.sync_rounded
                : Icons.block_rounded;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Icon(icon, size: 19, color: statusColor),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  entry.senderEmail.isEmpty
                      ? 'Unknown sender'
                      : sent
                          ? 'Replied to ${entry.senderEmail}'
                          : sending
                              ? 'Replying to ${entry.senderEmail}'
                              : failed
                                  ? 'Reply failed for ${entry.senderEmail}'
                                  : 'Auto-reply skipped for ${entry.senderEmail}',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                if ((entry.subject ?? '').trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      entry.subject!.trim(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                if ((entry.errorMessage ?? '').trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      entry.errorMessage!,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.danger,
                      ),
                    ),
                  ),
                if (entry.attempts > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(
                      '${entry.attempts} delivery attempts',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              StatusPill(
                label: entry.statusLabel,
                color: statusColor,
                background: statusBackground,
                dense: true,
              ),
              const SizedBox(height: 3),
              Text(
                AppFormatters.relativeActivity(entry.repliedAt),
                style: const TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _AutoReplyDialog extends StatefulWidget {
  const _AutoReplyDialog({this.existing});

  final AutoReplyTemplate? existing;

  @override
  State<_AutoReplyDialog> createState() => _AutoReplyDialogState();
}

class _AutoReplyDialogState extends State<_AutoReplyDialog> {
  late final TextEditingController _name;
  late final TextEditingController _subject;
  late final TextEditingController _body;
  late final TextEditingController _senders;
  late final TextEditingController _subjectKeywords;
  late final TextEditingController _messageKeywords;
  late final TextEditingController _labels;
  late bool _active;
  DateTime? _startAt;
  DateTime? _endAt;
  String? _error;

  Map<String, dynamic> get _existingConditions =>
      widget.existing?.conditions ?? const <String, dynamic>{};

  @override
  void initState() {
    super.initState();
    final Map<String, dynamic> conditions = _existingConditions;
    _name = TextEditingController(text: widget.existing?.name ?? '');
    _subject = TextEditingController(text: widget.existing?.subject ?? '');
    _body = TextEditingController(text: widget.existing?.body ?? '');
    _senders = TextEditingController(text: _listToText(conditions['senders']));
    _subjectKeywords =
        TextEditingController(text: _listToText(conditions['subject_keywords']));
    _messageKeywords =
        TextEditingController(text: _listToText(conditions['message_keywords']));
    _labels = TextEditingController(text: _listToText(conditions['labels']));
    _active = widget.existing?.isActive ?? true;
    _startAt = widget.existing?.startAt;
    _endAt = widget.existing?.endAt;
  }

  @override
  void dispose() {
    _name.dispose();
    _subject.dispose();
    _body.dispose();
    _senders.dispose();
    _subjectKeywords.dispose();
    _messageKeywords.dispose();
    _labels.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool start}) async {
    final DateTime? picked = await _pickDateTime(
      context,
      initial: start ? _startAt : _endAt,
      helpText: start ? 'Auto-reply start' : 'Auto-reply end',
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (start) {
        _startAt = picked;
      } else {
        _endAt = picked;
      }
      _error = null;
    });
  }

  void _submit() {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give this auto-reply template a name.');
      return;
    }
    if (_body.text.trim().isEmpty) {
      setState(() => _error = 'Write the automatic reply message.');
      return;
    }
    if (_startAt != null && _endAt != null && !_endAt!.isAfter(_startAt!)) {
      setState(() => _error = 'The end time must be after the start time.');
      return;
    }
    final Map<String, dynamic> conditions =
        Map<String, dynamic>.of(_existingConditions);
    _setListCondition(conditions, 'senders', _senders.text);
    _setListCondition(conditions, 'subject_keywords', _subjectKeywords.text);
    _setListCondition(conditions, 'message_keywords', _messageKeywords.text);
    _setListCondition(conditions, 'labels', _labels.text);
    Navigator.of(context).pop(
      AutoReplyTemplateDraft(
        name: name,
        subject: _subject.text.trim(),
        body: _body.text,
        isActive: _active,
        startAt: _startAt,
        endAt: _endAt,
        conditions: conditions,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing == null
            ? 'New auto-reply template'
            : 'Edit auto-reply template',
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_error != null) ...<Widget>[
                InlineNotice(message: _error!),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const Key('auto_reply_name_field'),
                controller: _name,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Template name',
                  hintText: 'e.g. Out of office',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('auto_reply_subject_field'),
                controller: _subject,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Reply subject (optional)',
                  hintText: 'e.g. Away from the office — defaults to Re: original',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('auto_reply_body_field'),
                controller: _body,
                minLines: 4,
                maxLines: 8,
                keyboardType: TextInputType.multiline,
                decoration: const InputDecoration(
                  labelText: 'Reply body',
                  alignLabelWithHint: true,
                  hintText: 'Write the automatic reply message…',
                  helperText:
                      'Placeholders: {{sender}}, {{sender_name}}, {{subject}}, {{date}}',
                  helperMaxLines: 2,
                ),
              ),
              const SizedBox(height: 6),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Mark as active',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                subtitle: const Text(
                  'Activating this template pauses any other active template',
                  style: TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                value: _active,
                onChanged: (bool value) => setState(() => _active = value),
              ),
              const Divider(height: 20),
              const Text(
                'Schedule window (optional)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 8),
              _DateTimeRow(
                label: 'Start',
                value: _startAt == null
                    ? 'Immediately when active'
                    : AppFormatters.scheduledDateTime(_startAt!),
                buttonKey: const Key('auto_reply_start_button'),
                buttonLabel: _startAt == null ? 'Set start' : 'Change',
                onPressed: () => _pickDate(start: true),
                onClear: _startAt == null
                    ? null
                    : () => setState(() => _startAt = null),
              ),
              const SizedBox(height: 8),
              _DateTimeRow(
                label: 'End',
                value: _endAt == null
                    ? 'No end date'
                    : AppFormatters.scheduledDateTime(_endAt!),
                buttonKey: const Key('auto_reply_end_button'),
                buttonLabel: _endAt == null ? 'Set end' : 'Change',
                onPressed: () => _pickDate(start: false),
                onClear: _endAt == null
                    ? null
                    : () => setState(() => _endAt = null),
              ),
              const Divider(height: 24),
              const Text(
                'Reply conditions (leave blank to allow any incoming mail)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('auto_reply_senders_field'),
                controller: _senders,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Senders contain',
                  hintText: 'Comma-separated, e.g. client@, billing@',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('auto_reply_subject_keywords_field'),
                controller: _subjectKeywords,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Subject keywords',
                  hintText: 'Comma-separated, e.g. invoice, urgent',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('auto_reply_message_keywords_field'),
                controller: _messageKeywords,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Message keywords',
                  hintText: 'Comma-separated words in the subject or body',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('auto_reply_labels_field'),
                controller: _labels,
                decoration: const InputDecoration(
                  labelText: 'Required Gmail labels',
                  hintText: 'Comma-separated, e.g. INBOX, CLIENTS',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('auto_reply_save_button'),
          onPressed: _submit,
          child: const Text('Save template'),
        ),
      ],
    );
  }
}

class _DateTimeRow extends StatelessWidget {
  const _DateTimeRow({
    required this.label,
    required this.value,
    required this.buttonKey,
    required this.buttonLabel,
    required this.onPressed,
    this.onClear,
  });

  final String label;
  final String value;
  final Key buttonKey;
  final String buttonLabel;
  final VoidCallback onPressed;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        SizedBox(
          width: 46,
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.muted,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: AppColors.ink,
            ),
          ),
        ),
        if (onClear != null)
          IconButton(
            tooltip: 'Clear $label',
            onPressed: onClear,
            icon: const Icon(Icons.close_rounded, size: 17),
            visualDensity: VisualDensity.compact,
          ),
        TextButton(
          key: buttonKey,
          onPressed: onPressed,
          child: Text(buttonLabel),
        ),
      ],
    );
  }
}

class _RuleDialog extends StatefulWidget {
  const _RuleDialog({this.existing});

  final AutomationRule? existing;

  @override
  State<_RuleDialog> createState() => _RuleDialogState();
}

class _RuleDialogState extends State<_RuleDialog> {
  late final TextEditingController _name;
  late final TextEditingController _fromContains;
  late final TextEditingController _senders;
  late final TextEditingController _subjectContains;
  late final TextEditingController _subjectKeywords;
  late final TextEditingController _messageKeywords;
  late final TextEditingController _labels;
  late final TextEditingController _excludeLabels;
  late final TextEditingController _addLabel;
  late String _category;
  late String _hasAttachment;
  late bool _markRead;
  late bool _archive;
  late bool _star;
  late bool _enabled;
  String? _error;

  Map<String, dynamic> get _existingConditions =>
      widget.existing?.conditions ?? const <String, dynamic>{};

  Map<String, dynamic> get _existingActions =>
      widget.existing?.actions ?? const <String, dynamic>{};

  String _conditionText(String key) {
    final Object? value = _existingConditions[key];
    return value?.toString() ?? '';
  }

  @override
  void initState() {
    super.initState();
    final Map<String, dynamic> conditions = _existingConditions;
    final Map<String, dynamic> actions = _existingActions;
    _name = TextEditingController(text: widget.existing?.name ?? '');
    _fromContains =
        TextEditingController(text: _conditionText('from_contains'));
    _senders = TextEditingController(text: _listToText(conditions['senders']));
    _subjectContains =
        TextEditingController(text: _conditionText('subject_contains'));
    _subjectKeywords =
        TextEditingController(text: _listToText(conditions['subject_keywords']));
    _messageKeywords =
        TextEditingController(text: _listToText(conditions['message_keywords']));
    _labels = TextEditingController(text: _listToText(conditions['labels']));
    _excludeLabels =
        TextEditingController(text: _listToText(conditions['exclude_labels']));
    final String existingLabel = (actions['add_label'] ?? actions['label'] ?? '')
        .toString()
        .trim();
    _addLabel = TextEditingController(text: existingLabel);
    final String rawCategory = (actions['category'] ?? '').toString().trim();
    _category = rawCategory.isEmpty
        ? ''
        : rawCategory == 'primary'
            ? 'personal'
            : rawCategory;
    if (!_categoryValues.contains(_category)) _category = '';
    final Object? attachment = conditions['has_attachment'];
    _hasAttachment = attachment is bool ? (attachment ? 'yes' : 'no') : 'any';
    _markRead = actions['mark_read'] == true;
    _archive = actions['archive'] == true;
    _star = actions['star'] == true;
    _enabled = widget.existing?.isEnabled ?? true;
  }

  @override
  void dispose() {
    _name.dispose();
    _fromContains.dispose();
    _senders.dispose();
    _subjectContains.dispose();
    _subjectKeywords.dispose();
    _messageKeywords.dispose();
    _labels.dispose();
    _excludeLabels.dispose();
    _addLabel.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give this rule a name.');
      return;
    }
    final String label = _addLabel.text.trim();
    if (label.isEmpty &&
        _category.isEmpty &&
        !_markRead &&
        !_star &&
        !_archive) {
      setState(
        () => _error =
            'Choose at least one action: a label, category, mark as read, star or archive.',
      );
      return;
    }
    final Map<String, dynamic> conditions =
        Map<String, dynamic>.of(_existingConditions);
    _setTextCondition(conditions, 'from_contains', _fromContains.text);
    _setListCondition(conditions, 'senders', _senders.text);
    _setTextCondition(conditions, 'subject_contains', _subjectContains.text);
    _setListCondition(conditions, 'subject_keywords', _subjectKeywords.text);
    _setListCondition(conditions, 'message_keywords', _messageKeywords.text);
    _setListCondition(conditions, 'labels', _labels.text);
    _setListCondition(conditions, 'exclude_labels', _excludeLabels.text);
    if (_hasAttachment == 'any') {
      conditions.remove('has_attachment');
    } else {
      conditions['has_attachment'] = _hasAttachment == 'yes';
    }
    final Map<String, dynamic> actions =
        Map<String, dynamic>.of(_existingActions);
    actions.remove('label');
    if (label.isEmpty) {
      actions.remove('add_label');
    } else {
      actions['add_label'] = label;
    }
    if (_category.isEmpty) {
      actions.remove('category');
    } else {
      actions['category'] = _category;
    }
    actions['mark_read'] = _markRead;
    actions['star'] = _star;
    actions['archive'] = _archive;
    Navigator.of(context).pop(
      AutomationRuleDraft(
        name: name,
        isEnabled: _enabled,
        conditions: conditions,
        actions: actions,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.existing == null
            ? 'New automation rule'
            : 'Edit automation rule',
      ),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_error != null) ...<Widget>[
                InlineNotice(message: _error!),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const Key('automation_rule_name_field'),
                controller: _name,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Rule name',
                  hintText: 'e.g. Newsletter cleanup',
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'Conditions (all configured conditions must match; leave blank to match every message)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('automation_rule_from_field'),
                controller: _fromContains,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Sender contains',
                  hintText: 'e.g. newsletter@',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('automation_rule_senders_field'),
                controller: _senders,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Senders contain any of',
                  hintText: 'Comma-separated, e.g. alerts@, billing@',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('automation_rule_subject_contains_field'),
                controller: _subjectContains,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Subject contains',
                  hintText: 'e.g. weekly digest',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('automation_rule_subject_keywords_field'),
                controller: _subjectKeywords,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Subject keywords',
                  hintText: 'Comma-separated, any match in the subject',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('automation_rule_message_keywords_field'),
                controller: _messageKeywords,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Message keywords',
                  hintText: 'Comma-separated, any match in subject, snippet or body',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('automation_rule_labels_field'),
                controller: _labels,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Must have Gmail labels',
                  hintText: 'Comma-separated, e.g. INBOX, CATEGORY_UPDATES',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                key: const Key('automation_rule_exclude_labels_field'),
                controller: _excludeLabels,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Skip if labelled',
                  hintText: 'Comma-separated, e.g. IMPORTANT, STARRED',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: const Key('automation_rule_has_attachment_field'),
                initialValue: _hasAttachment,
                decoration: const InputDecoration(
                  labelText: 'Attachment',
                ),
                items: const <DropdownMenuItem<String>>[
                  DropdownMenuItem<String>(
                    value: 'any',
                    child: Text('Any'),
                  ),
                  DropdownMenuItem<String>(
                    value: 'yes',
                    child: Text('Has an attachment'),
                  ),
                  DropdownMenuItem<String>(
                    value: 'no',
                    child: Text('Has no attachment'),
                  ),
                ],
                onChanged: (String? value) =>
                    setState(() => _hasAttachment = value ?? 'any'),
              ),
              const SizedBox(height: 16),
              const Text(
                'Actions (all selected actions are applied)',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                key: const Key('automation_rule_add_label_field'),
                controller: _addLabel,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Apply label (optional)',
                  hintText: 'e.g. Newsletters — created if it does not exist',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                key: const Key('automation_rule_category_field'),
                initialValue: _category,
                decoration: const InputDecoration(
                  labelText: 'Categorise as',
                ),
                items: _categoryValues
                    .map(
                      (String value) => DropdownMenuItem<String>(
                        value: value,
                        child: Text(_categoryLabel(value)),
                      ),
                    )
                    .toList(growable: false),
                onChanged: (String? value) =>
                    setState(() => _category = value ?? ''),
              ),
              CheckboxListTile(
                key: const Key('automation_rule_mark_read_field'),
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Mark as read',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                value: _markRead,
                onChanged: (bool? value) =>
                    setState(() => _markRead = value ?? false),
              ),
              CheckboxListTile(
                key: const Key('automation_rule_star_field'),
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Star message',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                value: _star,
                onChanged: (bool? value) =>
                    setState(() => _star = value ?? false),
              ),
              CheckboxListTile(
                key: const Key('automation_rule_archive_field'),
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Archive from inbox',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                ),
                value: _archive,
                onChanged: (bool? value) =>
                    setState(() => _archive = value ?? false),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Rule enabled',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                value: _enabled,
                onChanged: (bool value) => setState(() => _enabled = value),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('automation_rule_save_button'),
          onPressed: _submit,
          child: const Text('Save rule'),
        ),
      ],
    );
  }
}
