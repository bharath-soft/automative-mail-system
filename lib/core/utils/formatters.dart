import 'package:intl/intl.dart';

/// Date/time formatters shared across the app.
class AppFormatters {
  const AppFormatters._();

  static String mailListTime(DateTime date, {DateTime? now}) {
    final DateTime current = now ?? DateTime.now();
    final DateTime local = date.toLocal();
    final DateTime today = DateTime(current.year, current.month, current.day);
    final DateTime day = DateTime(local.year, local.month, local.day);
    final int difference = today.difference(day).inDays;

    if (difference == 0) return DateFormat('h:mm a').format(local);
    if (difference == 1) return 'Yesterday';
    if (local.year == current.year) return DateFormat('d MMM').format(local);
    return DateFormat('d MMM yyyy').format(local);
  }

  static String fullDateTime(DateTime date) {
    return DateFormat('EEE, d MMM yyyy • h:mm a').format(date.toLocal());
  }

  static String scheduledDateTime(DateTime date) {
    return DateFormat('EEE, d MMM yyyy • h:mm a').format(date.toLocal());
  }

  static String shortDate(DateTime date) {
    return DateFormat('d MMM yyyy').format(date.toLocal());
  }

  static String timeOnly(DateTime date) {
    return DateFormat('h:mm a').format(date.toLocal());
  }

  static String greeting({DateTime? now}) {
    final int hour = (now ?? DateTime.now()).hour;
    if (hour < 5) return 'Good night';
    if (hour < 12) return 'Good morning';
    if (hour < 17) return 'Good afternoon';
    return 'Good evening';
  }

  static String fileSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  static String relativeActivity(DateTime date, {DateTime? now}) {
    final Duration diff = (now ?? DateTime.now()).difference(date.toLocal());
    if (diff.inSeconds < 60) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return shortDate(date);
  }

  /// Parses the `HH:mm:ss` strings returned by Postgres `time` columns.
  static String? formatDbTime(String? value) {
    if (value == null || value.isEmpty) return null;
    final List<String> parts = value.split(':');
    if (parts.length < 2) return value;
    final int? hour = int.tryParse(parts[0]);
    final int? minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return value;
    final DateTime dt = DateTime(2000, 1, 1, hour, minute);
    return DateFormat('h:mm a').format(dt);
  }
}
