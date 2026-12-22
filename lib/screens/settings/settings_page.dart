import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/config/app_config.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/activity_models.dart';
import '../../models/auth_failure.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/gmail_controller.dart';
import '../../providers/settings_controllers.dart';
import '../../widgets/common/app_widgets.dart';

/// Notification preferences, privacy details and app information.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key, required this.auth, required this.user});

  final AuthProvider auth;
  final AppUser user;

  Future<void> _update(
    BuildContext context,
    WidgetRef ref, {
    bool? newEmail,
    bool? scheduledEmail,
    bool? automationActivity,
    bool? pushEnabled,
    bool? quietHoursEnabled,
    String? quietHoursStart,
    String? quietHoursEnd,
    int? utcOffsetMinutes,
  }) async {
    final String? error = await ref
        .read(notificationPreferencesControllerProvider.notifier)
        .save(
          newEmail: newEmail,
          scheduledEmail: scheduledEmail,
          automationActivity: automationActivity,
          pushEnabled: pushEnabled,
          quietHoursEnabled: quietHoursEnabled,
          quietHoursStart: quietHoursStart,
          quietHoursEnd: quietHoursEnd,
          utcOffsetMinutes: utcOffsetMinutes,
        );
    if (error != null && context.mounted) {
      AppSnack.show(context, error, isError: true);
    }
  }

  List<int> _utcOffsetOptions(int current) {
    final List<int> options = <int>[];
    for (int minutes = -720; minutes <= 840; minutes += 30) {
      options.add(minutes);
    }
    if (!options.contains(current)) {
      options.add(current);
      options.sort();
    }
    return options;
  }

  TimeOfDay _parseDbTime(String? value, TimeOfDay fallback) {
    final List<String> parts = (value ?? '').split(':');
    if (parts.length < 2) return fallback;
    final int? hour = int.tryParse(parts[0]);
    final int? minute = int.tryParse(parts[1]);
    if (hour == null || minute == null) return fallback;
    if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return fallback;
    return TimeOfDay(hour: hour, minute: minute);
  }

  Future<void> _pickQuietTime(
    BuildContext context,
    WidgetRef ref,
    NotificationPreferences prefs, {
    required bool start,
  }) async {
    final TimeOfDay initial = _parseDbTime(
      start ? prefs.quietHoursStart : prefs.quietHoursEnd,
      start ? const TimeOfDay(hour: 22, minute: 0) : const TimeOfDay(hour: 7, minute: 0),
    );
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: initial,
      helpText: start ? 'Quiet hours start' : 'Quiet hours end',
    );
    if (picked == null || !context.mounted) return;
    final String formatted =
        '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}:00';
    await _update(
      context,
      ref,
      quietHoursEnabled: true,
      quietHoursStart: start ? formatted : null,
      quietHoursEnd: start ? null : formatted,
    );
  }

  String _formatUtcOffset(int minutes) {
    final String sign = minutes >= 0 ? '+' : '-';
    final int absolute = minutes.abs();
    final String hours = (absolute ~/ 60).toString().padLeft(2, '0');
    final String mins = (absolute % 60).toString().padLeft(2, '0');
    return 'UTC$sign$hours:$mins';
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Sign out of AutoMail?',
      message:
          'You will need to sign in with Google again to access your dashboard.',
      confirmLabel: 'Sign out',
    );
    if (!confirmed) return;
    await auth.signOut();
    if (!context.mounted) return;
    final AuthFailure? failure = auth.signOutFailure;
    if (failure != null) {
      AppSnack.show(context, failure.message, isError: true);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<NotificationPreferences> prefsAsync =
        ref.watch(notificationPreferencesControllerProvider);
    final GmailState gmail = ref.watch(gmailControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
      ),
      body: PageWidth(
        maxWidth: 820,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: <Widget>[
            const SectionHeader(
              title: 'Notifications',
              subtitle:
                  'Choose which events appear in your notification centre and are eligible for push alerts.',
            ),
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.all(16),
              child: prefsAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: LoadingStateView(message: 'Loading preferences…'),
                ),
                error: (Object error, StackTrace _) => ErrorStateView(
                  compact: true,
                  title: 'Could not load preferences',
                  message: 'Please check your connection and try again.',
                  onRetry: () =>
                      ref.read(notificationPreferencesControllerProvider.notifier).refresh(),
                ),
                data: (NotificationPreferences prefs) {
                  final bool quietHours = prefs.quietHoursStart != null &&
                      prefs.quietHoursEnd != null;
                  return Column(
                    children: <Widget>[
                      _SwitchTile(
                        key: const Key('pref_new_email'),
                        icon: Icons.mark_email_unread_outlined,
                        title: 'New email',
                        subtitle: 'Alert me when new mail arrives',
                        value: prefs.newEmail,
                        onChanged: (bool value) =>
                            _update(context, ref, newEmail: value),
                      ),
                      const Divider(height: 1),
                      _SwitchTile(
                        key: const Key('pref_scheduled_email'),
                        icon: Icons.schedule_send_outlined,
                        title: 'Scheduled email',
                        subtitle: 'Updates about queued emails',
                        value: prefs.scheduledEmail,
                        onChanged: (bool value) =>
                            _update(context, ref, scheduledEmail: value),
                      ),
                      const Divider(height: 1),
                      _SwitchTile(
                        key: const Key('pref_automation'),
                        icon: Icons.auto_awesome_outlined,
                        title: 'Automation activity',
                        subtitle: 'Auto-reply and rule events',
                        value: prefs.automationActivity,
                        onChanged: (bool value) =>
                            _update(context, ref, automationActivity: value),
                      ),
                      const Divider(height: 1),
                      _SwitchTile(
                        key: const Key('pref_push'),
                        icon: Icons.notifications_none_rounded,
                        title: 'Push notifications',
                        subtitle:
                            'Send alerts to this device when Firebase push is configured',
                        value: prefs.pushEnabled,
                        onChanged: (bool value) =>
                            _update(context, ref, pushEnabled: value),
                      ),
                      const Divider(height: 1),
                      _SwitchTile(
                        key: const Key('pref_quiet_hours'),
                        icon: Icons.nightlight_outlined,
                        title: 'Quiet hours',
                        subtitle: quietHours
                            ? '${AppFormatters.formatDbTime(prefs.quietHoursStart) ?? '10:00 PM'} – ${AppFormatters.formatDbTime(prefs.quietHoursEnd) ?? '7:00 AM'} • push paused (${_formatUtcOffset(prefs.utcOffsetMinutes)})'
                            : 'Pause push alerts during a time window',
                        value: quietHours,
                        onChanged: (bool value) =>
                            _update(context, ref, quietHoursEnabled: value),
                      ),
                      if (quietHours)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(50, 2, 0, 8),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: <Widget>[
                              OutlinedButton.icon(
                                key: const Key('pref_quiet_start'),
                                onPressed: () => _pickQuietTime(
                                  context,
                                  ref,
                                  prefs,
                                  start: true,
                                ),
                                icon: const Icon(
                                  Icons.bedtime_outlined,
                                  size: 16,
                                ),
                                label: Text(
                                  'Start ${AppFormatters.formatDbTime(prefs.quietHoursStart) ?? '10:00 PM'}',
                                ),
                              ),
                              OutlinedButton.icon(
                                key: const Key('pref_quiet_end'),
                                onPressed: () => _pickQuietTime(
                                  context,
                                  ref,
                                  prefs,
                                  start: false,
                                ),
                                icon: const Icon(
                                  Icons.wb_sunny_outlined,
                                  size: 16,
                                ),
                                label: Text(
                                  'End ${AppFormatters.formatDbTime(prefs.quietHoursEnd) ?? '7:00 AM'}',
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (quietHours)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(50, 2, 12, 10),
                          child: Row(
                            children: <Widget>[
                              const Icon(
                                Icons.public_rounded,
                                size: 17,
                                color: AppColors.muted,
                              ),
                              const SizedBox(width: 8),
                              const Expanded(
                                child: Text(
                                  'Timezone for quiet hours',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.ink,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: KeyedSubtree(
                                  key: const Key('pref_utc_offset'),
                                  child: DropdownButtonFormField<int>(
                                    key: ValueKey<int>(prefs.utcOffsetMinutes),
                                    initialValue: prefs.utcOffsetMinutes,
                                    isDense: true,
                                    decoration: const InputDecoration(
                                      isDense: true,
                                      contentPadding: EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                    ),
                                    items: _utcOffsetOptions(
                                      prefs.utcOffsetMinutes,
                                    )
                                        .map(
                                          (int minutes) =>
                                              DropdownMenuItem<int>(
                                            value: minutes,
                                            child: Text(
                                              _formatUtcOffset(minutes),
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                              ),
                                            ),
                                          ),
                                        )
                                        .toList(growable: false),
                                    onChanged: (int? value) {
                                      if (value == null) return;
                                      _update(
                                        context,
                                        ref,
                                        utcOffsetMinutes: value,
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
            const SizedBox(height: 10),
            const InlineNotice(
              message:
                  'Alerts are always recorded in your in-app notification centre. Device push is optional: it starts after Firebase is configured and you allow notifications on this device.',
              icon: Icons.notifications_active_outlined,
              foreground: Color(0xFF31536F),
              background: AppColors.primarySoft,
              border: Color(0xFFCFE0F7),
            ),
            const SizedBox(height: 10),
            Align(
              alignment: Alignment.centerLeft,
              child: OutlinedButton.icon(
                key: const Key('settings_notifications_button'),
                onPressed: () => context.push('/notifications'),
                icon: const Icon(Icons.notifications_none_rounded, size: 18),
                label: const Text('Open notification centre'),
              ),
            ),
            const SizedBox(height: 24),
            const SectionHeader(
              title: 'Account & security',
              subtitle: 'Your identity and how AutoMail protects it',
            ),
            const SizedBox(height: 12),
            AppCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: <Widget>[
                  _InfoRow(
                    icon: Icons.person_outline_rounded,
                    label: 'Signed in as',
                    value: '${user.effectiveName} · ${user.email}',
                  ),
                  const Divider(height: 20),
                  const _InfoRow(
                    icon: Icons.verified_user_outlined,
                    label: 'Authentication',
                    value: 'Google OAuth 2.0 · Supabase session',
                  ),
                  const Divider(height: 20),
                  _InfoRow(
                    icon: Icons.mark_email_read_outlined,
                    label: 'Gmail',
                    value: gmail.isConnected
                        ? 'Connected · ${gmail.profile?.emailAddress ?? user.email}'
                        : 'Not connected',
                  ),
                  const Divider(height: 20),
                  const _InfoRow(
                    icon: Icons.lock_outline_rounded,
                    label: 'Gmail scope',
                    value: AppConfig.gmailModifyScope,
                  ),
                  const Divider(height: 20),
                  const _InfoRow(
                    icon: Icons.shield_outlined,
                    label: 'Token storage',
                    value:
                        'Gmail access tokens stay in memory only; refresh tokens are encrypted in Supabase Vault. Supabase rows are protected by Row Level Security.',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            const SectionHeader(title: 'About'),
            const SizedBox(height: 12),
            const AppCard(
              padding: EdgeInsets.all(16),
              child: Column(
                children: <Widget>[
                  _InfoRow(
                    icon: Icons.mark_email_unread_rounded,
                    label: 'Application',
                    value: '${AppConfig.appName} ${AppConfig.appVersion}',
                  ),
                  Divider(height: 20),
                  _InfoRow(
                    icon: Icons.cloud_outlined,
                    label: 'Backend',
                    value: 'Supabase (Postgres with Row Level Security)',
                  ),
                  Divider(height: 20),
                  _InfoRow(
                    icon: Icons.mail_outline_rounded,
                    label: 'Mailbox',
                    value: 'Gmail REST API',
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            OutlinedButton.icon(
              key: const Key('settings_sign_out_button'),
              onPressed: () => _confirmSignOut(context),
              icon: const Icon(Icons.logout_rounded, size: 18),
              label: const Text('Sign out'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.danger,
                side: const BorderSide(color: Color(0xFFF0B8B4)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SwitchTile extends StatelessWidget {
  const _SwitchTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: AppColors.primarySoft,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: AppColors.primary, size: 19),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.muted,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          Switch(value: value, onChanged: onChanged),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: 19, color: AppColors.primary),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: const TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.ink,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
