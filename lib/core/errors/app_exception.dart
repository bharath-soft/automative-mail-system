/// User-safe application exceptions.
///
/// Exception messages are written so they can be shown directly in the UI and
/// never contain access tokens, refresh tokens, authorization codes or raw
/// stack traces.
library;

class AppException implements Exception {
  const AppException(this.message, {this.debugDetail});

  final String message;
  final String? debugDetail;

  @override
  String toString() => 'AppException($message)';
}

/// Failure raised while saving/loading data through Supabase repositories.
class BackendException extends AppException {
  const BackendException(
    super.message, {
    this.network = false,
    super.debugDetail,
  });

  /// True when the backend could not be reached because of connectivity.
  final bool network;
}

/// Failure raised while requesting Gmail OAuth access through Google Sign-In.
class GmailAuthException extends AppException {
  const GmailAuthException(
    super.message, {
    this.canceled = false,
    this.configuration = false,
    super.debugDetail,
  });

  final bool canceled;
  final bool configuration;
}

enum GmailErrorKind {
  unauthorized,
  forbidden,
  notFound,
  rateLimited,
  invalidRequest,
  network,
  server,
  unknown,
}

/// Failure returned by the Gmail REST API.
class GmailApiException extends AppException {
  const GmailApiException(
    super.message, {
    required this.kind,
    this.statusCode,
    super.debugDetail,
  });

  factory GmailApiException.unauthenticated() => const GmailApiException(
        'Gmail access expired. Reconnect Gmail to continue.',
        kind: GmailErrorKind.unauthorized,
        statusCode: 401,
        debugDetail: 'gmail-401',
      );

  factory GmailApiException.network() => const GmailApiException(
        'Could not reach Gmail. Check your internet connection and try again.',
        kind: GmailErrorKind.network,
        debugDetail: 'gmail-network',
      );

  final GmailErrorKind kind;
  final int? statusCode;

  bool get isUnauthorized => kind == GmailErrorKind.unauthorized;
}
