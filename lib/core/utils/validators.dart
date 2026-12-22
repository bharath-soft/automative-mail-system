/// Input validation helpers shared by compose and repository forms.
class Validators {
  const Validators._();

  static final RegExp _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static bool isValidEmail(String value) => _email.hasMatch(value.trim());

  /// Splits a comma/semicolon separated recipient list and returns the invalid
  /// entries. An empty list is returned when every address is valid.
  static List<String> invalidEmails(String raw) {
    final List<String> entries = splitEmails(raw);
    return entries.where((String entry) => !isValidEmail(entry)).toList();
  }

  static List<String> splitEmails(String raw) {
    return raw
        .split(RegExp(r'[,;]'))
        .map((String part) => part.trim())
        .where((String part) => part.isNotEmpty)
        .toList();
  }

  static bool hasAnyRecipient(String raw) => splitEmails(raw).isNotEmpty;

  /// Validates a compose payload. Returns an error message for the user or
  /// `null` when valid. Attachments may carry a message without body text.
  static String? compose({
    required String to,
    required String cc,
    required String bcc,
    required String subject,
    required String body,
    required bool hasAttachments,
    bool requireSubject = true,
  }) {
    if (!hasAnyRecipient(to)) {
      return 'Add at least one recipient in the To field.';
    }
    final List<String> invalidTo = invalidEmails(to);
    if (invalidTo.isNotEmpty) {
      return 'Check the recipient address: ${invalidTo.first}';
    }
    if (cc.trim().isNotEmpty && invalidEmails(cc).isNotEmpty) {
      return 'Check the Cc address: ${invalidEmails(cc).first}';
    }
    if (bcc.trim().isNotEmpty && invalidEmails(bcc).isNotEmpty) {
      return 'Check the Bcc address: ${invalidEmails(bcc).first}';
    }
    if (requireSubject && subject.trim().isEmpty) {
      return 'Add a subject so your email is easy to find.';
    }
    if (body.trim().isEmpty && !hasAttachments) {
      return 'Write a message or attach a file before sending.';
    }
    return null;
  }

  /// Removes CR/LF characters so values can be safely placed in MIME headers.
  static String sanitizeHeaderValue(String value) {
    return value.replaceAll(RegExp(r'[\r\n]+'), ' ').trim();
  }
}
