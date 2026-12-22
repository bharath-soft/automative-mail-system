import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// "Continue with Google" button for platforms that support
/// `GoogleSignIn.authenticate()` (Android, iOS, macOS).
///
/// On web this file is swapped for `google_sign_in_button_web.dart` through a
/// conditional export, which renders the Google Identity Services button.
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
    final bool enabled = onPressed != null && !isLoading;

    return SizedBox(
      width: double.infinity,
      height: 52,
      child: OutlinedButton(
        key: const Key('google_sign_in_button'),
        onPressed: enabled ? onPressed : null,
        style: OutlinedButton.styleFrom(
          backgroundColor: Colors.white,
          disabledBackgroundColor: Colors.white,
          foregroundColor: const Color(0xFF1F1F1F),
          disabledForegroundColor: const Color(0xFF1F1F1F).withValues(alpha: 0.55),
          side: const BorderSide(color: Color(0xFFDADCE0)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.1,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (isLoading)
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2.4),
              )
            else
              const _GoogleGLogo(size: 20),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                isLoading ? 'Signing in…' : label,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoogleGLogo extends StatelessWidget {
  const _GoogleGLogo({this.size = 20});

  final double size;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.square(size),
      painter: const _GoogleGLogoPainter(),
    );
  }
}

/// Small scalable approximation of the multicolour Google "G" mark.
class _GoogleGLogoPainter extends CustomPainter {
  const _GoogleGLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final double stroke = size.width * 0.2;
    final Rect rect = Rect.fromLTWH(
      stroke / 2,
      stroke / 2,
      size.width - stroke,
      size.height - stroke,
    );
    final Paint arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;

    void drawArc(Color color, double startDegrees, double sweepDegrees) {
      arcPaint.color = color;
      canvas.drawArc(
        rect,
        startDegrees * math.pi / 180,
        sweepDegrees * math.pi / 180,
        false,
        arcPaint,
      );
    }

    const Color blue = Color(0xFF4285F4);
    drawArc(const Color(0xFFEA4335), 225, 90); // top
    drawArc(const Color(0xFFFBBC05), 135, 90); // left
    drawArc(const Color(0xFF34A853), 45, 90); // bottom
    drawArc(blue, -5, 50); // right

    final Paint barPaint = Paint()
      ..color = blue
      ..style = PaintingStyle.fill;
    canvas.drawRect(
      Rect.fromLTWH(
        size.width * 0.5,
        size.height * 0.5 - stroke / 2,
        size.width * 0.4,
        stroke,
      ),
      barPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _GoogleGLogoPainter oldDelegate) => false;
}
