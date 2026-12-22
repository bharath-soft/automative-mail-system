import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/mail_models.dart';
import '../../models/template_models.dart';
import '../../providers/compose_controller.dart';
import '../../providers/gmail_controller.dart';
import '../../providers/template_controller.dart';
import '../../widgets/common/app_widgets.dart';

/// Compose screen backed by the real Gmail API (send, drafts) and Supabase
/// (scheduled email queue, reusable templates).
class ComposePage extends ConsumerStatefulWidget {
  const ComposePage({super.key});

  @override
  ConsumerState<ComposePage> createState() => _ComposePageState();
}

class _ComposePageState extends ConsumerState<ComposePage> {
  late final TextEditingController _toController;
  late final TextEditingController _ccController;
  late final TextEditingController _bccController;
  late final TextEditingController _subjectController;
  late final TextEditingController _bodyController;

  @override
  void initState() {
    super.initState();
    final ComposeState initial = ref.read(composeControllerProvider);
    _toController = TextEditingController(text: initial.to);
    _ccController = TextEditingController(text: initial.cc);
    _bccController = TextEditingController(text: initial.bcc);
    _subjectController = TextEditingController(text: initial.subject);
    _bodyController = TextEditingController(text: initial.body);
  }

  @override
  void dispose() {
    _toController.dispose();
    _ccController.dispose();
    _bccController.dispose();
    _subjectController.dispose();
    _bodyController.dispose();
    super.dispose();
  }

  void _syncController(TextEditingController controller, String value) {
    if (controller.text == value) return;
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  void _syncControllers(ComposeState next) {
    _syncController(_toController, next.to);
    _syncController(_ccController, next.cc);
    _syncController(_bccController, next.bcc);
    _syncController(_subjectController, next.subject);
    _syncController(_bodyController, next.body);
  }

  String _mimeForFilename(String filename) {
    final String lower = filename.toLowerCase();
    if (lower.endsWith('.pdf')) return 'application/pdf';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.txt')) return 'text/plain';
    if (lower.endsWith('.csv')) return 'text/csv';
    if (lower.endsWith('.doc')) return 'application/msword';
    if (lower.endsWith('.docx')) {
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    }
    if (lower.endsWith('.xls')) return 'application/vnd.ms-excel';
    if (lower.endsWith('.xlsx')) {
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    }
    if (lower.endsWith('.zip')) return 'application/zip';
    return 'application/octet-stream';
  }

  Future<void> _pickAttachments() async {
    try {
      final List<PlatformFile> files = await FilePicker.pickFiles();
      if (files.isEmpty || !mounted) return;
      final List<EmailAttachmentUpload> uploads = <EmailAttachmentUpload>[];
      for (final PlatformFile file in files) {
        final bytes = await file.readAsBytes();
        uploads.add(
          EmailAttachmentUpload(
            filename: file.name,
            mimeType: _mimeForFilename(file.name),
            bytes: bytes,
          ),
        );
      }
      if (!mounted) return;
      final String? error =
          ref.read(composeControllerProvider.notifier).addAttachments(uploads);
      if (error != null) {
        AppSnack.show(context, error, isError: true);
      }
    } catch (_) {
      if (mounted) {
        AppSnack.show(
          context,
          'Could not attach those files. Please try again.',
          isError: true,
        );
      }
    }
  }

  Future<void> _handleSend() async {
    final String? error = await ref.read(composeControllerProvider.notifier).send();
    if (!mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(context, 'Email sent via Gmail', isSuccess: true);
    }
  }

  Future<void> _handleSaveDraft() async {
    final String? error =
        await ref.read(composeControllerProvider.notifier).saveDraft();
    if (!mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(context, 'Draft saved', isSuccess: true);
    }
  }

  Future<DateTime?> _pickScheduleDateTime() async {
    final DateTime now = DateTime.now();
    final DateTime suggestion = now.add(const Duration(hours: 1));
    final DateTime? date = await showDatePicker(
      context: context,
      initialDate: DateTime(suggestion.year, suggestion.month, suggestion.day),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
      helpText: 'Select delivery date',
    );
    if (date == null || !mounted) return null;
    final TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(suggestion),
      helpText: 'Select delivery time',
    );
    if (time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  Future<void> _handleSchedule() async {
    final DateTime? when = await _pickScheduleDateTime();
    if (when == null || !mounted) return;
    final String? error =
        await ref.read(composeControllerProvider.notifier).schedule(when);
    if (!mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(
        context,
        'Email queued for ${AppFormatters.scheduledDateTime(when)}',
        isSuccess: true,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final ComposeState compose = ref.watch(composeControllerProvider);
    final GmailState gmail = ref.watch(gmailControllerProvider);
    final AsyncValue<List<EmailTemplate>> templatesAsync =
        ref.watch(emailTemplatesControllerProvider);

    ref.listen<ComposeState>(composeControllerProvider,
        (ComposeState? previous, ComposeState next) {
      _syncControllers(next);
    });

    return PageWidth(
      maxWidth: 920,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 100),
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'New message',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      gmail.isConnected && gmail.profile != null
                          ? 'Sending as ${gmail.profile!.emailAddress}'
                          : 'Connect Gmail to send and save drafts',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              if (gmail.isConnected)
                const StatusPill(
                  label: 'Gmail',
                  color: Color(0xFF1E8E5A),
                  background: AppColors.successSoft,
                  icon: Icons.verified_rounded,
                ),
            ],
          ),
          if (!gmail.isConnected) ...<Widget>[
            const SizedBox(height: 12),
            if (gmail.isConnecting)
              const InlineNotice(
                message: 'Connecting Gmail…',
                icon: Icons.sync_rounded,
                foreground: Color(0xFF31536F),
                background: AppColors.primarySoft,
                border: Color(0xFFCFE0F7),
              )
            else
              InlineNotice(
                message: gmail.status == GmailConnectionStatus.error &&
                        (gmail.connectionError ?? '').isNotEmpty
                    ? gmail.connectionError!
                    : 'Connect Gmail to send messages and save drafts. You can keep writing in the meantime.',
                icon: Icons.info_outline_rounded,
                foreground: const Color(0xFF31536F),
                background: AppColors.primarySoft,
                border: const Color(0xFFCFE0F7),
                actionLabel: 'Connect',
                onAction: () => ref
                    .read(gmailControllerProvider.notifier)
                    .connect(prompt: true),
              ),
          ],
          if (compose.isSending && compose.draftId != null) ...<Widget>[
            const SizedBox(height: 10),
          ],
          const SizedBox(height: 14),
          AppCard(
            showShadow: true,
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                if (compose.draftId != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Row(
                      children: <Widget>[
                        const StatusPill(
                          label: 'Editing draft',
                          color: Color(0xFF8A4B0F),
                          background: AppColors.amberSoft,
                          icon: Icons.drafts_rounded,
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: compose.isBusy
                              ? null
                              : () {
                                  ref
                                      .read(composeControllerProvider.notifier)
                                      .resetDraft();
                                },
                          child: const Text('Start over'),
                        ),
                      ],
                    ),
                  ),
                TextField(
                  key: const Key('compose_to_field'),
                  controller: _toController,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  onChanged: (String value) =>
                      ref.read(composeControllerProvider.notifier).setTo(value),
                  decoration: const InputDecoration(
                    labelText: 'To',
                    hintText: 'name@example.com, another@example.com',
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: compose.isBusy
                        ? null
                        : () => ref
                            .read(composeControllerProvider.notifier)
                            .toggleCcBcc(),
                    icon: Icon(
                      compose.showCcBcc
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                    ),
                    label: const Text('Cc / Bcc'),
                  ),
                ),
                if (compose.showCcBcc) ...<Widget>[
                  const SizedBox(height: 4),
                  TextField(
                    key: const Key('compose_cc_field'),
                    controller: _ccController,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    onChanged: (String value) =>
                        ref.read(composeControllerProvider.notifier).setCc(value),
                    decoration: const InputDecoration(
                      labelText: 'Cc',
                      hintText: 'Optional carbon copy',
                      prefixIcon: Icon(Icons.group_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('compose_bcc_field'),
                    controller: _bccController,
                    keyboardType: TextInputType.emailAddress,
                    textInputAction: TextInputAction.next,
                    onChanged: (String value) => ref
                        .read(composeControllerProvider.notifier)
                        .setBcc(value),
                    decoration: const InputDecoration(
                      labelText: 'Bcc',
                      hintText: 'Optional blind carbon copy',
                      prefixIcon: Icon(Icons.lock_outline_rounded),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                const SizedBox(height: 8),
                TextField(
                  key: const Key('compose_subject_field'),
                  controller: _subjectController,
                  textInputAction: TextInputAction.next,
                  onChanged: (String value) => ref
                      .read(composeControllerProvider.notifier)
                      .setSubject(value),
                  decoration: const InputDecoration(
                    labelText: 'Subject',
                    hintText: 'What is this email about?',
                    prefixIcon: Icon(Icons.subject_rounded),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('compose_body_field'),
                  controller: _bodyController,
                  minLines: 8,
                  maxLines: 14,
                  keyboardType: TextInputType.multiline,
                  onChanged: (String value) => ref
                      .read(composeControllerProvider.notifier)
                      .setBody(value),
                  decoration: const InputDecoration(
                    labelText: 'Write your message',
                    alignLabelWithHint: true,
                    hintText: 'Write a clear, friendly message…',
                  ),
                ),
                if (compose.attachments.isNotEmpty) ...<Widget>[
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: compose.attachments.asMap().entries.map(
                      (MapEntry<int, EmailAttachmentUpload> entry) {
                        final EmailAttachmentUpload attachment = entry.value;
                        return InputChip(
                          avatar: const Icon(
                            Icons.attach_file_rounded,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          label: Text(
                            '${attachment.filename} · ${AppFormatters.fileSize(attachment.size)}',
                          ),
                          onDeleted: compose.isBusy
                              ? null
                              : () => ref
                                  .read(composeControllerProvider.notifier)
                                  .removeAttachment(entry.key),
                          deleteButtonTooltipMessage:
                              'Remove ${attachment.filename}',
                        );
                      },
                    ).toList(growable: false),
                  ),
                ],
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    OutlinedButton.icon(
                      key: const Key('compose_attach_button'),
                      onPressed: compose.isBusy ? null : _pickAttachments,
                      icon: const Icon(Icons.attach_file_rounded, size: 18),
                      label: const Text('Attach files'),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        compose.attachments.isEmpty
                            ? 'Up to 20 MB total'
                            : '${compose.attachments.length} file${compose.attachments.length == 1 ? '' : 's'} attached',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (compose.hasContent && !compose.isBusy)
                      TextButton(
                        onPressed: () => ref
                            .read(composeControllerProvider.notifier)
                            .resetDraft(),
                        child: const Text('Clear'),
                      ),
                  ],
                ),
              ],
            ),
          ),
          if (compose.lastError != null) ...<Widget>[
            const SizedBox(height: 12),
            InlineNotice(message: compose.lastError!),
          ],
          const SizedBox(height: 14),
          _TemplatesPicker(
            templatesAsync: templatesAsync,
            onUse: (EmailTemplate template) {
              ref
                  .read(composeControllerProvider.notifier)
                  .applyTemplate(template);
              AppSnack.show(
                context,
                'Applied "${template.name}" template',
                isSuccess: true,
              );
            },
            onRetry: () =>
                ref.read(emailTemplatesControllerProvider.notifier).refresh(),
            onCreate: () => context.push('/more/templates'),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final Widget sendButton = FilledButton.icon(
                key: const Key('compose_send_button'),
                onPressed: compose.isBusy ? null : _handleSend,
                icon: compose.isSending
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.send_rounded, size: 18),
                label: Text(compose.isSending ? 'Sending…' : 'Send'),
              );
              final Widget draftButton = OutlinedButton.icon(
                key: const Key('compose_draft_button'),
                onPressed: compose.isBusy ? null : _handleSaveDraft,
                icon: compose.isSavingDraft
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.drafts_outlined, size: 18),
                label: Text(compose.isSavingDraft ? 'Saving…' : 'Save draft'),
              );
              final Widget scheduleButton = OutlinedButton.icon(
                key: const Key('compose_schedule_button'),
                onPressed: compose.isBusy ? null : _handleSchedule,
                icon: compose.isScheduling
                    ? const SizedBox(
                        width: 17,
                        height: 17,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.schedule_send_rounded, size: 18),
                label: Text(
                  compose.isScheduling ? 'Scheduling…' : 'Schedule email',
                ),
              );

              if (constraints.maxWidth >= 640) {
                return Row(
                  children: <Widget>[
                    Expanded(child: sendButton),
                    const SizedBox(width: 10),
                    Expanded(child: draftButton),
                    const SizedBox(width: 10),
                    Expanded(child: scheduleButton),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  sendButton,
                  const SizedBox(height: 10),
                  Row(
                    children: <Widget>[
                      Expanded(child: draftButton),
                      const SizedBox(width: 10),
                      Expanded(child: scheduleButton),
                    ],
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Padding(
                padding: EdgeInsets.only(top: 1),
                child: Icon(
                  Icons.lock_outline_rounded,
                  size: 14,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Messages are sent securely through the Gmail API. Scheduled emails are stored in your private Supabase workspace for a future delivery worker.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        fontSize: 11.5,
                      ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _TemplatesPicker extends StatelessWidget {
  const _TemplatesPicker({
    required this.templatesAsync,
    required this.onUse,
    required this.onRetry,
    required this.onCreate,
  });

  final AsyncValue<List<EmailTemplate>> templatesAsync;
  final ValueChanged<EmailTemplate> onUse;
  final VoidCallback onRetry;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Icon(
                Icons.auto_awesome_rounded,
                size: 18,
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Start with a template',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              TextButton(
                onPressed: onCreate,
                child: const Text('Manage'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          templatesAsync.when(
            loading: () => const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'Loading templates…',
                style: TextStyle(fontSize: 13, color: AppColors.muted),
              ),
            ),
            error: (Object error, StackTrace _) => Row(
              children: <Widget>[
                const Expanded(
                  child: Text(
                    'Templates could not be loaded.',
                    style: TextStyle(fontSize: 13, color: AppColors.muted),
                  ),
                ),
                TextButton(onPressed: onRetry, child: const Text('Retry')),
              ],
            ),
            data: (List<EmailTemplate> templates) {
              if (templates.isEmpty) {
                return Text(
                  'No templates yet. Create one to reuse common messages.',
                  style: Theme.of(context).textTheme.bodySmall,
                );
              }
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: templates
                    .map(
                      (EmailTemplate template) => ActionChip(
                        avatar: const Icon(
                          Icons.description_outlined,
                          size: 16,
                        ),
                        label: Text(template.name),
                        onPressed: () => onUse(template),
                      ),
                    )
                    .toList(growable: false),
              );
            },
          ),
        ],
      ),
    );
  }
}
