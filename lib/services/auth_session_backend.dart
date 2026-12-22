import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/errors/app_exception.dart';
import '../models/user_model.dart';
import 'google_auth_service.dart';

/// Bridges Google Sign-In identity with the application's own Supabase session.
///
/// In production Google returns an OpenID Connect ID token which is exchanged
/// with Supabase Auth (`signInWithIdToken`). Supabase then issues its own JWT
/// and user id, which every Row Level Security policy uses.
abstract class AuthSessionBackend {
  /// Exchanges the current Google ID token for a Supabase session.
  Future<AppUser> exchangeGoogleIdToken(AppUser googleUser);

  /// Returns the user for a still-valid persisted Supabase session, or `null`
  /// when there is none. Used after a web reload or app restart when the
  /// Google SDK has no cached account but the Supabase session was restored
  /// from secure storage.
  Future<AppUser?> restoreSession();

  /// Ends the application session. Best-effort; never logs tokens.
  Future<void> signOut();
}

class SupabaseAuthBackend implements AuthSessionBackend {
  SupabaseAuthBackend({
    required SupabaseClient client,
    required GoogleAuthService googleAuth,
  })  : _client = client,
        _googleAuth = googleAuth;

  final SupabaseClient _client;
  final GoogleAuthService _googleAuth;

  @override
  Future<AppUser> exchangeGoogleIdToken(AppUser googleUser) async {
    final String? idToken = await _googleAuth.getIdToken();
    if (idToken == null || idToken.isEmpty) {
      throw const BackendException(
        'Google did not return a sign-in token. Please try again.',
        debugDetail: 'google-missing-id-token',
      );
    }

    try {
      final AuthResponse response = await _client.auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: idToken,
        nonce: _googleAuth.authNonce.isEmpty ? null : _googleAuth.authNonce,
      );
      final User? supabaseUser = response.user;
      if (supabaseUser == null) {
        throw const BackendException(
          'AutoMail could not create your account session. Please try again.',
          debugDetail: 'supabase-empty-user',
        );
      }
      return _toAppUser(supabaseUser, googleUser: googleUser);
    } on BackendException {
      rethrow;
    } on AuthRetryableFetchException {
      throw const BackendException(
        'Could not reach AutoMail. Check your internet connection and try again.',
        network: true,
        debugDetail: 'supabase-auth-retryable',
      );
    } on TimeoutException {
      throw const BackendException(
        'Could not reach AutoMail. Check your internet connection and try again.',
        network: true,
        debugDetail: 'supabase-auth-timeout',
      );
    } on AuthException catch (error) {
      final int? code =
          error.statusCode == null ? null : int.tryParse(error.statusCode!);
      final bool network = code == null || code >= 500;
      throw BackendException(
        network
            ? 'Could not reach AutoMail. Check your internet connection and try again.'
            : 'Could not finish signing you in. Please try again.',
        network: network,
        debugDetail: 'supabase-auth-${code ?? error.code ?? 'unknown'}',
      );
    } catch (_) {
      throw const BackendException(
        'Could not finish signing you in. Please try again.',
        network: true,
        debugDetail: 'supabase-auth-unexpected',
      );
    }
  }

  @override
  Future<AppUser?> restoreSession() async {
    try {
      final Session? session = _client.auth.currentSession;
      final User? supabaseUser = session?.user;
      if (session == null || supabaseUser == null) return null;
      // A persisted session without a refresh token cannot be renewed.
      if ((session.refreshToken ?? '').trim().isEmpty) return null;
      return _toAppUser(supabaseUser);
    } catch (_) {
      return null;
    }
  }

  AppUser _toAppUser(User supabaseUser, {AppUser? googleUser}) {
    final Map<String, dynamic> metadata =
        supabaseUser.userMetadata ?? const <String, dynamic>{};
    final String? fullName =
        (metadata['full_name'] ?? metadata['name'])?.toString();
    final String? avatar =
        (metadata['avatar_url'] ?? metadata['picture'])?.toString();
    final String googleEmail = googleUser?.email ?? '';
    final String email = (supabaseUser.email ?? '').trim().isNotEmpty
        ? supabaseUser.email!.trim()
        : googleEmail;
    final String metadataName = (fullName ?? '').trim();
    final String googleName = (googleUser?.displayName ?? '').trim();
    final String avatarUrl = (avatar ?? '').trim();
    final String photoUrl =
        avatarUrl.isNotEmpty ? avatarUrl : (googleUser?.photoUrl ?? '');
    return AppUser(
      id: supabaseUser.id,
      email: email,
      displayName: metadataName.isNotEmpty
          ? metadataName
          : googleName.isNotEmpty
              ? googleName
              : email.isNotEmpty
                  ? email.split('@').first
                  : 'AutoMail user',
      photoUrl: photoUrl.isEmpty ? null : photoUrl,
      authenticationProvider: 'google',
      isAuthenticated: true,
    );
  }

  @override
  Future<void> signOut() async {
    try {
      await _client.auth.signOut();
    } catch (_) {
      // Always clear the local session even if Google/GoTrue revocation could
      // not be reached. This guarantees the dashboard is no longer accessible.
      try {
        await _client.auth.signOut(scope: SignOutScope.local);
      } catch (_) {
        // Nothing else can be cleared client-side.
      }
    }
  }
}
