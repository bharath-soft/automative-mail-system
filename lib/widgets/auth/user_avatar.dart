import 'package:material_ui/material_ui.dart';

import '../../models/user_model.dart';

/// Displays the Google profile picture with a graceful initials fallback.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.user,
    this.radius = 24,
    this.backgroundColor = const Color(0xFFE4F0FA),
    this.foregroundColor = const Color(0xFF1769AA),
  });

  final AppUser user;
  final double radius;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    final double size = radius * 2;
    final Widget fallback = CircleAvatar(
      radius: radius,
      backgroundColor: backgroundColor,
      child: Text(
        user.initials,
        style: TextStyle(
          color: foregroundColor,
          fontWeight: FontWeight.w800,
          fontSize: radius * 0.72,
          letterSpacing: -0.5,
        ),
      ),
    );

    final String? photoUrl = user.photoUrl;
    if (photoUrl == null || photoUrl.trim().isEmpty) return fallback;

    return SizedBox(
      width: size,
      height: size,
      child: ClipOval(
        child: Image.network(
          photoUrl,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (BuildContext context, Object error, StackTrace? stackTrace) =>
              fallback,
          loadingBuilder: (
            BuildContext context,
            Widget child,
            ImageChunkEvent? loadingProgress,
          ) =>
              loadingProgress == null ? child : fallback,
        ),
      ),
    );
  }
}
