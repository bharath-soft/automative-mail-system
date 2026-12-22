import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/errors/app_exception.dart';

/// Shared helpers for Supabase-backed repositories. Every query still relies on
/// Postgres Row Level Security; these helpers only supply the current user id
/// for inserts/filters and map errors into user-safe messages.
String requireUserId(SupabaseClient client) {
  final String? id = client.auth.currentUser?.id;
  if (id == null || id.isEmpty) {
    throw const BackendException(
      'Your session has expired. Please sign in again.',
      debugDetail: 'no-auth-user',
    );
  }
  return id;
}

BackendException mapBackendError(Object error, {required String action}) {
  if (error is BackendException) return error;
  if (error is PostgrestException) {
    final String debug = 'postgrest-${error.code ?? 'unknown'}';
    switch (error.code) {
      case '23505':
        return BackendException(
          'That item already exists.',
          debugDetail: debug,
        );
      case '23503':
        return BackendException(
          'A related item could not be found. Please refresh and try again.',
          debugDetail: debug,
        );
      case '42501':
      case 'PGRST301':
        return BackendException(
          'You do not have permission to $action.',
          debugDetail: debug,
        );
      case 'PGRST116':
        return BackendException(
          'That item could not be found. Please refresh and try again.',
          debugDetail: debug,
        );
      default:
        return BackendException(
          'Could not $action. Please try again.',
          debugDetail: debug,
        );
    }
  }
  if (error is AuthException) {
    return BackendException(
      'Your session has expired. Please sign in again.',
      debugDetail: 'auth-${error.runtimeType}',
    );
  }
  if (error is BackendException) return error;
  return BackendException(
    'Could not $action. Check your connection and try again.',
    network: true,
    debugDetail: error.runtimeType.toString(),
  );
}
