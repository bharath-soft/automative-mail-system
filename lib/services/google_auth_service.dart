import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../core/config/app_config.dart';
import '../core/errors/app_exception.dart';
import '../models/auth_failure.dart';
import '../models/user_model.dart';

/// Centralized Google authentication service for AutoMail.
///
/// Google Sign-In (identity) and Gmail API authorization are deliberately
/// separate. Sign-in requests only the basic profile. Gmail access is requested
/// later through [requestGmailAccessToken] using the single least-privilege
/// `gmail.modify` scope. Access tokens are returned to the caller in memory and
/// are never logged, persisted, or stored in Supabase by this service.
class GoogleAuthService {
  GoogleAuthService._();

  static final GoogleAuthService _instance = GoogleAuthService._();

  /// Use the shared instance so the underlying [GoogleSignIn] singleton is
  /// initialized exactly once for the whole application.
  factory GoogleAuthService() => _instance;

  /// Public OAuth 2.0 Web client ID (not a secret).
  ///
  /// - Android: passed as `serverClientId` so the ID token audience is the
  ///   Web client.
  /// - Web: passed as `clientId` (the GIS web client).
  static const String webClientId = AppConfig.googleWebClientId;

  final GoogleSignIn _googleSignIn = GoogleSignIn.instance;

  Future<void>? _initFuture;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _pluginEvents;

  /// The Google account for the current authenticated session. Kept only in
  /// memory so [getIdToken] and Gmail authorization can target the right user.
  GoogleSignInAccount? _currentAccount;

  /// Raw per-session OIDC nonce generated before Google Sign-In is initialized.
  ///
  /// Google Identity Services receives the SHA-256 hash of this value (embedded
  /// in the ID token's `nonce` claim); Supabase Auth receives the raw value and
  /// verifies `sha256(rawNonce) == idToken.nonce` when exchanging the token.
  String? _authNonce;

  /// Raw nonce that must accompany the Google ID token when it is exchanged
  /// with the backend. Empty before [initialize] has generated one.
  String get authNonce => _authNonce ?? '';

  final StreamController<AppUser> _signInController =
      StreamController<AppUser>.broadcast();
  final StreamController<void> _signOutController =
      StreamController<void>.broadcast();
  final StreamController<AuthFailure> _errorController =
      StreamController<AuthFailure>.broadcast();

  /// Sign-in events not initiated by [authenticate] (for example the Google
  /// Identity Services button / One Tap on web).
  Stream<AppUser> get signInEvents => _signInController.stream;

  /// Sign-out events reported by the underlying SDK (for example session
  /// revocation on web).
  Stream<void> get signOutEvents => _signOutController.stream;

  /// Authentication errors reported asynchronously by the SDK.
  Stream<AuthFailure> get authErrors => _errorController.stream;

  /// Whether the Google Sign-In plugin supports the current platform.
  bool get isPlatformSupported {
    if (kIsWeb) return true;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
        return true;
      default:
        return false;
    }
  }

  /// Whether interactive sign-in can be started by the app's own button via
  /// [authenticate]. This is false on web, which requires the GIS-rendered
  /// button instead.
  bool supportsAuthenticate() {
    if (!isPlatformSupported) return false;
    try {
      return _googleSignIn.supportsAuthenticate();
    } catch (error) {
      _logFailure(_mapError(error));
      return false;
    }
  }

  /// Initializes Google authentication exactly once and starts forwarding SDK
  /// authentication events. Safe to call repeatedly; the same future is reused.
  Future<void> initialize() {
    return _initFuture ??= _performInitialize();
  }

  Future<void> _performInitialize() async {
    if (!isPlatformSupported) {
      final AuthFailure failure = AuthFailure.fromKind(
        AuthErrorKind.unsupportedPlatform,
        debugDetail: 'platform=${kIsWeb ? 'web' : defaultTargetPlatform.name}',
      );
      _logFailure(failure);
      throw failure;
    }

    try {
      // Generate the raw nonce once per app session and give Google the
      // SHA-256 hash. Supabase verifies the hash against the raw nonce sent
      // with the ID token exchange.
      final String rawNonce = _authNonce ??= _generateNonce();
      final String hashedNonce =
          sha256.convert(utf8.encode(rawNonce)).toString();

      if (kIsWeb) {
        // Web uses the Web OAuth client as the GIS client ID. The Android
        // serverClientId configuration is intentionally not applied here.
        await _googleSignIn.initialize(
          clientId: webClientId,
          nonce: hashedNonce,
        );
      } else if (defaultTargetPlatform == TargetPlatform.android) {
        // Android uses the Web OAuth client as serverClientId because no
        // google-services.json is bundled with the project.
        await _googleSignIn.initialize(
          serverClientId: webClientId,
          nonce: hashedNonce,
        );
      } else {
        // iOS / macOS: the iOS client is normally supplied through platform
        // configuration files; the Web client ID is used for token audience.
        await _googleSignIn.initialize(
          serverClientId: webClientId,
          nonce: hashedNonce,
        );
      }

      _pluginEvents ??= _googleSignIn.authenticationEvents.listen(
        _onPluginEvent,
        onError: _onPluginError,
      );
    } catch (error) {
      final AuthFailure failure = _mapError(error);
      _logFailure(failure);
      throw failure;
    }
  }

  /// Attempts to restore a previously authenticated account without user
  /// interaction.
  ///
  /// Returns `null` when no account is available. Platforms that deliver the
  /// result through [signInEvents] (web) return `null` immediately.
  Future<AppUser?> restoreSession() async {
    await initialize();
    try {
      final Future<GoogleSignInAccount?>? attempt =
          _googleSignIn.attemptLightweightAuthentication();
      if (attempt == null) return null;
      final GoogleSignInAccount? account = await attempt;
      return account == null ? null : _toAppUser(account);
    } catch (error) {
      final AuthFailure failure = _mapError(error);
      _logFailure(failure);
      throw failure;
    }
  }

  /// Starts the interactive Google account selection flow.
  ///
  /// Only authentication is requested: no Gmail read/send scopes are passed.
  /// On web this throws an unsupported failure because the SDK-rendered button
  /// must be used instead.
  Future<AppUser> authenticate() async {
    await initialize();
    if (!supportsAuthenticate()) {
      final AuthFailure failure = AuthFailure(
        AuthErrorKind.unsupportedPlatform,
        kIsWeb
            ? 'Google sign-in on the web must be started from the Google sign-in button.'
            : AuthFailure.messageFor(AuthErrorKind.unsupportedPlatform),
        debugDetail: 'authenticate-not-supported',
      );
      _logFailure(failure);
      throw failure;
    }
    try {
      final GoogleSignInAccount account = await _googleSignIn.authenticate();
      return _toAppUser(account);
    } catch (error) {
      final AuthFailure failure = _mapError(error);
      _logFailure(failure);
      throw failure;
    }
  }

  /// Signs the current user out from Google Sign-In.
  Future<void> signOut() async {
    await initialize();
    try {
      await _googleSignIn.signOut();
      _currentAccount = null;
    } catch (error) {
      final AuthFailure failure = _mapError(error);
      _logFailure(failure);
      throw failure;
    }
  }

  String _generateNonce() {
    final Random random = Random.secure();
    final List<int> bytes =
        List<int>.generate(32, (_) => random.nextInt(256), growable: false);
    return base64UrlEncode(bytes).replaceAll('=', '');
  }

  /// Returns the OpenID Connect ID token for the signed-in Google account.
  ///
  /// The token is held in memory and is meant to be exchanged immediately with
  /// Supabase Auth (`signInWithIdToken`). It is never logged or persisted here.
  Future<String?> getIdToken() async {
    return _currentAccount?.authentication.idToken;
  }

  /// Requests a server-side Gmail authorization code separately from sign-in.
  ///
  /// Uses Google Sign-In's client authorization client with the single
  /// `gmail.modify` scope and the authorization-code flow. The one-time code
  /// is returned in memory and must be exchanged immediately by the trusted
  /// backend, which stores the refresh token in Supabase Vault. It is never
  /// logged or persisted by this service.
  Future<String?> requestGmailServerAuthCode() async {
    await initialize();
    // Prefer the account's authorization client so Google can show the right
    // account hint. After a persisted-session restore there is no in-memory
    // Google account yet; the instance-level client then triggers Google's
    // combined authorization flow for the requested Gmail scope.
    final GoogleSignInAuthorizationClient client =
        _currentAccount?.authorizationClient ?? _googleSignIn.authorizationClient;

    try {
      final GoogleSignInServerAuthorization? authorization =
          await client.authorizeServer(
        AppConfig.gmailScopes,
      );
      final String? code = authorization?.serverAuthCode;
      if (code == null || code.isEmpty) {
        throw const GmailAuthException(
          'Gmail access was not granted. Please try again.',
          canceled: true,
          debugDetail: 'gmail-empty-server-code',
        );
      }
      return code;
    } on GmailAuthException {
      rethrow;
    } catch (error) {
      final GmailAuthException failure = _mapGmailError(error);
      if (kDebugMode) {
        debugPrint(
          '[GoogleAuthService] gmail-server-authorization ${failure.debugDetail ?? ''}',
        );
      }
      throw failure;
    }
  }

  /// Requests Gmail API access separately from sign-in.
  ///
  /// Uses Google Sign-In's client authorization client with the single
  /// `gmail.modify` scope. When [prompt] is true the user may be asked to
  /// consent; when false only an already-cached authorization is returned and
  /// `null` is returned otherwise. The access token is returned in memory and
  /// must never be stored in plaintext storage or database tables.
  Future<String?> requestGmailAccessToken({bool prompt = true}) async {
    await initialize();
    // As with [requestGmailServerAuthCode], fall back to the instance-level
    // authorization client when a persisted session has no in-memory Google
    // account, so Google can prompt the user for Gmail access.
    final GoogleSignInAuthorizationClient client =
        _currentAccount?.authorizationClient ?? _googleSignIn.authorizationClient;

    try {
      final GoogleSignInClientAuthorization? authorization = prompt
          ? await client.authorizeScopes(AppConfig.gmailScopes)
          : await client.authorizationForScopes(AppConfig.gmailScopes);
      if (authorization == null || authorization.accessToken.isEmpty) {
        if (!prompt) return null;
        throw const GmailAuthException(
          'Gmail access was not granted. Please try again.',
          canceled: true,
          debugDetail: 'gmail-empty-authorization',
        );
      }
      return authorization.accessToken;
    } on GmailAuthException {
      rethrow;
    } catch (error) {
      final GmailAuthException failure = _mapGmailError(error);
      if (kDebugMode) {
        debugPrint(
          '[GoogleAuthService] gmail-authorization ${failure.debugDetail ?? ''}',
        );
      }
      throw failure;
    }
  }

  GmailAuthException _mapGmailError(Object error) {
    if (error is GmailAuthException) return error;
    if (error is GoogleSignInException) {
      final String detail = 'GoogleSignInException(${error.code.name})';
      switch (error.code) {
        case GoogleSignInExceptionCode.canceled:
          return GmailAuthException(
            'Gmail access was cancelled.',
            canceled: true,
            debugDetail: detail,
          );
        case GoogleSignInExceptionCode.interrupted:
          return GmailAuthException(
            'Gmail authorization was interrupted. Please try again.',
            canceled: true,
            debugDetail: detail,
          );
        case GoogleSignInExceptionCode.clientConfigurationError:
        case GoogleSignInExceptionCode.providerConfigurationError:
          return GmailAuthException(
            'Gmail authorization is not configured correctly.',
            configuration: true,
            debugDetail: detail,
          );
        case GoogleSignInExceptionCode.userMismatch:
          return GmailAuthException(
            'The selected Google account does not match your sign-in. Please sign in again.',
            debugDetail: detail,
          );
        case GoogleSignInExceptionCode.uiUnavailable:
          return GmailAuthException(
            'Gmail authorization could not be opened. Please try again.',
            debugDetail: detail,
          );
        default:
          if (_looksLikeNetworkProblem(error.description ?? '')) {
            return GmailAuthException(
              'Could not reach Google. Check your internet connection and try again.',
              debugDetail: detail,
            );
          }
          return GmailAuthException(
            'Could not connect Gmail. Please try again.',
            debugDetail: detail,
          );
      }
    }
    if (error is TimeoutException) {
      return const GmailAuthException(
        'Could not reach Google. Check your internet connection and try again.',
        debugDetail: 'TimeoutException',
      );
    }
    if (error is UnsupportedError) {
      return const GmailAuthException(
        'Gmail connection is not supported on this platform.',
        configuration: true,
        debugDetail: 'UnsupportedError',
      );
    }
    if (error is PlatformException) {
      final String detail = 'PlatformException(${error.code})';
      if (_looksLikeNetworkProblem(error.code) ||
          _looksLikeNetworkProblem(error.message ?? '')) {
        return GmailAuthException(
          'Could not reach Google. Check your internet connection and try again.',
          debugDetail: detail,
        );
      }
      return GmailAuthException(
        'Could not connect Gmail. Please try again.',
        debugDetail: detail,
      );
    }
    final String type = error.runtimeType.toString();
    if (_looksLikeNetworkProblem(error.toString())) {
      return GmailAuthException(
        'Could not reach Google. Check your internet connection and try again.',
        debugDetail: type,
      );
    }
    return GmailAuthException(
      'Could not connect Gmail. Please try again.',
      debugDetail: type,
    );
  }

  void _onPluginEvent(GoogleSignInAuthenticationEvent event) {
    switch (event) {
      case GoogleSignInAuthenticationEventSignIn(
          :final GoogleSignInAccount user
        ):
        _currentAccount = user;
        _signInController.add(_toAppUser(user));
      case GoogleSignInAuthenticationEventSignOut():
        _currentAccount = null;
        _signOutController.add(null);
    }
  }

  void _onPluginError(Object error, StackTrace stackTrace) {
    final AuthFailure failure = _mapError(error);
    _logFailure(failure);
    _errorController.add(failure);
  }

  AppUser _toAppUser(GoogleSignInAccount account) {
    _currentAccount = account;
    return AppUser(
      id: account.id,
      displayName: account.displayName,
      email: account.email,
      photoUrl: account.photoUrl,
      authenticationProvider: 'google',
      isAuthenticated: true,
    );
  }

  AuthFailure _mapError(Object error) {
    if (error is AuthFailure) return error;

    if (error is GoogleSignInException) {
      final String debugDetail = 'GoogleSignInException(${error.code.name})';
      switch (error.code) {
        case GoogleSignInExceptionCode.canceled:
          return AuthFailure.fromKind(
            AuthErrorKind.canceled,
            debugDetail: debugDetail,
          );
        case GoogleSignInExceptionCode.interrupted:
          return AuthFailure(
            AuthErrorKind.canceled,
            'Google sign-in was interrupted. Please try again.',
            debugDetail: debugDetail,
          );
        case GoogleSignInExceptionCode.clientConfigurationError:
        case GoogleSignInExceptionCode.providerConfigurationError:
          return AuthFailure.fromKind(
            AuthErrorKind.configuration,
            debugDetail: debugDetail,
          );
        case GoogleSignInExceptionCode.userMismatch:
          return AuthFailure.fromKind(
            AuthErrorKind.accountDisconnected,
            debugDetail: debugDetail,
          );
        case GoogleSignInExceptionCode.uiUnavailable:
          return const AuthFailure(
            AuthErrorKind.unknown,
            'Google sign-in could not be started. Please try again.',
            debugDetail: 'GoogleSignInException(uiUnavailable)',
          );
        default:
          // The plugin has no dedicated network error code, so use a
          // best-effort classification from the SDK description.
          if (_looksLikeNetworkProblem(error.description ?? '')) {
            return AuthFailure.fromKind(
              AuthErrorKind.network,
              debugDetail: debugDetail,
            );
          }
          return AuthFailure.fromKind(
            AuthErrorKind.unknown,
            debugDetail: debugDetail,
          );
      }
    }

    if (error is UnsupportedError) {
      return AuthFailure.fromKind(
        AuthErrorKind.unsupportedPlatform,
        debugDetail: 'UnsupportedError',
      );
    }
    if (error is TimeoutException) {
      return AuthFailure.fromKind(
        AuthErrorKind.network,
        debugDetail: 'TimeoutException',
      );
    }
    if (error is PlatformException) {
      final String debugDetail = 'PlatformException(${error.code})';
      if (_looksLikeNetworkProblem(error.code) ||
          _looksLikeNetworkProblem(error.message ?? '')) {
        return AuthFailure.fromKind(
          AuthErrorKind.network,
          debugDetail: debugDetail,
        );
      }
      return AuthFailure.fromKind(
        AuthErrorKind.unknown,
        debugDetail: debugDetail,
      );
    }
    if (error is StateError) {
      return AuthFailure.fromKind(
        AuthErrorKind.configuration,
        debugDetail: 'StateError',
      );
    }
    final String type = error.runtimeType.toString();
    if (_looksLikeNetworkProblem(error.toString())) {
      return AuthFailure.fromKind(
        AuthErrorKind.network,
        debugDetail: type,
      );
    }
    return AuthFailure.fromKind(AuthErrorKind.unknown, debugDetail: type);
  }

  bool _looksLikeNetworkProblem(String text) {
    if (text.isEmpty) return false;
    final String lower = text.toLowerCase();
    const List<String> markers = <String>[
      'network',
      'offline',
      'no internet',
      'internet connection',
      'connection',
      'timeout',
      'timed out',
      'socket',
      'host lookup',
      'failed to connect',
      'unreachable',
    ];
    return markers.any(lower.contains);
  }

  void _logFailure(AuthFailure failure) {
    if (!kDebugMode) return;
    final String? detail = failure.debugDetail;
    // Only non-sensitive metadata is logged. Tokens, authorization codes and
    // profile information are never read or printed by this service.
    debugPrint(
      '[GoogleAuthService] ${failure.kind.name}'
      '${detail == null ? '' : ' ($detail)'}',
    );
  }
}
