/// Reusable representation of the signed-in AutoMail user.
///
/// Only the basic profile information returned by Google Sign-In is kept in
/// memory. No tokens or credentials are stored in this model.
class AppUser {
  const AppUser({
    required this.id,
    required this.email,
    this.displayName,
    this.photoUrl,
    this.authenticationProvider = 'google',
    this.isAuthenticated = true,
  });

  final String id;
  final String? displayName;
  final String email;
  final String? photoUrl;
  final String authenticationProvider;
  final bool isAuthenticated;

  /// Display name with a readable fallback when Google does not return one.
  String get effectiveName {
    final String? name = displayName?.trim();
    if (name != null && name.isNotEmpty) return name;
    final String localPart = email.split('@').first.trim();
    return localPart.isEmpty ? 'Google user' : localPart;
  }

  /// One or two initials used as an avatar fallback.
  String get initials {
    final String name = effectiveName.trim();
    if (name.isEmpty) return '?';
    final List<String> parts = name
        .split(RegExp(r'\s+'))
        .where((String part) => part.isNotEmpty)
        .toList();
    if (parts.length >= 2) {
      return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
    }
    return name[0].toUpperCase();
  }
}
