import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/gmail_controller.dart';
import '../../widgets/auth/user_avatar.dart';
import '../../widgets/common/app_widgets.dart';

/// Hub for account, Gmail connection and workspace tools.
class MorePage extends ConsumerWidget {
  const MorePage({super.key, required this.auth, required this.user});

  final AuthProvider auth;
  final AppUser user;

  Future<void> _disconnectGmail(BuildContext context, WidgetRef ref) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Disconnect Gmail?',
      message:
          'AutoMail will remove its server-side Gmail refresh token and revoke access so syncing and scheduled deliveries stop until you connect again.',
      confirmLabel: 'Disconnect',
    );
    if (!confirmed) return;
    await ref.read(gmailControllerProvider.notifier).disconnect();
    if (context.mounted) {
      AppSnack.show(context, 'Gmail disconnected', isSuccess: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GmailState gmail = ref.watch(gmailControllerProvider);
    final GmailController gmailController =
        ref.read(gmailControllerProvider.notifier);

    return PageWidth(
      maxWidth: 920,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        children: <Widget>[
          Text(
            'More & settings',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 3),
          Text(
            'Manage your account, Gmail access and email tools',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          AppCard(
            key: const Key('more_profile_card'),
            onTap: () => context.push('/more/account'),
            padding: const EdgeInsets.all(14),
            child: Row(
              children: <Widget>[
                UserAvatar(user: user, radius: 24),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        '${user.effectiveName} · ${user.email}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.ink,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Text(
                        'Google account',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.faint,
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          AppCard(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: Column(
              children: <Widget>[
                _MoreTile(
                  key: const Key('more_account_tile'),
                  icon: Icons.person_outline_rounded,
                  color: AppColors.primary,
                  background: AppColors.primarySoft,
                  title: 'Account',
                  subtitle: 'Profile, Google sign-in and sign out',
                  onTap: () => context.push('/more/account'),
                ),
                const Divider(height: 1, indent: 62),
                _MoreTile(
                  key: const Key('more_automation_tile'),
                  icon: Icons.auto_awesome_rounded,
                  color: AppColors.purple,
                  background: AppColors.purpleSoft,
                  title: 'Auto-reply & rules',
                  subtitle: 'Templates and automation rules',
                  onTap: () => context.push('/more/automation'),
                ),
                const Divider(height: 1, indent: 62),
                _MoreTile(
                  key: const Key('more_templates_tile'),
                  icon: Icons.description_outlined,
                  color: const Color(0xFFB4570C),
                  background: AppColors.amberSoft,
                  title: 'Email templates',
                  subtitle: 'Reusable subject and body snippets',
                  onTap: () => context.push('/more/templates'),
                ),
                const Divider(height: 1, indent: 62),
                _MoreTile(
                  key: const Key('more_reminders_tile'),
                  icon: Icons.notifications_active_outlined,
                  color: const Color(0xFF0B7A9B),
                  background: const Color(0xFFE3F4FA),
                  title: 'Reminders',
                  subtitle: 'Follow-ups saved in your workspace',
                  onTap: () => context.push('/more/reminders'),
                ),
                const Divider(height: 1, indent: 62),
                _MoreTile(
                  key: const Key('more_notifications_tile'),
                  icon: Icons.notifications_active_outlined,
                  color: AppColors.primary,
                  background: AppColors.primarySoft,
                  title: 'Notifications',
                  subtitle: 'Alerts, unread state and account activity',
                  onTap: () => context.push('/notifications'),
                ),
                const Divider(height: 1, indent: 62),
                _MoreTile(
                  key: const Key('more_settings_tile'),
                  icon: Icons.settings_outlined,
                  color: AppColors.muted,
                  background: const Color(0xFFEEF2F7),
                  title: 'Settings',
                  subtitle: 'Notifications, privacy and about',
                  onTap: () => context.push('/more/settings'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          AppCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: gmail.isConnected
                            ? AppColors.successSoft
                            : gmail.status == GmailConnectionStatus.error
                                ? AppColors.dangerSoft
                                : AppColors.primarySoft,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        gmail.isConnected
                            ? Icons.mark_email_read_rounded
                            : gmail.status == GmailConnectionStatus.error
                                ? Icons.link_off_rounded
                                : Icons.mark_email_unread_outlined,
                        color: gmail.isConnected
                            ? AppColors.success
                            : gmail.status == GmailConnectionStatus.error
                                ? AppColors.danger
                                : AppColors.primary,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            'Gmail connection',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            gmail.isConnected
                                ? '${gmail.profile?.emailAddress ?? user.email} · read, send and organise mail'
                                : gmail.isConnecting
                                    ? 'Waiting for Google authorization…'
                                    : 'Connect Gmail to sync your real inbox and send email',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (gmail.isConnected)
                      const StatusPill(
                        label: 'Connected',
                        color: AppColors.success,
                        background: AppColors.successSoft,
                        dense: true,
                      ),
                  ],
                ),
                if (gmail.connectionError != null &&
                    gmail.connectionError!.trim().isNotEmpty) ...<Widget>[
                  const SizedBox(height: 12),
                  InlineNotice(message: gmail.connectionError!),
                ],
                const SizedBox(height: 12),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: gmail.isConnected
                          ? OutlinedButton.icon(
                              key: const Key('more_disconnect_gmail_button'),
                              onPressed: () => _disconnectGmail(context, ref),
                              icon: const Icon(Icons.link_off_rounded, size: 18),
                              label: const Text('Disconnect Gmail'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.danger,
                                side: const BorderSide(
                                  color: Color(0xFFF0B8B4),
                                ),
                              ),
                            )
                          : FilledButton.icon(
                              key: const Key('more_connect_gmail_button'),
                              onPressed: gmail.isConnecting
                                  ? null
                                  : () => gmailController.connect(prompt: true),
                              icon: gmail.isConnecting
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2.2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.link_rounded, size: 18),
                              label: Text(
                                gmail.isConnecting
                                    ? 'Connecting…'
                                    : 'Connect Gmail',
                              ),
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Icon(
                      Icons.lock_outline_rounded,
                      color: AppColors.primary,
                      size: 18,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'AutoMail requests the gmail.modify scope only. Short-lived Gmail access tokens stay in memory; the refresh token is encrypted in Supabase Vault and never sent to this app.',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontSize: 11.5,
                            ),
                      ),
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

class _MoreTile extends StatelessWidget {
  const _MoreTile({
    super.key,
    required this.icon,
    required this.color,
    required this.background,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final Color color;
  final Color background;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Row(
          children: <Widget>[
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: color, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                  const SizedBox(height: 1),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.faint,
            ),
          ],
        ),
      ),
    );
  }
}
