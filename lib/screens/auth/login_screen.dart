import 'package:material_ui/material_ui.dart';

import '../../models/auth_failure.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/auth/google_sign_in_button.dart';

/// Entry screen shown when no Google account is connected.
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key, required this.provider});

  final AuthProvider provider;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: ListenableBuilder(
          listenable: provider,
          builder: (BuildContext context, Widget? _) {
            final bool isBusy = provider.status == AuthStatus.authenticating;
            final AuthFailure? failure = provider.failure;
            final bool canStart = provider.supportsButtonAuth;
            final bool webFlow = provider.usesWebButton;

            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Container(
                        width: 88,
                        height: 88,
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: <Color>[Color(0xFF1769AA), Color(0xFF4796D7)],
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                          ),
                          borderRadius: BorderRadius.circular(26),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: const Color(0xFF1769AA).withValues(alpha: 0.25),
                              blurRadius: 24,
                              offset: const Offset(0, 12),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.mark_email_unread_rounded,
                          color: Colors.white,
                          size: 44,
                        ),
                      ),
                      const SizedBox(height: 22),
                      const Text(
                        'AUTOMAIL',
                        style: TextStyle(
                          color: Color(0xFF1769AA),
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                          letterSpacing: 2.0,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Welcome to AutoMail',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF102A43),
                          letterSpacing: -0.6,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        'Simplify your email management with intelligent email automation.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 15,
                          height: 1.5,
                          color: Color(0xFF5B7083),
                        ),
                      ),
                      const SizedBox(height: 32),
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: const Color(0xFFE3ECF5)),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: const Color(0xFF1769AA).withValues(alpha: 0.07),
                              blurRadius: 24,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: <Widget>[
                            const Text(
                              'Sign in to continue',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF102A43),
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Use your Google account to access your AutoMail dashboard.',
                              style: TextStyle(
                                fontSize: 13,
                                color: Color(0xFF5B7083),
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 18),
                            GoogleSignInButton(
                              isLoading: isBusy,
                              onPressed: (canStart && !isBusy && !webFlow)
                                  ? () => provider.signIn()
                                  : null,
                            ),
                            if (!canStart && !webFlow) ...<Widget>[
                              const SizedBox(height: 12),
                              const _InlineNote(
                                icon: Icons.info_outline_rounded,
                                text: 'Google sign-in is not available on this platform.',
                                color: Color(0xFF5B7083),
                              ),
                            ],
                            if (failure != null) ...<Widget>[
                              const SizedBox(height: 14),
                              _LoginErrorBox(message: failure.message),
                            ],
                            const SizedBox(height: 16),
                            const _InlineNote(
                              icon: Icons.lock_outline_rounded,
                              text:
                                  'Sign-in uses your basic Google profile. Gmail access is requested separately, only after you choose to connect it.',
                              color: Color(0xFF7B8FA3),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      const Text(
                        'Secure sign-in powered by Google',
                        style: TextStyle(fontSize: 12, color: Color(0xFF8AA0B4)),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LoginErrorBox extends StatelessWidget {
  const _LoginErrorBox({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: const Key('login_error_box'),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: const Color(0xFFFDECEC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFF5C2C0)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Icon(Icons.error_outline_rounded, color: Color(0xFFB3261E), size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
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
    );
  }
}

class _InlineNote extends StatelessWidget {
  const _InlineNote({
    required this.icon,
    required this.text,
    required this.color,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: 1),
          child: Icon(icon, size: 14, color: color),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            style: TextStyle(fontSize: 11.5, color: color, height: 1.35),
          ),
        ),
      ],
    );
  }
}
