import 'package:material_ui/material_ui.dart';

import '../../models/auth_failure.dart';

/// Friendly, full-screen error state for authentication failures.
///
/// Only [AuthFailure.message] is shown; raw exceptions and stack traces are
/// never exposed to the user.
class AuthErrorScreen extends StatelessWidget {
  const AuthErrorScreen({
    super.key,
    required this.failure,
    required this.onRetry,
  });

  final AuthFailure failure;
  final VoidCallback onRetry;

  IconData get _icon {
    switch (failure.kind) {
      case AuthErrorKind.network:
        return Icons.wifi_off_rounded;
      case AuthErrorKind.configuration:
        return Icons.settings_ethernet_rounded;
      case AuthErrorKind.unsupportedPlatform:
        return Icons.devices_other_rounded;
      case AuthErrorKind.accountDisconnected:
        return Icons.link_off_rounded;
      case AuthErrorKind.canceled:
      case AuthErrorKind.unknown:
        return Icons.error_outline_rounded;
    }
  }

  String get _title {
    switch (failure.kind) {
      case AuthErrorKind.network:
        return 'No internet connection';
      case AuthErrorKind.configuration:
        return 'Configuration problem';
      case AuthErrorKind.unsupportedPlatform:
        return 'Platform not supported';
      case AuthErrorKind.accountDisconnected:
        return 'Account disconnected';
      case AuthErrorKind.canceled:
      case AuthErrorKind.unknown:
        return 'Unable to sign in';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F8FC),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Container(
                    width: 84,
                    height: 84,
                    decoration: BoxDecoration(
                      color: const Color(0xFF1769AA),
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: const Icon(
                      Icons.mark_email_unread_rounded,
                      color: Colors.white,
                      size: 42,
                    ),
                  ),
                  const SizedBox(height: 26),
                  Container(
                    width: 64,
                    height: 64,
                    decoration: const BoxDecoration(
                      color: Color(0xFFFDECEC),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(_icon, color: const Color(0xFFB3261E), size: 30),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    _title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF102A43),
                      letterSpacing: -0.4,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      failure.message,
                      key: const Key('auth_error_message'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 15,
                        height: 1.5,
                        color: Color(0xFF5B7083),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: FilledButton.icon(
                      key: const Key('auth_retry_button'),
                      onPressed: onRetry,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Try again'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Your AutoMail dashboard remains protected until Google sign-in succeeds.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: Color(0xFF8AA0B4), height: 1.4),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
