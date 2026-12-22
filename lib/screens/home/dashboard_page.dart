import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/mail_models.dart';
import '../../models/scheduled_email.dart';
import '../../models/user_model.dart';
import '../../providers/gmail_controller.dart';
import '../../providers/schedule_controller.dart';
import '../../widgets/common/app_widgets.dart';
import '../../widgets/mail/mail_list_tile.dart';

/// Authenticated home dashboard: Gmail connection status, live mailbox metrics,
/// quick actions and a preview of the most recent messages.
class DashboardPage extends ConsumerWidget {
  const DashboardPage({super.key, required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GmailState gmail = ref.watch(gmailControllerProvider);
    final AsyncValue<List<ScheduledEmail>> scheduleAsync =
        ref.watch(scheduleControllerProvider);
    final List<ScheduledEmail> scheduled =
        scheduleAsync.value ?? const <ScheduledEmail>[];
    final int pendingScheduled =
        scheduled.where((ScheduledEmail e) => e.isPending).length;
    final int inboxCount =
        gmail.isConnected ? gmail.inboxTotal : gmail.messages.length;
    final int unreadCount = gmail.isConnected
        ? gmail.inboxUnread
        : gmail.messages.where((EmailMessage m) => !m.isRead).length;

    void connectGmail() {
      ref.read(gmailControllerProvider.notifier).connect(prompt: true);
    }

    return PageWidth(
      maxWidth: 1120,
      child: RefreshIndicator(
        onRefresh: () async {
          if (gmail.isConnected) {
            await ref.read(gmailControllerProvider.notifier).refresh();
          }
          ref.invalidate(scheduleControllerProvider);
          try {
            await ref.read(scheduleControllerProvider.future);
          } catch (_) {
            // The schedule page reports load errors; pull-to-refresh ignores.
          }
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _DashboardHero(user: user, gmail: gmail, onConnect: connectGmail),
              const SizedBox(height: 20),
              const SectionHeader(
                title: 'Overview',
                subtitle: 'A live snapshot of your mailbox and sending queue',
              ),
              const SizedBox(height: 12),
              Row(
                children: <Widget>[
                  Expanded(
                    child: _StatCard(
                      label: 'Inbox',
                      value: gmail.isConnected ? '$inboxCount' : '—',
                      icon: Icons.inbox_rounded,
                      color: AppColors.primary,
                      background: AppColors.primarySoft,
                      caption: gmail.isConnected
                          ? '${gmail.sentTotal} sent'
                          : 'Gmail not connected',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatCard(
                      label: 'Unread',
                      value: gmail.isConnected ? '$unreadCount' : '—',
                      icon: Icons.mark_email_unread_rounded,
                      color: AppColors.amber,
                      background: AppColors.amberSoft,
                      caption: gmail.isConnected
                          ? '${gmail.starredTotal} starred'
                          : 'Connect to sync',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _StatCard(
                      label: 'Scheduled',
                      value:
                          scheduleAsync.isLoading ? '…' : '$pendingScheduled',
                      icon: Icons.schedule_send_rounded,
                      color: AppColors.accent,
                      background: AppColors.accentSoft,
                      caption: 'In queue',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              const SectionHeader(
                title: 'Quick actions',
                subtitle: 'Everything you need, one tap away',
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (BuildContext context, BoxConstraints constraints) {
                  final int columns = constraints.maxWidth >= 760 ? 3 : 2;
                  return GridView.count(
                    crossAxisCount: columns,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    mainAxisExtent: 68,
                    children: <Widget>[
                      _QuickAction(
                        icon: Icons.edit_rounded,
                        title: 'Compose email',
                        color: AppColors.primary,
                        background: AppColors.primarySoft,
                        onTap: () => context.go('/compose'),
                      ),
                      _QuickAction(
                        icon: Icons.schedule_send_rounded,
                        title: 'Schedule email',
                        color: AppColors.accent,
                        background: AppColors.accentSoft,
                        onTap: () => context.go('/schedule'),
                      ),
                      _QuickAction(
                        icon: Icons.auto_awesome_rounded,
                        title: 'Auto reply',
                        color: AppColors.purple,
                        background: AppColors.purpleSoft,
                        onTap: () => context.push('/more/automation'),
                      ),
                      _QuickAction(
                        icon: Icons.description_outlined,
                        title: 'Templates',
                        color: const Color(0xFFB4570C),
                        background: AppColors.amberSoft,
                        onTap: () => context.push('/more/templates'),
                      ),
                      _QuickAction(
                        icon: Icons.notifications_active_outlined,
                        title: 'Reminders',
                        color: const Color(0xFF0B7A9B),
                        background: const Color(0xFFE3F4FA),
                        onTap: () => context.push('/more/reminders'),
                      ),
                      _QuickAction(
                        icon: Icons.settings_outlined,
                        title: 'Settings',
                        color: AppColors.muted,
                        background: const Color(0xFFEEF2F7),
                        onTap: () => context.push('/more/settings'),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 24),
              SectionHeader(
                title: 'Recent messages',
                subtitle: gmail.isConnected && gmail.profile != null
                    ? 'Synced from ${gmail.profile!.emailAddress}'
                    : 'Your latest Gmail conversations appear here',
                actionLabel: 'View all',
                onAction: () => context.go('/inbox'),
              ),
              const SizedBox(height: 12),
              if (gmail.isConnecting || (gmail.isLoading && gmail.isConnected))
                const _DashboardMailSkeleton()
              else if (!gmail.isConnected)
                _DashboardConnectCard(gmail: gmail, onConnect: connectGmail)
              else if (gmail.messages.isEmpty)
                AppCard(
                  child: EmptyStateView(
                    compact: true,
                    icon: Icons.mark_email_read_outlined,
                    title: 'Inbox zero',
                    subtitle: gmail.inboxTotal == 0
                        ? 'No messages in your Gmail inbox right now.'
                        : 'Pull to refresh to check for new messages.',
                    actionLabel: 'Refresh',
                    onAction: () =>
                        ref.read(gmailControllerProvider.notifier).refresh(),
                  ),
                )
              else ...<Widget>[
                ...gmail.messages.take(3).map(
                      (EmailMessage message) => MailListTile(
                        message: message,
                        showSenderAsMe: gmail.folder == MailFolder.sent,
                        onTap: () => context.push(
                          Uri(
                            path: '/message/${message.id}',
                            queryParameters: <String, String>{
                              'folder': gmail.folder.id,
                            },
                          ).toString(),
                        ),
                        onToggleStar: () async {
                          final String? error = await ref
                              .read(gmailControllerProvider.notifier)
                              .toggleStar(message);
                          if (error != null && context.mounted) {
                            AppSnack.show(context, error, isError: true);
                          }
                        },
                      ),
                    ),
                if (gmail.messages.length > 3)
                  Center(
                    child: TextButton.icon(
                      onPressed: () => context.go('/inbox'),
                      icon: const Icon(Icons.inbox_outlined, size: 18),
                      label: Text(
                        'See all ${gmail.messages.length} loaded messages',
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 8),
              if (gmail.isConnected && gmail.error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: InlineNotice(
                    message: gmail.error!,
                    actionLabel: 'Retry',
                    onAction: () =>
                        ref.read(gmailControllerProvider.notifier).refresh(),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardHero extends StatelessWidget {
  const _DashboardHero({
    required this.user,
    required this.gmail,
    required this.onConnect,
  });

  final AppUser user;
  final GmailState gmail;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final String firstName =
        user.effectiveName.trim().split(RegExp(r'\s+')).first;
    final String greeting = AppFormatters.greeting();
    final bool connected = gmail.isConnected;
    final bool connecting = gmail.isConnecting;
    final bool failed = gmail.status == GmailConnectionStatus.error;

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: AppColors.heroGradient,
        borderRadius: BorderRadius.circular(26),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF1F5FBF).withValues(alpha: 0.22),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Stack(
        children: <Widget>[
          Positioned(
            right: -40,
            top: -50,
            child: Container(
              width: 180,
              height: 180,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ),
          Positioned(
            right: 56,
            bottom: -64,
            child: Container(
              width: 140,
              height: 140,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.06),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 22, 22, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: connected
                              ? const Color(0xFF7BF1B8)
                              : const Color(0xFFFFD48A),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        connected
                            ? 'Gmail connected'
                            : connecting
                                ? 'Connecting Gmail…'
                                : 'Gmail not connected',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '$greeting, $firstName',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Your email,\nsimplified.',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                    height: 1.12,
                    letterSpacing: -0.8,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  connected && gmail.profile != null
                      ? '${gmail.profile!.emailAddress} is synced. '
                          '${gmail.inboxUnread} unread in your inbox.'
                      : failed
                          ? 'Gmail needs your permission again. Reconnect to '
                              'sync your inbox, labels and sending.'
                          : 'Connect Gmail to bring your real inbox, labels '
                              'and sending into AutoMail.',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 13.5,
                    height: 1.45,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (!connected && !connecting) ...<Widget>[
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    key: const Key('dashboard_connect_gmail'),
                    onPressed: onConnect,
                    icon: const Icon(Icons.link_rounded, size: 18),
                    label: Text(failed ? 'Try Gmail again' : 'Connect Gmail'),
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: AppColors.primaryDeep,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.color,
    required this.background,
    required this.caption,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
  final Color background;
  final String caption;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(13),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            style: const TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: AppColors.ink,
              height: 1.05,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: AppColors.ink,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.title,
    required this.color,
    required this.background,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final Color color;
  final Color background;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      radius: 18,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      onTap: onTap,
      child: Row(
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.8,
                fontWeight: FontWeight.w700,
                color: AppColors.ink,
                height: 1.25,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DashboardMailSkeleton extends StatelessWidget {
  const _DashboardMailSkeleton();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: List<Widget>.generate(
        3,
        (int index) => Container(
          height: 86,
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.all(16),
          child: Row(
            children: <Widget>[
              Container(
                width: 42,
                height: 42,
                decoration: const BoxDecoration(
                  color: AppColors.primarySoft,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Container(
                      width: 140,
                      height: 11,
                      decoration: BoxDecoration(
                        color: const Color(0xFFE8EEF6),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    const SizedBox(height: 9),
                    Container(
                      width: double.infinity,
                      height: 10,
                      decoration: BoxDecoration(
                        color: const Color(0xFFF0F4F9),
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardConnectCard extends StatelessWidget {
  const _DashboardConnectCard({required this.gmail, required this.onConnect});

  final GmailState gmail;
  final VoidCallback onConnect;

  @override
  Widget build(BuildContext context) {
    final bool failed = gmail.status == GmailConnectionStatus.error;
    return AppCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: failed ? AppColors.dangerSoft : AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  failed
                      ? Icons.link_off_rounded
                      : Icons.mark_email_unread_rounded,
                  color: failed ? AppColors.danger : AppColors.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      failed ? 'Gmail needs attention' : 'Connect your Gmail',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      failed
                          ? 'Your Gmail authorization could not be completed.'
                          : 'AutoMail only requests gmail.modify access and keeps tokens in memory.',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (failed && (gmail.connectionError ?? '').isNotEmpty) ...<Widget>[
            const SizedBox(height: 12),
            InlineNotice(message: gmail.connectionError!),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('dashboard_gmail_gate_button'),
              onPressed: onConnect,
              icon: const Icon(Icons.link_rounded, size: 18),
              label: Text(failed ? 'Try Gmail again' : 'Connect Gmail'),
            ),
          ),
        ],
      ),
    );
  }
}
