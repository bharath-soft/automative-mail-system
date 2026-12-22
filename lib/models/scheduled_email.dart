enum ScheduledEmailStatus { scheduled, sending, sent, cancelled, failed }

extension ScheduledEmailStatusX on ScheduledEmailStatus {
  String get value => name;

  String get label {
    switch (this) {
      case ScheduledEmailStatus.scheduled:
        return 'Scheduled';
      case ScheduledEmailStatus.sending:
        return 'Sending';
      case ScheduledEmailStatus.sent:
        return 'Sent';
      case ScheduledEmailStatus.cancelled:
        return 'Cancelled';
      case ScheduledEmailStatus.failed:
        return 'Failed';
    }
  }

  static ScheduledEmailStatus fromValue(String? value) {
    return ScheduledEmailStatus.values.firstWhere(
      (ScheduledEmailStatus status) => status.value == value,
      orElse: () => ScheduledEmailStatus.scheduled,
    );
  }
}

class ScheduledEmail {
  const ScheduledEmail({
    required this.id,
    required this.recipientEmail,
    this.cc,
    this.bcc,
    required this.subject,
    required this.body,
    required this.attachments,
    required this.scheduledAt,
    required this.timezone,
    required this.status,
    this.gmailMessageId,
    this.errorMessage,
    this.sentAt,
    this.attempts = 0,
    this.lastAttemptAt,
    this.nextAttemptAt,
    required this.createdAt,
  });

  final String id;
  final String recipientEmail;
  final String? cc;
  final String? bcc;
  final String subject;
  final String body;
  final List<Map<String, dynamic>> attachments;
  final DateTime scheduledAt;
  final String timezone;
  final ScheduledEmailStatus status;
  final String? gmailMessageId;
  final String? errorMessage;
  final DateTime? sentAt;

  /// Number of delivery attempts claimed by the automation engine.
  final int attempts;
  final DateTime? lastAttemptAt;

  /// When the engine will next try a failed delivery (null = at scheduledAt).
  final DateTime? nextAttemptAt;
  final DateTime createdAt;

  bool get isPending => status == ScheduledEmailStatus.scheduled;
  bool get canEdit => status == ScheduledEmailStatus.scheduled;
  bool get canCancel => status == ScheduledEmailStatus.scheduled;
  bool get canRetry =>
      status == ScheduledEmailStatus.failed ||
      status == ScheduledEmailStatus.cancelled;
  bool get canDelete => !isPending && status != ScheduledEmailStatus.sending;

  factory ScheduledEmail.fromMap(Map<String, dynamic> map) {
    return ScheduledEmail(
      id: map['id'].toString(),
      recipientEmail: (map['recipient_email'] ?? '').toString(),
      cc: map['cc']?.toString(),
      bcc: map['bcc']?.toString(),
      subject: (map['subject'] ?? '').toString(),
      body: (map['body'] ?? '').toString(),
      attachments: ((map['attachments'] as List?) ?? const <dynamic>[])
          .whereType<Map>()
          .map((Map value) => Map<String, dynamic>.from(value))
          .toList(growable: false),
      scheduledAt:
          DateTime.parse(map['scheduled_at'].toString()).toLocal(),
      timezone: (map['timezone'] ?? 'UTC').toString(),
      status: ScheduledEmailStatusX.fromValue(map['status']?.toString()),
      gmailMessageId: map['gmail_message_id']?.toString(),
      errorMessage: map['error_message']?.toString(),
      sentAt: map['sent_at'] == null
          ? null
          : DateTime.parse(map['sent_at'].toString()).toLocal(),
      attempts: _asInt(map['attempts']),
      lastAttemptAt: map['last_attempt_at'] == null
          ? null
          : DateTime.tryParse(map['last_attempt_at'].toString())?.toLocal(),
      nextAttemptAt: map['next_attempt_at'] == null
          ? null
          : DateTime.tryParse(map['next_attempt_at'].toString())?.toLocal(),
      createdAt: DateTime.parse(map['created_at'].toString()).toLocal(),
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }
}

class ScheduledEmailDraft {
  const ScheduledEmailDraft({
    required this.recipientEmail,
    this.cc,
    this.bcc,
    required this.subject,
    required this.body,
    this.attachments = const <Map<String, dynamic>>[],
    required this.scheduledAt,
    required this.timezone,
  });

  final String recipientEmail;
  final String? cc;
  final String? bcc;
  final String subject;
  final String body;
  final List<Map<String, dynamic>> attachments;
  final DateTime scheduledAt;
  final String timezone;

  /// Draft used when editing an existing scheduled email without touching its
  /// attachments.
  factory ScheduledEmailDraft.fromScheduled(
    ScheduledEmail item, {
    String? recipientEmail,
    String? cc,
    String? bcc,
    String? subject,
    String? body,
    DateTime? scheduledAt,
  }) {
    return ScheduledEmailDraft(
      recipientEmail: recipientEmail ?? item.recipientEmail,
      cc: cc ?? item.cc,
      bcc: bcc ?? item.bcc,
      subject: subject ?? item.subject,
      body: body ?? item.body,
      attachments: item.attachments,
      scheduledAt: scheduledAt ?? item.scheduledAt,
      timezone: item.timezone,
    );
  }
}
