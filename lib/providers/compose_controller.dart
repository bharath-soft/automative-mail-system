import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/app_services.dart';
import '../core/errors/app_exception.dart';
import '../core/utils/formatters.dart';
import '../core/utils/validators.dart';
import '../models/mail_models.dart';
import '../models/scheduled_email.dart';
import '../models/template_models.dart';
import 'app_providers.dart';
import 'gmail_controller.dart';
import 'schedule_controller.dart';

class ComposeState {
  const ComposeState({
    this.to = '',
    this.cc = '',
    this.bcc = '',
    this.subject = '',
    this.body = '',
    this.attachments = const <EmailAttachmentUpload>[],
    this.showCcBcc = false,
    this.isSending = false,
    this.isSavingDraft = false,
    this.isScheduling = false,
    this.draftId,
    this.threadId,
    this.inReplyTo,
    this.references,
    this.lastError,
  });

  final String to;
  final String cc;
  final String bcc;
  final String subject;
  final String body;
  final List<EmailAttachmentUpload> attachments;
  final bool showCcBcc;
  final bool isSending;
  final bool isSavingDraft;
  final bool isScheduling;
  final String? draftId;
  final String? threadId;
  final String? inReplyTo;
  final String? references;
  final String? lastError;

  bool get isBusy => isSending || isSavingDraft || isScheduling;

  bool get hasContent =>
      to.trim().isNotEmpty ||
      cc.trim().isNotEmpty ||
      bcc.trim().isNotEmpty ||
      subject.trim().isNotEmpty ||
      body.trim().isNotEmpty ||
      attachments.isNotEmpty;

  static const Object _unset = Object();

  ComposeState copyWith({
    String? to,
    String? cc,
    String? bcc,
    String? subject,
    String? body,
    List<EmailAttachmentUpload>? attachments,
    bool? showCcBcc,
    bool? isSending,
    bool? isSavingDraft,
    bool? isScheduling,
    Object? draftId = _unset,
    Object? threadId = _unset,
    Object? inReplyTo = _unset,
    Object? references = _unset,
    Object? lastError = _unset,
  }) {
    return ComposeState(
      to: to ?? this.to,
      cc: cc ?? this.cc,
      bcc: bcc ?? this.bcc,
      subject: subject ?? this.subject,
      body: body ?? this.body,
      attachments: attachments ?? this.attachments,
      showCcBcc: showCcBcc ?? this.showCcBcc,
      isSending: isSending ?? this.isSending,
      isSavingDraft: isSavingDraft ?? this.isSavingDraft,
      isScheduling: isScheduling ?? this.isScheduling,
      draftId:
          identical(draftId, _unset) ? this.draftId : draftId as String?,
      threadId:
          identical(threadId, _unset) ? this.threadId : threadId as String?,
      inReplyTo:
          identical(inReplyTo, _unset) ? this.inReplyTo : inReplyTo as String?,
      references: identical(references, _unset)
          ? this.references
          : references as String?,
      lastError:
          identical(lastError, _unset) ? this.lastError : lastError as String?,
    );
  }
}

class ComposeController extends Notifier<ComposeState> {
  static const int maxAttachmentBytes = 20 * 1024 * 1024;

  @override
  ComposeState build() => const ComposeState();

  void setTo(String value) => state = state.copyWith(to: value, lastError: null);
  void setCc(String value) => state = state.copyWith(cc: value, lastError: null);
  void setBcc(String value) =>
      state = state.copyWith(bcc: value, lastError: null);
  void setSubject(String value) =>
      state = state.copyWith(subject: value, lastError: null);
  void setBody(String value) =>
      state = state.copyWith(body: value, lastError: null);
  void toggleCcBcc() =>
      state = state.copyWith(showCcBcc: !state.showCcBcc, lastError: null);
  void clearError() => state = state.copyWith(lastError: null);

  void resetDraft() {
    if (state.isBusy) return;
    state = const ComposeState();
  }

  void applyTemplate(EmailTemplate template) {
    state = state.copyWith(
      subject: template.subject,
      body: template.body,
      lastError: null,
    );
  }

  void prefillReply(EmailMessage message) {
    final String subject = message.subject.trim();
    final String replySubject = subject.toLowerCase().startsWith('re:')
        ? subject
        : 'Re: ${subject.isEmpty ? '(No subject)' : subject}';
    final String quoted = message.body
        .split('\n')
        .map((String line) => '> $line')
        .join('\n');
    final String header = message.rfcMessageId == null
        ? 'On ${AppFormatters.fullDateTime(message.timestamp)}, '
            '${message.from.displayName} <${message.from.email}> wrote:'
        : 'On ${AppFormatters.fullDateTime(message.timestamp)}, '
            '${message.from.displayName} <${message.from.email}> wrote:';
    final String references = <String>[
      if ((message.references ?? '').trim().isNotEmpty)
        message.references!.trim(),
      if ((message.rfcMessageId ?? '').trim().isNotEmpty)
        message.rfcMessageId!.trim(),
    ].join(' ');
    state = ComposeState(
      to: message.from.email,
      subject: replySubject,
      body: '\n\n$header\n$quoted',
      showCcBcc: false,
      threadId: message.threadId,
      inReplyTo: message.rfcMessageId,
      references: references.isEmpty ? null : references,
    );
  }

  /// Loads a Gmail draft back into the composer for editing and re-saving.
  void prefillDraft(EmailMessage message) {
    state = ComposeState(
      to: message.to.map((MailAddress a) => a.email).join(', '),
      cc: message.cc.map((MailAddress a) => a.email).join(', '),
      bcc: message.bcc.map((MailAddress a) => a.email).join(', '),
      subject: message.subject,
      body: message.body,
      showCcBcc: message.cc.isNotEmpty || message.bcc.isNotEmpty,
      draftId: message.draftId,
      threadId: message.threadId,
      inReplyTo: message.rfcMessageId,
      references: message.references,
    );
  }

  void prefillForward(EmailMessage message) {
    final String subject = message.subject.trim();
    final String forwardSubject = subject.toLowerCase().startsWith('fwd:')
        ? subject
        : 'Fwd: ${subject.isEmpty ? '(No subject)' : subject}';
    final String body = '\n\n---------- Forwarded message ----------\n'
        'From: ${message.from}\n'
        'Date: ${AppFormatters.fullDateTime(message.timestamp)}\n'
        'Subject: ${message.displaySubject}\n'
        'To: ${message.to.map((MailAddress a) => a.toString()).join(', ')}\n\n'
        '${message.body}';
    state = ComposeState(
      subject: forwardSubject,
      body: body,
      showCcBcc: false,
    );
  }

  /// Adds picked files while enforcing a combined 20 MB limit.
  String? addAttachments(List<EmailAttachmentUpload> additions) {
    if (additions.isEmpty) return null;
    int total = state.attachments.fold<int>(
      0,
      (int sum, EmailAttachmentUpload a) => sum + a.size,
    );
    final List<EmailAttachmentUpload> accepted =
        List<EmailAttachmentUpload>.of(state.attachments);
    for (final EmailAttachmentUpload attachment in additions) {
      total += attachment.size;
      if (total > maxAttachmentBytes) {
        const String message =
            'Attachments are limited to 20 MB in total. Remove a file and try again.';
        state = state.copyWith(lastError: message);
        return message;
      }
      accepted.add(attachment);
    }
    state = state.copyWith(
      attachments: List<EmailAttachmentUpload>.unmodifiable(accepted),
      lastError: null,
    );
    return null;
  }

  void removeAttachment(int index) {
    if (index < 0 || index >= state.attachments.length) return;
    final List<EmailAttachmentUpload> list =
        List<EmailAttachmentUpload>.of(state.attachments)..removeAt(index);
    state = state.copyWith(
      attachments: List<EmailAttachmentUpload>.unmodifiable(list),
      lastError: null,
    );
  }

  EmailDraft _buildDraft(String? fromEmail) {
    return EmailDraft(
      to: state.to,
      cc: state.cc,
      bcc: state.bcc,
      subject: state.subject,
      body: state.body,
      attachments: state.attachments,
      fromEmail: fromEmail,
      inReplyTo: state.inReplyTo,
      references: state.references,
      threadId: state.threadId,
    );
  }

  String _fail(String message, {bool sending = false, bool draft = false, bool scheduling = false}) {
    state = state.copyWith(
      isSending: sending ? false : null,
      isSavingDraft: draft ? false : null,
      isScheduling: scheduling ? false : null,
      lastError: message,
    );
    return message;
  }

  Future<String?> send() async {
    if (state.isBusy) return 'Please wait for the current action to finish.';
    final GmailState gmail = ref.read(gmailControllerProvider);
    if (!gmail.isConnected) {
      state = state.copyWith(lastError: 'Connect Gmail before sending.');
      return 'Connect Gmail before sending.';
    }
    final String? validation = Validators.compose(
      to: state.to,
      cc: state.cc,
      bcc: state.bcc,
      subject: state.subject,
      body: state.body,
      hasAttachments: state.attachments.isNotEmpty,
    );
    if (validation != null) {
      state = state.copyWith(lastError: validation);
      return validation;
    }

    state = state.copyWith(isSending: true, lastError: null);
    final AppServices services = ref.read(appServicesProvider);
    final String? draftId = state.draftId;
    try {
      await services.gmail.sendEmail(
        _buildDraft(gmail.profile?.emailAddress),
      );
      if (draftId != null && draftId.isNotEmpty) {
        try {
          await services.gmail.deleteDraft(draftId);
        } catch (_) {
          // The message was sent; cleaning up a previously saved draft is best
          // effort and must not report the send as failed.
        }
      }
      try {
        await services.activity.log(
          action: 'email_sent',
          entityType: 'email',
          description: 'Sent "${Validators.sanitizeHeaderValue(state.subject)}"'
              ' to ${state.to.trim()}',
        );
      } catch (_) {
        // Activity logging must never fail a send.
      }
      if (ref.mounted) state = const ComposeState();
      return null;
    } on AppException catch (error) {
      ref.read(gmailControllerProvider.notifier).handleExternalFailure(error);
      if (!ref.mounted) return error.message;
      return _fail(error.message, sending: true);
    } catch (_) {
      if (!ref.mounted) return 'Could not send this email. Please try again.';
      return _fail(
        'Could not send this email. Check your connection and try again.',
        sending: true,
      );
    }
  }

  Future<String?> saveDraft() async {
    if (state.isBusy) return 'Please wait for the current action to finish.';
    final GmailState gmail = ref.read(gmailControllerProvider);
    if (!gmail.isConnected) {
      state = state.copyWith(lastError: 'Connect Gmail before saving a draft.');
      return 'Connect Gmail before saving a draft.';
    }
    if (!state.hasContent) {
      const String message = 'Write something before saving a draft.';
      state = state.copyWith(lastError: message);
      return message;
    }
    if (state.to.trim().isNotEmpty &&
        Validators.invalidEmails(state.to).isNotEmpty) {
      final String message =
          'Check the recipient address: ${Validators.invalidEmails(state.to).first}';
      state = state.copyWith(lastError: message);
      return message;
    }
    if (state.cc.trim().isNotEmpty &&
        Validators.invalidEmails(state.cc).isNotEmpty) {
      final String message =
          'Check the Cc address: ${Validators.invalidEmails(state.cc).first}';
      state = state.copyWith(lastError: message);
      return message;
    }
    if (state.bcc.trim().isNotEmpty &&
        Validators.invalidEmails(state.bcc).isNotEmpty) {
      final String message =
          'Check the Bcc address: ${Validators.invalidEmails(state.bcc).first}';
      state = state.copyWith(lastError: message);
      return message;
    }

    state = state.copyWith(isSavingDraft: true, lastError: null);
    final AppServices services = ref.read(appServicesProvider);
    final EmailDraft draft = _buildDraft(gmail.profile?.emailAddress);
    try {
      String draftId = state.draftId ?? '';
      if (draftId.isEmpty) {
        draftId = await services.gmail.saveDraft(draft);
      } else {
        await services.gmail.updateDraft(draftId, draft);
      }
      if (!ref.mounted) return null;
      state = state.copyWith(
        isSavingDraft: false,
        draftId: draftId,
        lastError: null,
      );
      return null;
    } on AppException catch (error) {
      ref.read(gmailControllerProvider.notifier).handleExternalFailure(error);
      if (!ref.mounted) return error.message;
      return _fail(error.message, draft: true);
    } catch (_) {
      if (!ref.mounted) return 'Could not save this draft. Please try again.';
      return _fail(
        'Could not save this draft. Check your connection and try again.',
        draft: true,
      );
    }
  }

  Future<String?> schedule(DateTime scheduledAt) async {
    if (state.isBusy) return 'Please wait for the current action to finish.';
    final GmailState gmail = ref.read(gmailControllerProvider);
    if (!gmail.isConnected) {
      const String message = 'Connect Gmail before scheduling emails.';
      state = state.copyWith(lastError: message);
      return message;
    }
    final String? validation = Validators.compose(
      to: state.to,
      cc: state.cc,
      bcc: state.bcc,
      subject: state.subject,
      body: state.body,
      hasAttachments: state.attachments.isNotEmpty,
    );
    if (validation != null) {
      state = state.copyWith(lastError: validation);
      return validation;
    }
    if (!scheduledAt.isAfter(DateTime.now())) {
      const String message = 'Choose a future date and time for delivery.';
      state = state.copyWith(lastError: message);
      return message;
    }

    state = state.copyWith(isScheduling: true, lastError: null);
    final AppServices services = ref.read(appServicesProvider);
    try {
      await services.schedule.create(
        ScheduledEmailDraft(
          recipientEmail: state.to.trim(),
          cc: state.cc.trim().isEmpty ? null : state.cc.trim(),
          bcc: state.bcc.trim().isEmpty ? null : state.bcc.trim(),
          subject: state.subject.trim(),
          body: state.body,
          attachments: state.attachments
              .map((EmailAttachmentUpload attachment) => <String, dynamic>{
                    'name': attachment.filename,
                    'mime_type': attachment.mimeType,
                    'size': attachment.size,
                  })
              .toList(growable: false),
          scheduledAt: scheduledAt,
          timezone: _timezoneLabel(),
        ),
      );
      try {
        await services.activity.log(
          action: 'email_scheduled',
          entityType: 'scheduled_email',
          description:
              'Scheduled "${Validators.sanitizeHeaderValue(state.subject)}"'
              ' for ${AppFormatters.scheduledDateTime(scheduledAt)}',
        );
      } catch (_) {
        // Activity logging must never fail scheduling.
      }
      if (ref.mounted) {
        state = const ComposeState();
        ref.invalidate(scheduleControllerProvider);
      }
      return null;
    } on AppException catch (error) {
      if (!ref.mounted) return error.message;
      return _fail(error.message, scheduling: true);
    } catch (_) {
      if (!ref.mounted) {
        return 'Could not schedule this email. Please try again.';
      }
      return _fail(
        'Could not schedule this email. Check your connection and try again.',
        scheduling: true,
      );
    }
  }

  String _timezoneLabel() {
    final Duration offset = DateTime.now().timeZoneOffset;
    final String sign = offset.isNegative ? '-' : '+';
    final Duration absolute = offset.abs();
    final String hours = absolute.inHours.toString().padLeft(2, '0');
    final String minutes =
        (absolute.inMinutes % 60).toString().padLeft(2, '0');
    final String name = DateTime.now().timeZoneName;
    return 'UTC$sign$hours:$minutes${name.isEmpty ? '' : ' ($name)'}';
  }
}

final NotifierProvider<ComposeController, ComposeState> composeControllerProvider =
    NotifierProvider<ComposeController, ComposeState>(ComposeController.new);
