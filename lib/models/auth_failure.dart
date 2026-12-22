/// Categories of authentication failures that the UI can present.
enum AuthErrorKind {
  network,
  canceled,
  configuration,
  unsupportedPlatform,
  accountDisconnected,
  unknown,
}

/// A user-safe authentication failure.
///
/// [message] is always safe to show in the UI. [debugDetail] is only used for
/// non-sensitive debug logging and must never contain tokens, codes, or profile
/// data.
class AuthFailure implements Exception {
  const AuthFailure(this.kind, this.message, {this.debugDetail});

  factory AuthFailure.fromKind(AuthErrorKind kind, {String? debugDetail}) {
    return AuthFailure(kind, messageFor(kind), debugDetail: debugDetail);
  }

  final AuthErrorKind kind;
  final String message;
  final String? debugDetail;

  static String messageFor(AuthErrorKind kind) {
    switch (kind) {
      case AuthErrorKind.network:
        return 'Please check your internet connection.';
      case AuthErrorKind.canceled:
        return 'Google sign-in was cancelled.';
      case AuthErrorKind.configuration:
        return 'Google authentication configuration is invalid.';
      case AuthErrorKind.unsupportedPlatform:
        return 'Google sign-in is not available on this platform.';
      case AuthErrorKind.accountDisconnected:
        return 'Your Google account was disconnected. Please sign in again.';
      case AuthErrorKind.unknown:
        return 'Google sign-in failed. Please try again.';
    }
  }

  /// Whether the user backed out of the Google flow.
  bool get isCanceled => kind == AuthErrorKind.canceled;

  @override
  String toString() => 'AuthFailure(${kind.name})';
}
