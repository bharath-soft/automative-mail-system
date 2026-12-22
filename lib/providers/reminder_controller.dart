import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/app_exception.dart';
import '../models/reminder_model.dart';
import 'app_providers.dart';

class ReminderController extends AsyncNotifier<List<Reminder>> {
  @override
  Future<List<Reminder>> build() {
    return ref.watch(appServicesProvider).reminders.fetchAll();
  }

  Future<void> refresh() async {
    state = const AsyncLoading<List<Reminder>>();
    state = await AsyncValue.guard<List<Reminder>>(
      () => ref.read(appServicesProvider).reminders.fetchAll(),
    );
  }

  Future<String?> _reload() async {
    try {
      final List<Reminder> next =
          await ref.read(appServicesProvider).reminders.fetchAll();
      if (!ref.mounted) return null;
      state = AsyncData<List<Reminder>>(next);
      return null;
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not refresh reminders. Please try again.';
    }
  }

  Future<String?> add({required String title, DateTime? dueAt}) async {
    final String trimmed = title.trim();
    if (trimmed.isEmpty) return 'Add a title for the reminder.';
    try {
      await ref
          .read(appServicesProvider)
          .reminders
          .create(title: trimmed, dueAt: dueAt);
      return await _reload();
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not add this reminder. Please try again.';
    }
  }

  Future<String?> setCompleted(String id, bool completed) async {
    try {
      await ref
          .read(appServicesProvider)
          .reminders
          .setCompleted(id, completed);
      return await _reload();
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not update this reminder. Please try again.';
    }
  }

  Future<String?> delete(String id) async {
    try {
      await ref.read(appServicesProvider).reminders.delete(id);
      return await _reload();
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not delete this reminder. Please try again.';
    }
  }
}

final AsyncNotifierProvider<ReminderController, List<Reminder>>
    reminderControllerProvider =
    AsyncNotifierProvider<ReminderController, List<Reminder>>(
  ReminderController.new,
);
