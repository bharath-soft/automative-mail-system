class EmailTemplate {
  const EmailTemplate({
    required this.id,
    required this.name,
    required this.subject,
    required this.body,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String subject;
  final String body;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory EmailTemplate.fromMap(Map<String, dynamic> map) {
    final DateTime created =
        DateTime.parse(map['created_at'].toString()).toLocal();
    return EmailTemplate(
      id: map['id'].toString(),
      name: (map['name'] ?? '').toString(),
      subject: (map['subject'] ?? '').toString(),
      body: (map['body'] ?? '').toString(),
      createdAt: created,
      updatedAt: map['updated_at'] == null
          ? created
          : DateTime.parse(map['updated_at'].toString()).toLocal(),
    );
  }
}

class EmailTemplateDraft {
  const EmailTemplateDraft({
    required this.name,
    required this.subject,
    required this.body,
  });

  final String name;
  final String subject;
  final String body;
}
