import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/app_exception.dart';
import '../models/notification_models.dart';
import 'app_providers.dart';

/// Loads backend-created notifications and exposes mark-read actions.
class NotificationController extends AsyncNotifier<List<AppNotification>> {
  @override
  Future<List<AppNotification>> build() {
    return ref.watch(appServicesProvider).notifications.fetchRecent();
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard<List<AppNotification>>(
      () => ref.read(appServicesProvider).notifications.fetchRecent(),
    );
  }

  Future<String?> markRead(AppNotification notification) async {
    if (notification.isRead) return null;
    try {
      await ref
          .read(appServicesProvider)
          .notifications
          .markRead(notification.id);
      _applyRead(<String>{notification.id});
      return null;
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not update this notification. Please try again.';
    }
  }

  Future<String?> markAllRead() async {
    try {
      await ref.read(appServicesProvider).notifications.markAllRead();
      final List<AppNotification> current = state.value ?? const [];
      if (!ref.mounted) return null;
      state = AsyncData<List<AppNotification>>(
        current
            .map(
              (AppNotification item) => item.isRead
                  ? item
                  : AppNotification(
                      id: item.id,
                      userId: item.userId,
                      title: item.title,
                      body: item.body,
                      type: item.type,
                      isRead: true,
                      actionRoute: item.actionRoute,
                      metadata: item.metadata,
                      createdAt: item.createdAt,
                      readAt: item.readAt ?? DateTime.now(),
                    ),
            )
            .toList(growable: false),
      );
      return null;
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not update notifications. Please try again.';
    }
  }

  void _applyRead(Set<String> ids) {
    final List<AppNotification>? current = state.value;
    if (!ref.mounted || current == null) return;
    state = AsyncData<List<AppNotification>>(
      current
          .map(
            (AppNotification item) => ids.contains(item.id) && !item.isRead
                ? AppNotification(
                    id: item.id,
                    userId: item.userId,
                    title: item.title,
                    body: item.body,
                    type: item.type,
                    isRead: true,
                    actionRoute: item.actionRoute,
                    metadata: item.metadata,
                    createdAt: item.createdAt,
                    readAt: DateTime.now(),
                  )
                : item,
          )
          .toList(growable: false),
    );
  }
}

final AsyncNotifierProvider<NotificationController, List<AppNotification>>
    notificationControllerProvider =
    AsyncNotifierProvider<NotificationController, List<AppNotification>>(
  NotificationController.new,
);

/// Unread notification count shown on the shell bell badge.
final Provider<int> unreadNotificationCountProvider = Provider<int>(
  (Ref ref) {
    final List<AppNotification>? items =
        ref.watch(notificationControllerProvider).value;
    if (items == null) return 0;
    return items.where((AppNotification item) => !item.isRead).length;
  },
);
