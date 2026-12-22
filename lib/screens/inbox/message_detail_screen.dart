import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/mail_models.dart';
import '../../providers/compose_controller.dart';
import '../../providers/gmail_controller.dart';
import '../../widgets/common/app_widgets.dart';

/// Full email view with real Gmail actions: star, read/unread, archive, bin,
/// restore, permanent delete, attachment downloads, reply and forward.
class MessageDetailScreen extends ConsumerStatefulWidget {
  const MessageDetailScreen({
    super.key,
    required this.messageId,
    this.folderHint,
  });

  final String messageId;
  final MailFolder? folderHint;

  @override
  ConsumerState<MessageDetailScreen> createState() =>
      _MessageDetailScreenState();
}

class _MessageDetailScreenState extends ConsumerState<MessageDetailScreen> {
  EmailMessage? _message;
  String? _error;
  bool _loading = true;
  bool _downloading = false;

  @override
  void initState() {
    super.initState();
    Future<void>.microtask(_load);
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final EmailMessage message = await ref
          .read(gmailControllerProvider.notifier)
          .fetchMessage(widget.messageId, folderOverride: widget.folderHint);
      if (!mounted) return;
      setState(() {
        _message = message;
        _loading = false;
      });
      if (!message.isRead && !message.isDraft) {
        _markRead(message);
      }
    } on AppException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load this email. Please try again.';
        _loading = false;
      });
    }
  }

  Future<void> _markRead(EmailMessage message) async {
    final String? error = await ref
        .read(gmailControllerProvider.notifier)
        .setRead(message.id, true, fallback: message);
    if (!mounted || _message?.id != message.id) return;
    if (error == null) {
      final Set<String> labels = _message!.labelIds.toSet()..remove('UNREAD');
      setState(() {
        _message = _message!.copyWith(labelIds: labels.toList(growable: false));
      });
    }
  }

  void _updateLabels(Set<String> labels) {
    if (_message == null) return;
    setState(() {
      _message = _message!.copyWith(labelIds: labels.toList(growable: false));
    });
  }

  Future<void> _toggleStar() async {
    final EmailMessage? current = _message;
    if (current == null) return;
    final bool makeStarred = !current.isStarred;
    final Set<String> labels = current.labelIds.toSet();
    if (makeStarred) {
      labels.add('STARRED');
    } else {
      labels.remove('STARRED');
    }
    _updateLabels(labels);
    final String? error = await ref
        .read(gmailControllerProvider.notifier)
        .toggleStar(current);
    if (!mounted) return;
    if (error != null) {
      final Set<String> revert = current.labelIds.toSet();
      _updateLabels(revert);
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(
        context,
        makeStarred ? 'Added star' : 'Removed star',
        isSuccess: true,
      );
    }
  }

  Future<void> _toggleRead() async {
    final EmailMessage? current = _message;
    if (current == null) return;
    final bool makeRead = !current.isRead;
    final Set<String> labels = current.labelIds.toSet();
    if (makeRead) {
      labels.remove('UNREAD');
    } else {
      labels.add('UNREAD');
    }
    _updateLabels(labels);
    final String? error = await ref
        .read(gmailControllerProvider.notifier)
        .setRead(current.id, makeRead, fallback: current);
    if (!mounted) return;
    if (error != null) {
      _updateLabels(current.labelIds.toSet());
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(
        context,
        makeRead ? 'Marked as read' : 'Marked as unread',
        isSuccess: true,
      );
    }
  }

  Future<void> _archive() async {
    final EmailMessage? current = _message;
    if (current == null) return;
    final String? error = await ref
        .read(gmailControllerProvider.notifier)
        .archive(current);
    if (!mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
      return;
    }
    final Set<String> labels = current.labelIds.toSet()..remove('INBOX');
    _updateLabels(labels);
    AppSnack.show(context, 'Conversation archived', isSuccess: true);
  }

  Future<void> _toggleTrash() async {
    final EmailMessage? current = _message;
    if (current == null) return;
    final bool restore = current.isInTrash;
    final String? error = restore
        ? await ref.read(gmailControllerProvider.notifier).untrash(current)
        : await ref.read(gmailControllerProvider.notifier).trash(current);
    if (!mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
      return;
    }
    final Set<String> labels = current.labelIds.toSet();
    if (restore) {
      labels
        ..remove('TRASH')
        ..add('INBOX');
    } else {
      labels
        ..remove('INBOX')
        ..add('TRASH');
    }
    _updateLabels(labels);
    AppSnack.show(
      context,
      restore ? 'Restored to Inbox' : 'Moved to Bin',
      isSuccess: true,
    );
  }

  Future<void> _deleteForever() async {
    final EmailMessage? current = _message;
    if (current == null) return;
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Delete forever?',
      message:
          'This permanently deletes "${current.displaySubject}" from your Gmail account. This cannot be undone.',
      confirmLabel: 'Delete forever',
    );
    if (!confirmed || !mounted) return;
    final String? error = await ref
        .read(gmailControllerProvider.notifier)
        .deleteForever(current);
    if (!mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
      return;
    }
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/inbox');
    }
  }

  void _reply(EmailMessage message) {
    ref.read(composeControllerProvider.notifier).prefillReply(message);
    context.go('/compose');
  }

  void _forward(EmailMessage message) {
    ref.read(composeControllerProvider.notifier).prefillForward(message);
    context.go('/compose');
  }

  void _editDraft(EmailMessage message) {
    ref.read(composeControllerProvider.notifier).prefillDraft(message);
    context.go('/compose');
  }

  Future<void> _downloadAttachment(MailAttachment attachment) async {
    final EmailMessage? message = _message;
    final String? attachmentId = attachment.attachmentId;
    if (message == null || attachmentId == null || _downloading) return;
    setState(() => _downloading = true);
    try {
      final Uint8List bytes = await ref
          .read(gmailControllerProvider.notifier)
          .fetchAttachment(
            messageId: message.id,
            attachmentId: attachmentId,
          );
      if (!mounted) return;
      await FilePicker.saveFile(
        fileName: attachment.filename,
        bytes: bytes,
        mimeType: attachment.mimeType,
        dialogTitle: 'Save ${attachment.filename}',
      );
      if (!mounted) return;
      AppSnack.show(
        context,
        '${attachment.filename} is ready to open',
        isSuccess: true,
      );
    } on GmailApiException catch (error) {
      if (mounted) AppSnack.show(context, error.message, isError: true);
    } on AppException catch (error) {
      if (mounted) AppSnack.show(context, error.message, isError: true);
    } catch (_) {
      if (mounted) {
        AppSnack.show(
          context,
          'Could not download this attachment. Please try again.',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _onMenuSelected(String value) async {
    switch (value) {
      case 'archive':
        await _archive();
        break;
      case 'trash':
        await _toggleTrash();
        break;
      case 'delete':
        await _deleteForever();
        break;
      case 'edit_draft':
        final EmailMessage? message = _message;
        if (message != null) _editDraft(message);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final EmailMessage? message = _message;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Email details'),
        actions: <Widget>[
          if (message != null) ...<Widget>[
            IconButton(
              key: const Key('detail_star_button'),
              tooltip: message.isStarred ? 'Unstar' : 'Star',
              onPressed: _toggleStar,
              icon: Icon(
                message.isStarred
                    ? Icons.star_rounded
                    : Icons.star_border_rounded,
                color: message.isStarred ? AppColors.amber : null,
              ),
            ),
            IconButton(
              key: const Key('detail_read_button'),
              tooltip: message.isRead ? 'Mark as unread' : 'Mark as read',
              onPressed: _toggleRead,
              icon: Icon(
                message.isRead
                    ? Icons.mark_email_unread_outlined
                    : Icons.drafts_outlined,
              ),
            ),
            PopupMenuButton<String>(
              key: const Key('detail_more_button'),
              tooltip: 'More actions',
              onSelected: _onMenuSelected,
              itemBuilder: (BuildContext context) => <PopupMenuEntry<String>>[
                if (message.isDraft)
                  const PopupMenuItem<String>(
                    value: 'edit_draft',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.edit_outlined),
                      title: Text('Edit draft'),
                    ),
                  ),
                if (!message.isDraft && message.isInInbox)
                  const PopupMenuItem<String>(
                    value: 'archive',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.archive_outlined),
                      title: Text('Archive'),
                    ),
                  ),
                if (!message.isDraft)
                  PopupMenuItem<String>(
                    value: 'trash',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        message.isInTrash
                            ? Icons.restore_from_trash_rounded
                            : Icons.delete_outline_rounded,
                      ),
                      title: Text(
                        message.isInTrash ? 'Restore to Inbox' : 'Move to Bin',
                      ),
                    ),
                  ),
                if (message.isInTrash)
                  const PopupMenuItem<String>(
                    value: 'delete',
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        Icons.delete_forever_rounded,
                        color: AppColors.danger,
                      ),
                      title: Text(
                        'Delete forever',
                        style: TextStyle(color: AppColors.danger),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 4),
          ],
        ],
      ),
      body: _buildBody(message),
    );
  }

  Widget _buildBody(EmailMessage? message) {
    if (_loading) {
      return const LoadingStateView(message: 'Opening email…');
    }
    if (_error != null || message == null) {
      return ErrorStateView(
        title: 'Could not open email',
        message: _error ?? 'This email is not available.',
        onRetry: _load,
      );
    }

    return PageWidth(
      maxWidth: 900,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppCard(
              showShadow: true,
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: <Widget>[
                      if (message.isDraft)
                        const StatusPill(
                          label: 'Draft',
                          color: Color(0xFF8A4B0F),
                          background: AppColors.amberSoft,
                          icon: Icons.drafts_rounded,
                        ),
                      if (message.isInTrash)
                        const StatusPill(
                          label: 'In Bin',
                          color: Color(0xFF8C1D18),
                          background: AppColors.dangerSoft,
                          icon: Icons.delete_outline_rounded,
                        ),
                      if (message.isStarred)
                        const StatusPill(
                          label: 'Starred',
                          color: Color(0xFF8A5A07),
                          background: AppColors.amberSoft,
                          icon: Icons.star_rounded,
                        ),
                    ],
                  ),
                  if (message.isDraft || message.isInTrash || message.isStarred)
                    const SizedBox(height: 10),
                  SelectableText(
                    message.displaySubject,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 16),
                  _SenderRow(message: message),
                  const Divider(height: 28),
                  _RecipientLines(message: message),
                  const SizedBox(height: 18),
                  SelectableText(
                    message.body.trim().isEmpty
                        ? '(This message has no text content.)'
                        : message.body,
                    style: const TextStyle(
                      fontSize: 15,
                      height: 1.65,
                      color: AppColors.ink,
                    ),
                  ),
                  if (message.attachments.isNotEmpty) ...<Widget>[
                    const SizedBox(height: 24),
                    Row(
                      children: <Widget>[
                        const Icon(
                          Icons.attach_file_rounded,
                          size: 18,
                          color: AppColors.muted,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${message.attachments.length} attachment${message.attachments.length == 1 ? '' : 's'}',
                          style: Theme.of(context)
                              .textTheme
                              .titleSmall
                              ?.copyWith(color: AppColors.muted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    ...message.attachments.map(
                      (MailAttachment attachment) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _AttachmentCard(
                          attachment: attachment,
                          downloading: _downloading,
                          onDownload: attachment.attachmentId == null
                              ? null
                              : () => _downloadAttachment(attachment),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (message.isDraft)
              FilledButton.icon(
                key: const Key('detail_edit_draft_button'),
                onPressed: () => _editDraft(message),
                icon: const Icon(Icons.edit_rounded, size: 18),
                label: const Text('Edit draft in Compose'),
              )
            else if (!message.isDraft && !message.isInTrash)
              AppCard(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: FilledButton.tonalIcon(
                        key: const Key('detail_reply_button'),
                        onPressed: () => _reply(message),
                        icon: const Icon(Icons.reply_rounded, size: 19),
                        label: const Text('Reply'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('detail_forward_button'),
                        onPressed: () => _forward(message),
                        icon: const Icon(Icons.forward_rounded, size: 19),
                        label: const Text('Forward'),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SenderRow extends StatelessWidget {
  const _SenderRow({required this.message});

  final EmailMessage message;

  @override
  Widget build(BuildContext context) {
    const Color avatarColor = AppColors.primary;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        CircleAvatar(
          radius: 22,
          backgroundColor: avatarColor.withValues(alpha: 0.13),
          child: Text(
            message.from.initial,
            style: const TextStyle(
              color: avatarColor,
              fontWeight: FontWeight.w800,
              fontSize: 16,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      message.from.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: AppColors.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    AppFormatters.mailListTime(message.timestamp),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                message.from.email,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
              ),
              const SizedBox(height: 4),
              Text(
                AppFormatters.fullDateTime(message.timestamp),
                style: const TextStyle(fontSize: 11.5, color: AppColors.faint),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RecipientLines extends StatelessWidget {
  const _RecipientLines({required this.message});

  final EmailMessage message;

  String _join(List<MailAddress> addresses) =>
      addresses.map((MailAddress a) => a.toString()).join(', ');

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _RecipientLine(label: 'To', value: _join(message.to)),
        if (message.cc.isNotEmpty)
          _RecipientLine(label: 'Cc', value: _join(message.cc)),
        if (message.bcc.isNotEmpty)
          _RecipientLine(label: 'Bcc', value: _join(message.bcc)),
      ],
    );
  }
}

class _RecipientLine extends StatelessWidget {
  const _RecipientLine({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 34,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: AppColors.muted,
              ),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              value.isEmpty ? '(none)' : value,
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.muted,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachmentCard extends StatelessWidget {
  const _AttachmentCard({
    required this.attachment,
    required this.downloading,
    required this.onDownload,
  });

  final MailAttachment attachment;
  final bool downloading;
  final VoidCallback? onDownload;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(11),
            ),
            child: const Icon(
              Icons.insert_drive_file_outlined,
              color: AppColors.primary,
              size: 20,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  attachment.filename,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  AppFormatters.fileSize(attachment.size),
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          if (onDownload != null)
            IconButton(
              tooltip: 'Download ${attachment.filename}',
              onPressed: downloading ? null : onDownload,
              icon: Icon(
                downloading
                    ? Icons.hourglass_bottom_rounded
                    : Icons.download_rounded,
                color: AppColors.primary,
              ),
            ),
        ],
      ),
    );
  }
}
