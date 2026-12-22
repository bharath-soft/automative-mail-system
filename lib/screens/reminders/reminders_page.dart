import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/reminder_model.dart';
import '../../providers/reminder_controller.dart';
import '../../widgets/common/app_widgets.dart';

/// Per-user follow-up reminders saved in Supabase. The server-side automation
/// engine creates a notification when each reminder becomes due; reminders can
/// also be delivered as push alerts when Firebase is configured.
class RemindersPage extends ConsumerWidget {
  const RemindersPage({super.key});

  String _errorMessage(Object error) {
    if (error is AppException) return error.message;
    return 'Please check your connection and try again.';
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final _ReminderInput? input = await showDialog<_ReminderInput>(
      context: context,
      builder: (BuildContext dialogContext) => const _ReminderDialog(),
    );
    if (input == null || !context.mounted) return;
    final String? error = await ref
        .read(reminderControllerProvider.notifier)
        .add(title: input.title, dueAt: input.dueAt);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(context, 'Reminder added', isSuccess: true);
    }
  }

  Future<void> _toggle(
    BuildContext context,
    WidgetRef ref,
    Reminder reminder,
    bool completed,
  ) async {
    final String? error = await ref
        .read(reminderControllerProvider.notifier)
        .setCompleted(reminder.id, completed);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    Reminder reminder,
  ) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Delete reminder?',
      message: 'Delete "${reminder.title}"? This cannot be undone.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !context.mounted) return;
    final String? error = await ref
        .read(reminderControllerProvider.notifier)
        .delete(reminder.id);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(context, 'Reminder deleted', isSuccess: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Reminder>> remindersAsync =
        ref.watch(reminderControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reminders'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Refresh reminders',
            onPressed: () =>
                ref.read(reminderControllerProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            key: const Key('reminders_add_button'),
            tooltip: 'Add reminder',
            onPressed: () => _add(context, ref),
            icon: const Icon(Icons.add_rounded),
          ),
          const SizedBox(width: 4),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
      ),
      body: PageWidth(
        maxWidth: 820,
        child: remindersAsync.when(
          loading: () => const LoadingStateView(message: 'Loading reminders…'),
          error: (Object error, StackTrace _) => ErrorStateView(
            title: 'Could not load reminders',
            message: _errorMessage(error),
            onRetry: () =>
                ref.read(reminderControllerProvider.notifier).refresh(),
          ),
          data: (List<Reminder> reminders) {
            if (reminders.isEmpty) {
              return EmptyStateView(
                icon: Icons.notifications_none_rounded,
                title: 'No reminders yet',
                subtitle:
                    'Add follow-up reminders for emails you need to revisit. They are stored privately in your workspace.',
                actionLabel: 'Add reminder',
                onAction: () => _add(context, ref),
              );
            }

            final List<Reminder> pending = reminders
                .where((Reminder r) => !r.isCompleted)
                .toList()
              ..sort((Reminder a, Reminder b) {
                final DateTime? dueA = a.dueAt;
                final DateTime? dueB = b.dueAt;
                if (dueA == null && dueB == null) {
                  return b.createdAt.compareTo(a.createdAt);
                }
                if (dueA == null) return 1;
                if (dueB == null) return -1;
                return dueA.compareTo(dueB);
              });
            final List<Reminder> completed = reminders
                .where((Reminder r) => r.isCompleted)
                .toList()
              ..sort(
                (Reminder a, Reminder b) => (b.completedAt ?? b.createdAt)
                    .compareTo(a.completedAt ?? a.createdAt),
              );

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
              children: <Widget>[
                const InlineNotice(
                  message:
                      'Due reminders appear in your notification centre and can be delivered as push alerts when notifications are enabled.',
                  icon: Icons.notifications_active_outlined,
                  foreground: Color(0xFF31536F),
                  background: AppColors.primarySoft,
                  border: Color(0xFFCFE0F7),
                ),
                const SizedBox(height: 18),
                SectionHeader(
                  title: 'Pending',
                  subtitle:
                      '${pending.length} reminder${pending.length == 1 ? '' : 's'} to follow up on',
                ),
                const SizedBox(height: 10),
                if (pending.isEmpty)
                  AppCard(
                    padding: const EdgeInsets.all(14),
                    child: Text(
                      'Everything is done. Add a reminder to keep track of your next follow-up.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  )
                else
                  ...pending.map(
                    (Reminder reminder) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ReminderCard(
                        reminder: reminder,
                        onToggle: (bool value) =>
                            _toggle(context, ref, reminder, value),
                        onDelete: () => _delete(context, ref, reminder),
                      ),
                    ),
                  ),
                if (completed.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  SectionHeader(
                    title: 'Completed',
                    subtitle: '${completed.length} done',
                  ),
                  const SizedBox(height: 10),
                  ...completed.map(
                    (Reminder reminder) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _ReminderCard(
                        reminder: reminder,
                        onToggle: (bool value) =>
                            _toggle(context, ref, reminder, value),
                        onDelete: () => _delete(context, ref, reminder),
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({
    required this.reminder,
    required this.onToggle,
    required this.onDelete,
  });

  final Reminder reminder;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final bool overdue = reminder.dueAt != null &&
        !reminder.isCompleted &&
        reminder.dueAt!.isBefore(DateTime.now());
    return AppCard(
      key: ValueKey<String>('reminder-${reminder.id}'),
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Checkbox(
            value: reminder.isCompleted,
            onChanged: (bool? value) => onToggle(value ?? false),
          ),
          const SizedBox(width: 2),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    reminder.title,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: reminder.isCompleted
                          ? AppColors.muted
                          : AppColors.ink,
                      decoration: reminder.isCompleted
                          ? TextDecoration.lineThrough
                          : null,
                      height: 1.35,
                    ),
                  ),
                  if (reminder.dueAt != null) ...<Widget>[
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        Icon(
                          overdue
                              ? Icons.warning_amber_rounded
                              : Icons.event_rounded,
                          size: 14,
                          color: overdue ? AppColors.danger : AppColors.muted,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            overdue
                                ? 'Overdue · ${AppFormatters.scheduledDateTime(reminder.dueAt!)}'
                                : AppFormatters.scheduledDateTime(reminder.dueAt!),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: overdue
                                  ? AppColors.danger
                                  : AppColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (reminder.dueAt == null) ...<Widget>[
                    const SizedBox(height: 4),
                    const Text(
                      'No due date',
                      style: TextStyle(fontSize: 12, color: AppColors.muted),
                    ),
                  ],
                ],
              ),
            ),
          ),
          IconButton(
            tooltip: 'Delete reminder',
            onPressed: onDelete,
            icon: const Icon(
              Icons.delete_outline_rounded,
              size: 19,
              color: AppColors.danger,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReminderInput {
  const _ReminderInput({required this.title, this.dueAt});

  final String title;
  final DateTime? dueAt;
}

class _ReminderDialog extends StatefulWidget {
  const _ReminderDialog();

  @override
  State<_ReminderDialog> createState() => _ReminderDialogState();
}

class _ReminderDialogState extends State<_ReminderDialog> {
  final TextEditingController _title = TextEditingController();
  DateTime? _dueAt;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    final DateTime now = DateTime.now();
    final DateTime suggestion = _dueAt ?? now.add(const Duration(hours: 1));
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: DateTime(suggestion.year, suggestion.month, suggestion.day),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Reminder date',
    );
    if (date == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(suggestion),
      helpText: 'Reminder time',
    );
    if (time == null || !mounted) return;
    setState(() {
      _dueAt = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  void _submit() {
    final String title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Add a title for the reminder.');
      return;
    }
    Navigator.of(context).pop(_ReminderInput(title: title, dueAt: _dueAt));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New reminder'),
      content: SizedBox(
        width: 420,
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
                key: const Key('reminder_title_field'),
                controller: _title,
                autofocus: true,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: 'Reminder',
                  hintText: 'e.g. Follow up with Priya about the proposal',
                ),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.background,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: <Widget>[
                    const Icon(
                      Icons.event_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                    const SizedBox(width: 9),
                    Expanded(
                      child: Text(
                        _dueAt == null
                            ? 'No due date'
                            : AppFormatters.scheduledDateTime(_dueAt!),
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink,
                        ),
                      ),
                    ),
                    if (_dueAt != null)
                      IconButton(
                        tooltip: 'Clear due date',
                        onPressed: () => setState(() => _dueAt = null),
                        icon: const Icon(Icons.close_rounded, size: 18),
                        visualDensity: VisualDensity.compact,
                      ),
                    TextButton(
                      onPressed: _pickDue,
                      child: Text(_dueAt == null ? 'Pick' : 'Change'),
                    ),
                  ],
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
          key: const Key('reminder_save_button'),
          onPressed: _submit,
          child: const Text('Add reminder'),
        ),
      ],
    );
  }
}
