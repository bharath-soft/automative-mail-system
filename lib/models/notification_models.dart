/// In-app notification record created by the AutoMail backend.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.userId,
    required this.title,
    required this.body,
    required this.type,
    required this.isRead,
    this.actionRoute,
    this.metadata = const <String, dynamic>{},
    required this.createdAt,
    this.readAt,
  });

  final String id;
  final String userId;
  final String title;
  final String body;

  /// One of `new_email`, `scheduled_email`, `automation_activity`, `system`,
  /// `reminder`, `automation_failed`.
  final String type;
  final bool isRead;
  final String? actionRoute;
  final Map<String, dynamic> metadata;
  final DateTime createdAt;
  final DateTime? readAt;

  bool get hasRoute =>
      actionRoute != null &&
      actionRoute!.trim().isNotEmpty &&
      actionRoute!.trim().startsWith('/');

  String get categoryLabel {
    switch (type) {
      case 'new_email':
        return 'New email';
      case 'scheduled_email':
        return 'Scheduled email';
      case 'automation_activity':
        return 'Automation';
      case 'automation_failed':
        return 'Automation failed';
      case 'reminder':
        return 'Reminder';
      default:
        return 'AutoMail';
    }
  }

  factory AppNotification.fromMap(Map<String, dynamic> map) {
    return AppNotification(
      id: map['id'].toString(),
      userId: map['user_id'].toString(),
      title: (map['title'] ?? '').toString(),
      body: (map['body'] ?? '').toString(),
      type: (map['type'] ?? 'system').toString(),
      isRead: map['is_read'] == true,
      actionRoute: map['action_route']?.toString(),
      metadata: Map<String, dynamic>.from(
        (map['metadata'] as Map?) ?? const <String, dynamic>{},
      ),
      createdAt: DateTime.parse(map['created_at'].toString()).toLocal(),
      readAt: map['read_at'] == null
          ? null
          : DateTime.tryParse(map['read_at'].toString())?.toLocal(),
    );
  }
}
