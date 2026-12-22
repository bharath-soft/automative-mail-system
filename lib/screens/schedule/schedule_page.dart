import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/utils/validators.dart';
import '../../models/scheduled_email.dart';
import '../../providers/schedule_controller.dart';
import '../../widgets/common/app_widgets.dart';

/// Lists emails queued in Supabase. The server-side automation engine claims
/// due rows every minute, retries transient failures and records the outcome;
/// this screen lets the user edit, cancel, retry or remove them.
class SchedulePage extends ConsumerWidget {
  const SchedulePage({super.key});

  Color _statusColor(ScheduledEmailStatus status) {
    switch (status) {
      case ScheduledEmailStatus.scheduled:
        return AppColors.primary;
      case ScheduledEmailStatus.sending:
        return const Color(0xFFB4570C);
      case ScheduledEmailStatus.sent:
        return AppColors.success;
      case ScheduledEmailStatus.cancelled:
        return AppColors.muted;
      case ScheduledEmailStatus.failed:
        return AppColors.danger;
    }
  }

  Color _statusBackground(ScheduledEmailStatus status) {
    switch (status) {
      case ScheduledEmailStatus.scheduled:
        return AppColors.primarySoft;
      case ScheduledEmailStatus.sending:
        return AppColors.amberSoft;
      case ScheduledEmailStatus.sent:
        return AppColors.successSoft;
      case ScheduledEmailStatus.cancelled:
        return const Color(0xFFEEF2F7);
      case ScheduledEmailStatus.failed:
        return AppColors.dangerSoft;
    }
  }

  IconData _statusIcon(ScheduledEmailStatus status) {
    switch (status) {
      case ScheduledEmailStatus.scheduled:
        return Icons.schedule_send_rounded;
      case ScheduledEmailStatus.sending:
        return Icons.sync_rounded;
      case ScheduledEmailStatus.sent:
        return Icons.mark_email_read_rounded;
      case ScheduledEmailStatus.cancelled:
        return Icons.block_rounded;
      case ScheduledEmailStatus.failed:
        return Icons.error_outline_rounded;
    }
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    ScheduledEmail item,
  ) async {
    final ScheduledEmailDraft? draft =
        await showDialog<ScheduledEmailDraft>(
      context: context,
      builder: (BuildContext dialogContext) =>
          _EditScheduledDialog(item: item),
    );
    if (draft == null || !context.mounted) return;
    final String? error = await ref
        .read(scheduleControllerProvider.notifier)
        .editScheduled(item, draft);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(context, 'Scheduled email updated', isSuccess: true);
    }
  }

  Future<void> _retry(
    BuildContext context,
    WidgetRef ref,
    ScheduledEmail item,
  ) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Retry scheduled email?',
      message:
          'Queue "${item.subject.isEmpty ? '(No subject)' : item.subject}" for a fresh delivery attempt as soon as possible?',
      confirmLabel: 'Retry delivery',
    );
    if (!confirmed || !context.mounted) return;
    final String? error =
        await ref.read(scheduleControllerProvider.notifier).retry(item);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(context, 'Email queued for retry', isSuccess: true);
    }
  }

  Future<void> _cancel(
    BuildContext context,
    WidgetRef ref,
    ScheduledEmail item,
  ) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Cancel scheduled email?',
      message:
          'Cancel "${item.subject.isEmpty ? '(No subject)' : item.subject}" for ${item.recipientEmail}? You can still delete it afterwards.',
      confirmLabel: 'Cancel email',
      cancelLabel: 'Keep',
    );
    if (!confirmed || !context.mounted) return;
    final String? error =
        await ref.read(scheduleControllerProvider.notifier).cancel(item);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(context, 'Scheduled email cancelled', isSuccess: true);
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    ScheduledEmail item,
  ) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Delete scheduled email?',
      message:
          'Remove "${item.subject.isEmpty ? '(No subject)' : item.subject}" from your schedule? This cannot be undone.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !context.mounted) return;
    final String? error =
        await ref.read(scheduleControllerProvider.notifier).delete(item);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(context, 'Scheduled email deleted', isSuccess: true);
    }
  }

  String _timingLine(ScheduledEmail item) {
    switch (item.status) {
      case ScheduledEmailStatus.scheduled:
        if (item.nextAttemptAt != null &&
            item.nextAttemptAt!.isAfter(DateTime.now())) {
          return 'Next attempt ${AppFormatters.scheduledDateTime(item.nextAttemptAt!)}';
        }
        return AppFormatters.scheduledDateTime(item.scheduledAt);
      case ScheduledEmailStatus.sending:
        return 'Delivering now…';
      case ScheduledEmailStatus.sent:
        return item.sentAt == null
            ? 'Delivered'
            : 'Sent ${AppFormatters.fullDateTime(item.sentAt!)}';
      case ScheduledEmailStatus.cancelled:
        return 'Cancelled • was ${AppFormatters.scheduledDateTime(item.scheduledAt)}';
      case ScheduledEmailStatus.failed:
        return item.lastAttemptAt == null
            ? 'Failed • ${AppFormatters.scheduledDateTime(item.scheduledAt)}'
            : 'Failed ${AppFormatters.relativeActivity(item.lastAttemptAt!)}';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<ScheduledEmail>> async =
        ref.watch(scheduleControllerProvider);

    return PageWidth(
      maxWidth: 980,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        'Scheduled emails',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Emails queued in your private workspace',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('schedule_refresh_button'),
                  tooltip: 'Refresh schedule',
                  onPressed: () =>
                      ref.read(scheduleControllerProvider.notifier).refresh(),
                  icon: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: InlineNotice(
              message:
                  'The server-side engine checks your queue every minute, retries temporary failures up to 3 attempts and keeps delivering even when the app is closed.',
              icon: Icons.schedule_send_rounded,
              foreground: Color(0xFF31536F),
              background: AppColors.primarySoft,
              border: Color(0xFFCFE0F7),
            ),
          ),
          Expanded(
            child: async.when(
              loading: () =>
                  const LoadingStateView(message: 'Loading your schedule…'),
              error: (Object error, StackTrace _) => ErrorStateView(
                title: 'Could not load schedule',
                message: error is AppException
                    ? error.message
                    : 'Please check your connection and try again.',
                onRetry: () =>
                    ref.read(scheduleControllerProvider.notifier).refresh(),
              ),
              data: (List<ScheduledEmail> items) {
                if (items.isEmpty) {
                  return EmptyStateView(
                    icon: Icons.schedule_outlined,
                    title: 'No scheduled emails',
                    subtitle:
                        'Compose an email and choose a delivery time.',
                    actionLabel: 'Compose email',
                    onAction: () => context.go('/compose'),
                  );
                }
                final int pending =
                    items.where((ScheduledEmail e) => e.isPending).length;
                final int failed = items
                    .where(
                      (ScheduledEmail e) =>
                          e.status == ScheduledEmailStatus.failed,
                    )
                    .length;
                return RefreshIndicator(
                  onRefresh: () =>
                      ref.read(scheduleControllerProvider.notifier).refresh(),
                  child: ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                    itemCount: items.length + 1,
                    itemBuilder: (BuildContext context, int index) {
                      if (index == 0) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            '$pending pending${failed > 0 ? ' • $failed failed' : ''} • ${items.length} total',
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        );
                      }
                      final ScheduledEmail item = items[index - 1];
                      final String subject = item.subject.trim().isEmpty
                          ? '(No subject)'
                          : item.subject.trim();
                      final Color statusColor = _statusColor(item.status);
                      final Color statusBackground =
                          _statusBackground(item.status);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: AppCard(
                          key: ValueKey<String>('scheduled-${item.id}'),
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
                                      color: statusBackground,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Icon(
                                      _statusIcon(item.status),
                                      color: statusColor,
                                      size: 21,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          subject,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontSize: 15,
                                            fontWeight: FontWeight.w800,
                                            color: AppColors.ink,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          'To ${item.recipientEmail}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  StatusPill(
                                    label: item.status.label,
                                    color: statusColor,
                                    background: statusBackground,
                                    dense: true,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: <Widget>[
                                  Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: <Widget>[
                                      Icon(
                                        item.status ==
                                                ScheduledEmailStatus.sent
                                            ? Icons.send_rounded
                                            : Icons.event_rounded,
                                        size: 16,
                                        color: AppColors.muted,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(
                                        _timingLine(item),
                                        style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.muted,
                                        ),
                                      ),
                                    ],
                                  ),
                                  if (item.attempts > 0 &&
                                      item.status != ScheduledEmailStatus.sent)
                                    StatusPill(
                                      label:
                                          '${item.attempts} attempt${item.attempts == 1 ? '' : 's'}',
                                      color: item.status ==
                                              ScheduledEmailStatus.failed
                                          ? AppColors.danger
                                          : AppColors.muted,
                                      background: item.status ==
                                              ScheduledEmailStatus.failed
                                          ? AppColors.dangerSoft
                                          : const Color(0xFFEEF2F7),
                                      dense: true,
                                    ),
                                  if (item.attachments.isNotEmpty)
                                    StatusPill(
                                      label:
                                          '${item.attachments.length} file${item.attachments.length == 1 ? '' : 's'}',
                                      color: AppColors.muted,
                                      background: const Color(0xFFEEF2F7),
                                      icon: Icons.attach_file_rounded,
                                      dense: true,
                                    ),
                                ],
                              ),
                              if ((item.cc ?? '').trim().isNotEmpty ||
                                  (item.bcc ?? '').trim().isNotEmpty) ...<Widget>[
                                const SizedBox(height: 6),
                                Text(
                                  <String>[
                                    if ((item.cc ?? '').trim().isNotEmpty)
                                      'Cc ${item.cc!.trim()}',
                                    if ((item.bcc ?? '').trim().isNotEmpty)
                                      'Bcc ${item.bcc!.trim()}',
                                  ].join(' • '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                              if (item.errorMessage != null &&
                                  item.errorMessage!.trim().isNotEmpty) ...<Widget>[
                                const SizedBox(height: 10),
                                InlineNotice(message: item.errorMessage!),
                              ],
                              const SizedBox(height: 12),
                              Wrap(
                                alignment: WrapAlignment.end,
                                spacing: 8,
                                runSpacing: 8,
                                children: <Widget>[
                                  if (item.canEdit)
                                    OutlinedButton.icon(
                                      key: ValueKey<String>(
                                        'edit-scheduled-${item.id}',
                                      ),
                                      onPressed: () =>
                                          _edit(context, ref, item),
                                      icon: const Icon(
                                        Icons.edit_outlined,
                                        size: 17,
                                      ),
                                      label: const Text('Edit'),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 42),
                                      ),
                                    ),
                                  if (item.canCancel)
                                    OutlinedButton.icon(
                                      key: ValueKey<String>(
                                        'cancel-scheduled-${item.id}',
                                      ),
                                      onPressed: () =>
                                          _cancel(context, ref, item),
                                      icon: const Icon(
                                        Icons.close_rounded,
                                        size: 17,
                                      ),
                                      label: const Text('Cancel email'),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 42),
                                        foregroundColor: AppColors.danger,
                                        side: const BorderSide(
                                          color: Color(0xFFF0B8B4),
                                        ),
                                      ),
                                    ),
                                  if (item.canRetry)
                                    FilledButton.icon(
                                      key: ValueKey<String>(
                                        'retry-scheduled-${item.id}',
                                      ),
                                      onPressed: () =>
                                          _retry(context, ref, item),
                                      icon: const Icon(
                                        Icons.refresh_rounded,
                                        size: 17,
                                      ),
                                      label: const Text('Retry delivery'),
                                      style: FilledButton.styleFrom(
                                        minimumSize: const Size(0, 42),
                                      ),
                                    ),
                                  if (item.canDelete)
                                    OutlinedButton.icon(
                                      key: ValueKey<String>(
                                        'delete-scheduled-${item.id}',
                                      ),
                                      onPressed: () =>
                                          _delete(context, ref, item),
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 17,
                                      ),
                                      label: const Text('Delete'),
                                      style: OutlinedButton.styleFrom(
                                        minimumSize: const Size(0, 42),
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _EditScheduledDialog extends StatefulWidget {
  const _EditScheduledDialog({required this.item});

  final ScheduledEmail item;

  @override
  State<_EditScheduledDialog> createState() => _EditScheduledDialogState();
}

class _EditScheduledDialogState extends State<_EditScheduledDialog> {
  late final TextEditingController _to;
  late final TextEditingController _cc;
  late final TextEditingController _bcc;
  late final TextEditingController _subject;
  late final TextEditingController _body;
  late DateTime _scheduledAt;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ScheduledEmail item = widget.item;
    _to = TextEditingController(text: item.recipientEmail);
    _cc = TextEditingController(text: item.cc ?? '');
    _bcc = TextEditingController(text: item.bcc ?? '');
    _subject = TextEditingController(text: item.subject);
    _body = TextEditingController(text: item.body);
    _scheduledAt = item.scheduledAt;
  }

  @override
  void dispose() {
    _to.dispose();
    _cc.dispose();
    _bcc.dispose();
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  Future<void> _pickDateTime() async {
    final DateTime now = DateTime.now();
    final DateTime suggestion = _scheduledAt.isBefore(now)
        ? now.add(const Duration(minutes: 5))
        : _scheduledAt;
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: DateTime(suggestion.year, suggestion.month, suggestion.day),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Select delivery date',
    );
    if (date == null || !mounted) return;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(suggestion),
      helpText: 'Select delivery time',
    );
    if (time == null || !mounted) return;
    setState(() {
      _scheduledAt =
          DateTime(date.year, date.month, date.day, time.hour, time.minute);
    });
  }

  void _submit() {
    final String validation = Validators.compose(
      to: _to.text,
      cc: _cc.text,
      bcc: _bcc.text,
      subject: _subject.text,
      body: _body.text,
      hasAttachments: widget.item.attachments.isNotEmpty,
    ) ??
        '';
    if (validation.isNotEmpty) {
      setState(() => _error = validation);
      return;
    }
    final String cc = _cc.text.trim();
    final String bcc = _bcc.text.trim();
    Navigator.of(context).pop(
      ScheduledEmailDraft(
        recipientEmail: _to.text.trim(),
        cc: cc.isEmpty ? null : cc,
        bcc: bcc.isEmpty ? null : bcc,
        subject: Validators.sanitizeHeaderValue(_subject.text),
        body: _body.text,
        attachments: widget.item.attachments,
        scheduledAt: _scheduledAt,
        timezone: widget.item.timezone,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Edit scheduled email'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          children: <Widget>[
            if (_error != null) ...<Widget>[
              InlineNotice(message: _error!),
              const SizedBox(height: 12),
            ],
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  TextField(
                    key: const Key('schedule_edit_to_field'),
                    controller: _to,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: 'To'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: TextField(
                          key: const Key('schedule_edit_cc_field'),
                          controller: _cc,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(labelText: 'Cc'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          key: const Key('schedule_edit_bcc_field'),
                          controller: _bcc,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(labelText: 'Bcc'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('schedule_edit_subject_field'),
                    controller: _subject,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(labelText: 'Subject'),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('schedule_edit_body_field'),
                    controller: _body,
                    minLines: 4,
                    maxLines: 10,
                    keyboardType: TextInputType.multiline,
                    decoration: const InputDecoration(
                      labelText: 'Message',
                      alignLabelWithHint: true,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            AppCard(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.schedule_send_rounded,
                    color: AppColors.primary,
                    size: 22,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'Delivery time',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          AppFormatters.scheduledDateTime(_scheduledAt),
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                  OutlinedButton(
                    key: const Key('schedule_edit_time_button'),
                    onPressed: _pickDateTime,
                    child: const Text('Change'),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: <Widget>[
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: const Key('schedule_edit_save_button'),
                    onPressed: _submit,
                    child: const Text('Save changes'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
