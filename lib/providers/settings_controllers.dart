import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/app_services.dart';
import '../core/config/app_config.dart';
import '../core/errors/app_exception.dart';
import '../models/activity_models.dart';
import '../services/push_messaging.dart';
import 'app_providers.dart';

class ActivityController extends AsyncNotifier<List<ActivityLogEntry>> {
  @override
  Future<List<ActivityLogEntry>> build() {
    return ref.watch(appServicesProvider).activity.fetchRecent();
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard<List<ActivityLogEntry>>(
      () => ref.read(appServicesProvider).activity.fetchRecent(),
    );
  }
}

final AsyncNotifierProvider<ActivityController, List<ActivityLogEntry>>
    activityControllerProvider =
    AsyncNotifierProvider<ActivityController, List<ActivityLogEntry>>(
  ActivityController.new,
);

class NotificationPreferencesController
    extends AsyncNotifier<NotificationPreferences> {
  @override
  Future<NotificationPreferences> build() {
    return ref.watch(appServicesProvider).notificationPreferences.fetch();
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard<NotificationPreferences>(
      () => ref.read(appServicesProvider).notificationPreferences.fetch(),
    );
  }

  Future<String?> save({
    bool? newEmail,
    bool? scheduledEmail,
    bool? automationActivity,
    bool? pushEnabled,
    bool? quietHoursEnabled,
    String? quietHoursStart,
    String? quietHoursEnd,
    int? utcOffsetMinutes,
  }) async {
    final NotificationPreferences? current = state.value;
    if (current == null) {
      return 'Preferences are still loading. Please try again.';
    }
    NotificationPreferences next = current.copyWith(
      newEmail: newEmail,
      scheduledEmail: scheduledEmail,
      automationActivity: automationActivity,
      pushEnabled: pushEnabled,
      utcOffsetMinutes: utcOffsetMinutes,
    );
    if (quietHoursStart != null) {
      next = next.copyWith(quietHoursStart: quietHoursStart);
    }
    if (quietHoursEnd != null) {
      next = next.copyWith(quietHoursEnd: quietHoursEnd);
    }
    if (quietHoursEnabled == true &&
        (next.quietHoursStart == null || next.quietHoursEnd == null)) {
      next = next.copyWith(
        quietHoursStart: '22:00:00',
        quietHoursEnd: '07:00:00',
      );
    } else if (quietHoursEnabled == false) {
      next = next.copyWith(quietHoursStart: null, quietHoursEnd: null);
    }
    // Quiet hours are stored with an explicit UTC offset so the server-side
    // engine can evaluate them without guessing the device's timezone. When
    // quiet hours are first enabled, default to this device's current offset.
    if (utcOffsetMinutes != null) {
      next = next.copyWith(utcOffsetMinutes: utcOffsetMinutes);
    } else if (quietHoursEnabled == true && current.quietHoursStart == null) {
      next = next.copyWith(
        utcOffsetMinutes: DateTime.now().timeZoneOffset.inMinutes,
      );
    }
    try {
      final NotificationPreferences saved = await ref
          .read(appServicesProvider)
          .notificationPreferences
          .save(next);
      if (ref.mounted) state = AsyncData<NotificationPreferences>(saved);
      if (pushEnabled == true) {
        // Ask for notification permission from this explicit user gesture and
        // register the resulting FCM token. Failures are non-fatal: the
        // in-app notification centre keeps working without push.
        final AppServices services = ref.read(appServicesProvider);
        try {
          final String? token = await services.pushMessaging.requestToken();
          final String clean = (token ?? '').trim();
          if (clean.isNotEmpty) {
            final String platform = PushMessaging.platformName();
            await services.notifications.registerDeviceToken(
              token: clean,
              platform: platform,
              deviceLabel: platform,
              appVersion: AppConfig.appVersion,
            );
          }
        } catch (_) {
          // Push remains optional.
        }
      }
      return null;
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not save notification preferences. Please try again.';
    }
  }
}

final AsyncNotifierProvider<NotificationPreferencesController,
        NotificationPreferences>
    notificationPreferencesControllerProvider =
    AsyncNotifierProvider<NotificationPreferencesController,
        NotificationPreferences>(NotificationPreferencesController.new);
