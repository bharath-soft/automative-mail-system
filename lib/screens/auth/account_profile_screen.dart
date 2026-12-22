import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/auth_failure.dart';
import '../../models/user_model.dart';
import '../../providers/auth_provider.dart';
import '../../providers/gmail_controller.dart';
import '../../widgets/auth/user_avatar.dart';

/// Displays the connected Google account and allows signing out.
class AccountProfileScreen extends ConsumerWidget {
  const AccountProfileScreen({super.key, required this.provider});

  final AuthProvider provider;

  Future<void> _confirmSignOut(BuildContext context) async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Sign out of AutoMail?'),
        content: const Text(
          'You will need to sign in with Google again to access your dashboard.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const Key('confirm_sign_out_button'),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;
    await provider.signOut();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final GmailState gmail = ref.watch(gmailControllerProvider);
    final String gmailAccessValue = gmail.isConnected
        ? '${gmail.profile?.emailAddress ?? provider.user?.email ?? 'Gmail'} · gmail.modify'
        : gmail.isConnecting
            ? 'Connecting…'
            : gmail.status == GmailConnectionStatus.error
                ? 'Connection needs attention'
                : 'Not connected';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Account'),
      ),
      body: ListenableBuilder(
        listenable: provider,
        builder: (BuildContext context, Widget? _) {
          final AppUser? user = provider.user;
          if (user == null) {
            // The root widget replaces this screen with the login screen on
            // sign-out; this is only a brief safety fallback.
            return const Center(child: CircularProgressIndicator());
          }

          final bool signingOut = provider.isSigningOut;
          final AuthFailure? signOutFailure = provider.signOutFailure;

          return Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    _ProfileHeaderCard(user: user),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: const Color(0xFFE3ECF5)),
                      ),
                      child: Column(
                        children: <Widget>[
                          _ProfileDetailRow(
                            icon: Icons.badge_outlined,
                            label: 'Full name',
                            value: user.effectiveName,
                          ),
                          const Divider(height: 1),
                          _ProfileDetailRow(
                            icon: Icons.alternate_email_rounded,
                            label: 'Google email',
                            value: user.email,
                          ),
                          const Divider(height: 1),
                          const _ProfileDetailRow(
                            icon: Icons.account_circle_outlined,
                            label: 'Authentication',
                            value: 'Google OAuth 2.0',
                          ),
                          const Divider(height: 1),
                          _ProfileDetailRow(
                            icon: Icons.folder_shared_outlined,
                            label: 'Gmail access',
                            value: gmailAccessValue,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    if (signOutFailure != null) ...<Widget>[
                      Container(
                        key: const Key('sign_out_error_box'),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFDECEC),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: const Color(0xFFF5C2C0)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Icon(
                              Icons.error_outline_rounded,
                              color: Color(0xFFB3261E),
                              size: 20,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                signOutFailure.message,
                                style: const TextStyle(
                                  color: Color(0xFF8C1D18),
                                  fontSize: 13,
                                  height: 1.35,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                    SizedBox(
                      height: 52,
                      child: OutlinedButton.icon(
                        key: const Key('sign_out_button'),
                        onPressed: signingOut ? null : () => _confirmSignOut(context),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFB3261E),
                          disabledForegroundColor: const Color(0xFFB3261E).withValues(alpha: 0.5),
                          backgroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFFF0B8B4)),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          textStyle: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        icon: signingOut
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(strokeWidth: 2.4),
                              )
                            : const Icon(Icons.logout_rounded),
                        label: Text(signingOut ? 'Signing out…' : 'Sign out'),
                      ),
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      'Signing out disconnects AutoMail from your Google account on this device. You can sign in again at any time.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF7B8FA3),
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ProfileHeaderCard extends StatelessWidget {
  const _ProfileHeaderCard({required this.user});

  final AppUser user;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 26),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFE3ECF5)),
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: const Color(0xFF1769AA).withValues(alpha: 0.06),
            blurRadius: 22,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: <Widget>[
          Stack(
            alignment: Alignment.bottomRight,
            children: <Widget>[
              UserAvatar(user: user, radius: 48),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: Container(
                  width: 22,
                  height: 22,
                  decoration: const BoxDecoration(
                    color: Color(0xFF1E8E5A),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.check_rounded, color: Colors.white, size: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            user.effectiveName,
            key: const Key('profile_name'),
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Color(0xFF102A43),
              letterSpacing: -0.4,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            user.email,
            key: const Key('profile_email'),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14.5, color: Color(0xFF5B7083)),
          ),
          const SizedBox(height: 14),
          Container(
            key: const Key('profile_connected_status'),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFE7F6EE),
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(Icons.verified_user_outlined, size: 15, color: Color(0xFF1E8E5A)),
                SizedBox(width: 6),
                Text(
                  'Connected to Google',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: Color(0xFF1E8E5A),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileDetailRow extends StatelessWidget {
  const _ProfileDetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 20, color: const Color(0xFF1769AA)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  label,
                  style: const TextStyle(fontSize: 11.5, color: Color(0xFF7B8FA3)),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF102A43),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
