import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/activity_models.dart';
import '../../models/notification_models.dart';
import '../../providers/notification_controller.dart';
import '../../providers/settings_controllers.dart';
import '../../widgets/common/app_widgets.dart';

/// Notification centre: server-created alerts with unread state, mark-all-read,
/// deep links into the relevant screen and a recent account activity log.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(notificationControllerProvider.notifier).refresh();
      ref.read(activityControllerProvider.notifier).refresh();
    });
  }

  Future<void> _open(AppNotification notification) async {
    final String? error = await ref
        .read(notificationControllerProvider.notifier)
        .markRead(notification);
    if (!mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    }
    final String? route = notification.actionRoute?.trim();
    if (route == null || !route.startsWith('/') || route == '/notifications') {
      return;
    }
    if (route.startsWith('/message/')) {
      await context.push(route);
      return;
    }
    context.go(route);
  }

  Future<void> _markAllRead() async {
    final String? error = await ref
        .read(notificationControllerProvider.notifier)
        .markAllRead();
    if (!mounted || error == null) return;
    AppSnack.show(context, error, isError: true);
  }

  Color _typeColor(String type) {
    switch (type) {
      case 'new_email':
        return AppColors.primary;
      case 'scheduled_email':
      case 'reminder':
        return AppColors.accent;
      case 'automation_activity':
        return AppColors.purple;
      case 'automation_failed':
        return AppColors.danger;
      default:
        return AppColors.muted;
    }
  }

  Color _typeBackground(String type) {
    switch (type) {
      case 'new_email':
        return AppColors.primarySoft;
      case 'scheduled_email':
      case 'reminder':
        return AppColors.accentSoft;
      case 'automation_activity':
        return AppColors.purpleSoft;
      case 'automation_failed':
        return AppColors.dangerSoft;
      default:
        return const Color(0xFFEEF2F7);
    }
  }

  IconData _typeIcon(String type) {
    switch (type) {
      case 'new_email':
        return Icons.mark_email_unread_rounded;
      case 'scheduled_email':
        return Icons.schedule_send_rounded;
      case 'automation_activity':
        return Icons.auto_awesome_rounded;
      case 'automation_failed':
        return Icons.error_outline_rounded;
      case 'reminder':
        return Icons.notifications_active_rounded;
      default:
        return Icons.notifications_none_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<List<AppNotification>> notificationsAsync =
        ref.watch(notificationControllerProvider);
    final AsyncValue<List<ActivityLogEntry>> activityAsync =
        ref.watch(activityControllerProvider);
    final int unread = ref.watch(unreadNotificationCountProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: <Widget>[
          TextButton(
            key: const Key('notifications_mark_all_read'),
            onPressed: unread == 0 ? null : _markAllRead,
            child: const Text('Mark all read'),
          ),
          IconButton(
            tooltip: 'Refresh notifications',
            onPressed: () {
              ref.read(notificationControllerProvider.notifier).refresh();
              ref.read(activityControllerProvider.notifier).refresh();
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 4),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
      ),
      body: PageWidth(
        maxWidth: 860,
        child: RefreshIndicator(
          onRefresh: () async {
            await ref.read(notificationControllerProvider.notifier).refresh();
            await ref.read(activityControllerProvider.notifier).refresh();
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(
                          'Inbox alerts',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 2),
                        Text(
                          unread == 0
                              ? 'You are all caught up'
                              : '$unread unread notification${unread == 1 ? '' : 's'}',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              notificationsAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child: LoadingStateView(message: 'Loading notifications…'),
                ),
                error: (Object error, StackTrace _) => ErrorStateView(
                  compact: true,
                  title: 'Could not load notifications',
                  message: error is AppException
                      ? error.message
                      : 'Please check your connection and try again.',
                  onRetry: () => ref
                      .read(notificationControllerProvider.notifier)
                      .refresh(),
                ),
                data: (List<AppNotification> items) {
                  if (items.isEmpty) {
                    return const AppCard(
                      child: EmptyStateView(
                        compact: true,
                        icon: Icons.notifications_none_rounded,
                        title: 'No notifications yet',
                        subtitle:
                            'New mail, scheduled deliveries and automation events will appear here.',
                      ),
                    );
                  }
                  return Column(
                    children: items
                        .map(
                          (AppNotification item) => Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: _NotificationCard(
                              notification: item,
                              icon: _typeIcon(item.type),
                              color: _typeColor(item.type),
                              background: _typeBackground(item.type),
                              onTap: () => _open(item),
                            ),
                          ),
                        )
                        .toList(growable: false),
                  );
                },
              ),
              const SizedBox(height: 22),
              const SectionHeader(
                title: 'Recent account activity',
                subtitle: 'Connection, sending and automation events',
              ),
              const SizedBox(height: 12),
              AppCard(
                padding: const EdgeInsets.all(16),
                child: activityAsync.when(
                  loading: () => const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: LoadingStateView(message: 'Loading activity…'),
                  ),
                  error: (Object error, StackTrace _) => ErrorStateView(
                    compact: true,
                    title: 'Activity unavailable',
                    message: error is AppException
                        ? error.message
                        : 'Could not load recent activity.',
                    onRetry: () =>
                        ref.read(activityControllerProvider.notifier).refresh(),
                  ),
                  data: (List<ActivityLogEntry> entries) {
                    if (entries.isEmpty) {
                      return const EmptyStateView(
                        compact: true,
                        icon: Icons.history_rounded,
                        title: 'No recent activity',
                        subtitle:
                            'Connect Gmail and send or schedule an email to see events here.',
                      );
                    }
                    return Column(
                      children: entries
                          .take(10)
                          .map(
                            (ActivityLogEntry entry) => Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Container(
                                    width: 34,
                                    height: 34,
                                    decoration: BoxDecoration(
                                      color: AppColors.primarySoft,
                                      borderRadius: BorderRadius.circular(11),
                                    ),
                                    child: Icon(
                                      _activityIcon(entry.action),
                                      size: 17,
                                      color: AppColors.primary,
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: <Widget>[
                                        Text(
                                          entry.description,
                                          style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: AppColors.ink,
                                            height: 1.35,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          AppFormatters.relativeActivity(
                                            entry.createdAt,
                                          ),
                                          style: const TextStyle(
                                            fontSize: 11.5,
                                            color: AppColors.muted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(growable: false),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static IconData _activityIcon(String action) {
    if (action.contains('sent')) return Icons.send_rounded;
    if (action.contains('scheduled')) return Icons.schedule_send_rounded;
    if (action.contains('connected')) return Icons.link_rounded;
    if (action.contains('trashed')) return Icons.delete_outline_rounded;
    if (action.contains('archived')) return Icons.archive_outlined;
    if (action.contains('rule') || action.contains('automation')) {
      return Icons.auto_awesome_rounded;
    }
    return Icons.bolt_rounded;
  }
}

class _NotificationCard extends StatelessWidget {
  const _NotificationCard({
    required this.notification,
    required this.icon,
    required this.color,
    required this.background,
    required this.onTap,
  });

  final AppNotification notification;
  final IconData icon;
  final Color color;
  final Color background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool unread = !notification.isRead;
    return AppCard(
      key: ValueKey<String>('notification-${notification.id}'),
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, color: color, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    if (unread)
                      Container(
                        key: ValueKey<String>(
                          'notification_unread_dot_${notification.id}',
                        ),
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(top: 5, right: 7),
                        decoration: const BoxDecoration(
                          color: AppColors.primary,
                          shape: BoxShape.circle,
                        ),
                      ),
                    Expanded(
                      child: Text(
                        notification.title,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              unread ? FontWeight.w800 : FontWeight.w600,
                          color: AppColors.ink,
                          height: 1.3,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      AppFormatters.relativeActivity(notification.createdAt),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  notification.body,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.muted,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: <Widget>[
                    StatusPill(
                      label: notification.categoryLabel,
                      color: color,
                      background: background,
                      dense: true,
                    ),
                    const Spacer(),
                    if (notification.hasRoute)
                      const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Text(
                            'Open',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: AppColors.primary,
                            ),
                          ),
                          SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 16,
                            color: AppColors.primary,
                          ),
                        ],
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
