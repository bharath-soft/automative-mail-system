import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/app_exception.dart';
import '../models/scheduled_email.dart';
import 'app_providers.dart';

class ScheduleController extends AsyncNotifier<List<ScheduledEmail>> {
  @override
  Future<List<ScheduledEmail>> build() {
    return ref.watch(appServicesProvider).schedule.fetchAll();
  }

  Future<void> refresh() async {
    state = const AsyncLoading<List<ScheduledEmail>>();
    state = await AsyncValue.guard<List<ScheduledEmail>>(
      () => ref.read(appServicesProvider).schedule.fetchAll(),
    );
  }

  Future<String?> editScheduled(
    ScheduledEmail item,
    ScheduledEmailDraft draft,
  ) async {
    if (!item.isPending) {
      return 'This email is no longer pending and cannot be edited.';
    }
    try {
      await ref.read(appServicesProvider).schedule.update(item.id, draft);
      await refresh();
      return null;
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not update this scheduled email. Please try again.';
    }
  }

  Future<String?> retry(ScheduledEmail item) async {
    if (!item.canRetry) {
      return 'Only failed or cancelled emails can be retried.';
    }
    try {
      await ref.read(appServicesProvider).schedule.retry(item.id);
      await refresh();
      return null;
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not retry this scheduled email. Please try again.';
    }
  }

  Future<String?> cancel(ScheduledEmail item) async {
    if (item.status != ScheduledEmailStatus.scheduled) return null;
    try {
      await ref
          .read(appServicesProvider)
          .schedule
          .updateStatus(item.id, ScheduledEmailStatus.cancelled);
      await refresh();
      return null;
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not cancel this scheduled email. Please try again.';
    }
  }

  Future<String?> delete(ScheduledEmail item) async {
    try {
      await ref.read(appServicesProvider).schedule.delete(item.id);
      await refresh();
      return null;
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not delete this scheduled email. Please try again.';
    }
  }
}

final AsyncNotifierProvider<ScheduleController, List<ScheduledEmail>>
    scheduleControllerProvider =
    AsyncNotifierProvider<ScheduleController, List<ScheduledEmail>>(
  ScheduleController.new,
);
