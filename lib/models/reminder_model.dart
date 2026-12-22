class Reminder {
  const Reminder({
    required this.id,
    required this.title,
    this.dueAt,
    required this.isCompleted,
    this.completedAt,
    required this.createdAt,
  });

  final String id;
  final String title;
  final DateTime? dueAt;
  final bool isCompleted;
  final DateTime? completedAt;
  final DateTime createdAt;

  factory Reminder.fromMap(Map<String, dynamic> map) {
    return Reminder(
      id: map['id'].toString(),
      title: (map['title'] ?? '').toString(),
      dueAt: map['due_at'] == null
          ? null
          : DateTime.parse(map['due_at'].toString()).toLocal(),
      isCompleted: map['is_completed'] == true,
      completedAt: map['completed_at'] == null
          ? null
          : DateTime.parse(map['completed_at'].toString()).toLocal(),
      createdAt: DateTime.parse(map['created_at'].toString()).toLocal(),
    );
  }
}
