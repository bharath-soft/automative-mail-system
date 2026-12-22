import 'dart:async';

import 'package:automated_mail_system/models/auth_failure.dart';
import 'package:automated_mail_system/models/user_model.dart';
import 'package:automated_mail_system/services/google_auth_service.dart';

const AppUser sampleUser = AppUser(
  id: 'google-user-123',
  displayName: 'Anita Sharma',
  email: 'anita.sharma@example.com',
  photoUrl: null,
  authenticationProvider: 'google',
  isAuthenticated: true,
);

/// In-memory test double for [GoogleAuthService].
///
/// The real service talks to the platform Google Sign-In plugin, which is not
/// available in unit/widget tests. Overriding the public surface lets tests
/// drive every authentication state deterministically.
class FakeGoogleAuthService implements GoogleAuthService {
  bool platformSupported = true;
  bool canAuthenticate = true;

  Future<void> Function()? onInitialize;
  Future<AppUser?> Function()? onRestore;
  Future<AppUser> Function()? onAuthenticate;
  Future<void> Function()? onSignOut;
  Future<String?> Function({bool prompt})? onRequestGmailAccessToken;
  Future<String?> Function()? onRequestGmailServerAuthCode;

  String? idToken = 'fake-google-id-token';
  String? gmailAccessToken = 'fake-gmail-access-token';
  String? gmailServerAuthCode = 'fake-gmail-server-auth-code';

  @override
  String authNonce = 'fake-raw-nonce';

  int initializeCalls = 0;
  int restoreCalls = 0;
  int authenticateCalls = 0;
  int signOutCalls = 0;
  int gmailTokenCalls = 0;
  int gmailServerAuthCodeCalls = 0;
  bool lastGmailPrompt = true;

  final StreamController<AppUser> _signInController =
      StreamController<AppUser>.broadcast();
  final StreamController<void> _signOutController =
      StreamController<void>.broadcast();
  final StreamController<AuthFailure> _errorController =
      StreamController<AuthFailure>.broadcast();

  @override
  Stream<AppUser> get signInEvents => _signInController.stream;

  @override
  Stream<void> get signOutEvents => _signOutController.stream;

  @override
  Stream<AuthFailure> get authErrors => _errorController.stream;

  @override
  bool get isPlatformSupported => platformSupported;

  @override
  bool supportsAuthenticate() => canAuthenticate;

  @override
  Future<void> initialize() async {
    initializeCalls++;
    if (onInitialize != null) await onInitialize!();
  }

  @override
  Future<AppUser?> restoreSession() async {
    restoreCalls++;
    return onRestore == null ? null : onRestore!();
  }

  @override
  Future<AppUser> authenticate() async {
    authenticateCalls++;
    if (onAuthenticate == null) {
      throw StateError('FakeGoogleAuthService.onAuthenticate is not configured');
    }
    return onAuthenticate!();
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    if (onSignOut != null) await onSignOut!();
  }

  @override
  Future<String?> getIdToken() async => idToken;

  @override
  Future<String?> requestGmailAccessToken({bool prompt = true}) async {
    gmailTokenCalls++;
    lastGmailPrompt = prompt;
    if (onRequestGmailAccessToken != null) {
      return onRequestGmailAccessToken!(prompt: prompt);
    }
    return gmailAccessToken;
  }

  @override
  Future<String?> requestGmailServerAuthCode() async {
    gmailServerAuthCodeCalls++;
    if (onRequestGmailServerAuthCode != null) {
      return onRequestGmailServerAuthCode!();
    }
    return gmailServerAuthCode;
  }

  void emitSignIn(AppUser user) => _signInController.add(user);

  void emitSignOut() => _signOutController.add(null);

  void emitError(AuthFailure failure) => _errorController.add(failure);

  Future<void> close() async {
    await _signInController.close();
    await _signOutController.close();
    await _errorController.close();
  }
}
