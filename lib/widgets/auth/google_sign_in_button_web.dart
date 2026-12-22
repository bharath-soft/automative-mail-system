import 'package:material_ui/material_ui.dart';
import 'package:google_sign_in_web/web_only.dart' as web;

/// Web implementation of the Google sign-in button.
///
/// Google Identity Services requires its own rendered button on web, so
/// [onPressed] is not used. Taps are reported through
/// `GoogleSignIn.authenticationEvents` and handled by `AuthProvider`.
class GoogleSignInButton extends StatelessWidget {
  const GoogleSignInButton({
    super.key,
    this.onPressed,
    this.isLoading = false,
    this.label = 'Continue with Google',
  });

  final VoidCallback? onPressed;
  final bool isLoading;
  final String label;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 52,
      child: web.renderButton(
        configuration: web.GSIButtonConfiguration(
          type: web.GSIButtonType.standard,
          theme: web.GSIButtonTheme.outline,
          size: web.GSIButtonSize.large,
          text: web.GSIButtonText.continueWith,
          shape: web.GSIButtonShape.pill,
          logoAlignment: web.GSIButtonLogoAlignment.center,
          minimumWidth: 260,
        ),
      ),
    );
  }
}
