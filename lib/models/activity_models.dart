class ActivityLogEntry {
  const ActivityLogEntry({
    required this.id,
    required this.action,
    this.entityType,
    this.entityId,
    required this.description,
    required this.createdAt,
  });

  final String id;
  final String action;
  final String? entityType;
  final String? entityId;
  final String description;
  final DateTime createdAt;

  factory ActivityLogEntry.fromMap(Map<String, dynamic> map) {
    return ActivityLogEntry(
      id: map['id'].toString(),
      action: (map['action'] ?? '').toString(),
      entityType: map['entity_type']?.toString(),
      entityId: map['entity_id']?.toString(),
      description: (map['description'] ?? '').toString(),
      createdAt: DateTime.parse(map['created_at'].toString()).toLocal(),
    );
  }
}

class ConnectedAccount {
  const ConnectedAccount({
    required this.id,
    required this.provider,
    required this.providerAccountId,
    required this.email,
    required this.scopes,
    required this.status,
    this.lastSyncedAt,
    required this.connectedAt,
  });

  final String id;
  final String provider;
  final String providerAccountId;
  final String email;
  final List<String> scopes;
  final String status;
  final DateTime? lastSyncedAt;
  final DateTime connectedAt;

  bool get isConnected => status == 'connected';

  factory ConnectedAccount.fromMap(Map<String, dynamic> map) {
    return ConnectedAccount(
      id: map['id'].toString(),
      provider: (map['provider'] ?? 'gmail').toString(),
      providerAccountId: (map['provider_account_id'] ?? '').toString(),
      email: (map['email'] ?? '').toString(),
      scopes: ((map['scopes'] as List?) ?? const <dynamic>[])
          .map((dynamic value) => value.toString())
          .toList(growable: false),
      status: (map['status'] ?? 'connected').toString(),
      lastSyncedAt: map['last_synced_at'] == null
          ? null
          : DateTime.parse(map['last_synced_at'].toString()).toLocal(),
      connectedAt: DateTime.parse(map['connected_at'].toString()).toLocal(),
    );
  }
}

class NotificationPreferences {
  const NotificationPreferences({
    required this.userId,
    required this.newEmail,
    required this.scheduledEmail,
    required this.automationActivity,
    required this.pushEnabled,
    this.quietHoursStart,
    this.quietHoursEnd,
    this.utcOffsetMinutes = 0,
  });

  final String userId;
  final bool newEmail;
  final bool scheduledEmail;
  final bool automationActivity;
  final bool pushEnabled;

  /// `HH:mm:ss` strings from Postgres `time` columns, or null.
  final String? quietHoursStart;
  final String? quietHoursEnd;

  /// Minutes east of UTC used by the backend for quiet-hours calculations.
  final int utcOffsetMinutes;

  bool get hasQuietHours => quietHoursStart != null && quietHoursEnd != null;

  factory NotificationPreferences.fromMap(Map<String, dynamic> map) {
    return NotificationPreferences(
      userId: map['user_id'].toString(),
      newEmail: map['new_email'] != false,
      scheduledEmail: map['scheduled_email'] != false,
      automationActivity: map['automation_activity'] != false,
      pushEnabled: map['push_enabled'] == true,
      quietHoursStart: map['quiet_hours_start']?.toString(),
      quietHoursEnd: map['quiet_hours_end']?.toString(),
      utcOffsetMinutes: _asInt(map['utc_offset_minutes']),
    );
  }

  static int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '') ?? 0;
  }

  NotificationPreferences copyWith({
    bool? newEmail,
    bool? scheduledEmail,
    bool? automationActivity,
    bool? pushEnabled,
    Object? quietHoursStart = _unset,
    Object? quietHoursEnd = _unset,
    int? utcOffsetMinutes,
  }) {
    return NotificationPreferences(
      userId: userId,
      newEmail: newEmail ?? this.newEmail,
      scheduledEmail: scheduledEmail ?? this.scheduledEmail,
      automationActivity: automationActivity ?? this.automationActivity,
      pushEnabled: pushEnabled ?? this.pushEnabled,
      quietHoursStart: identical(quietHoursStart, _unset)
          ? this.quietHoursStart
          : quietHoursStart as String?,
      quietHoursEnd: identical(quietHoursEnd, _unset)
          ? this.quietHoursEnd
          : quietHoursEnd as String?,
      utcOffsetMinutes: utcOffsetMinutes ?? this.utcOffsetMinutes,
    );
  }

  static const Object _unset = Object();
}
