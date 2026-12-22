import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/errors/app_exception.dart';
import '../models/auth_failure.dart';
import '../models/user_model.dart';
import '../services/auth_session_backend.dart';
import '../services/google_auth_service.dart';

/// High-level authentication states used to choose the screen shown by the app.
enum AuthStatus {
  initializing,
  unauthenticated,
  authenticating,
  authenticated,
  error,
}

enum _AuthStage { initialize, signIn }

/// Application-wide authentication state.
///
/// Uses [ChangeNotifier] so no additional state-management package is needed.
/// All Google-specific work is delegated to [GoogleAuthService].
class AuthProvider extends ChangeNotifier {
  AuthProvider({
    GoogleAuthService? service,
    AuthSessionBackend? backend,
  })  : _service = service ?? GoogleAuthService(),
        _backend = backend;

  final GoogleAuthService _service;

  /// Optional Supabase bridge. When omitted (unit/widget tests) Google profile
  /// authentication is used directly without initializing a backend.
  final AuthSessionBackend? _backend;

  StreamSubscription<AppUser>? _signInSubscription;
  StreamSubscription<void>? _signOutSubscription;
  StreamSubscription<AuthFailure>? _errorSubscription;

  Future<void>? _initialization;
  bool _disposed = false;
  bool _serviceInitialized = false;
  bool _signingOut = false;
  bool _supportsButtonAuth = false;
  bool _usesWebButton = false;

  AuthStatus _status = AuthStatus.initializing;
  AppUser? _user;
  AuthFailure? _failure;
  AuthFailure? _signOutFailure;
  _AuthStage _stage = _AuthStage.initialize;

  AuthStatus get status => _status;

  /// The connected Google user, or `null` when not authenticated.
  AppUser? get user => _user;

  /// The most recent failure. For [AuthStatus.unauthenticated] this only holds
  /// non-fatal messages such as a cancelled sign-in attempt.
  AuthFailure? get failure => _failure;

  /// Failure from the most recent sign-out attempt, cleared on the next one.
  AuthFailure? get signOutFailure => _signOutFailure;

  /// True while a sign-out request is in progress.
  bool get isSigningOut => _signingOut;

  /// Whether the platform allows starting sign-in from the app's own button.
  bool get supportsButtonAuth => _supportsButtonAuth;

  /// Whether the SDK-rendered Google button must be used instead (web).
  bool get usesWebButton => _usesWebButton;

  /// Subscribes to SDK events, initializes Google authentication once and
  /// attempts to restore a previous session.
  Future<void> initialize() {
    return _initialization ??= _start();
  }

  Future<void> _start() async {
    _signInSubscription = _service.signInEvents.listen(_handleSignInEvent);
    _signOutSubscription =
        _service.signOutEvents.listen((_) => _handleSignOutEvent());
    _errorSubscription = _service.authErrors.listen(_handleStreamError);
    await _restoreSession();
  }

  Future<void> _restoreSession() async {
    _updateState(
      status: AuthStatus.initializing,
      user: null,
      failure: null,
      stage: _AuthStage.initialize,
    );

    if (!_service.isPlatformSupported) {
      _setFailure(
        AuthFailure.fromKind(AuthErrorKind.unsupportedPlatform),
        _AuthStage.initialize,
      );
      return;
    }

    try {
      // The underlying GoogleSignIn plugin may only be initialized once, so
      // retries of a failed restore must not initialize it again.
      if (!_serviceInitialized) {
        await _service.initialize();
        _serviceInitialized = true;
      }
      if (_disposed) return;

      _supportsButtonAuth = _service.supportsAuthenticate();
      _usesWebButton = kIsWeb && !_supportsButtonAuth;

      final AppUser? restored = await _service.restoreSession();
      if (_disposed) return;

      if (restored != null) {
        // Keep the "initializing" screen visible while Supabase verifies the
        // Google ID token, then switch to the app.
        final AppUser synced = await _syncWithBackend(restored);
        if (_disposed) return;
        if (_status != AuthStatus.initializing) return;
        _updateState(
          status: AuthStatus.authenticated,
          user: synced,
          failure: null,
        );
      } else {
        // Google has no cached account. A persisted Supabase session may still
        // be valid after a reload or app restart, so reuse it when present.
        final AppUser? backendRestored = await _restoreBackendSession();
        if (_disposed) return;
        if (backendRestored != null) {
          // A Google sign-in event may have arrived while restoring.
          if (_status != AuthStatus.initializing) return;
          _updateState(
            status: AuthStatus.authenticated,
            user: backendRestored,
            failure: null,
          );
          return;
        }
        if (_status == AuthStatus.initializing) {
          // No restorable session. On web, sign-in arrives later through
          // authentication events (One Tap or the rendered Google button).
          _updateState(
            status: AuthStatus.unauthenticated,
            user: null,
            failure: null,
          );
        }
      }
    } on AuthFailure catch (failure) {
      _handleRestoreFailure(failure);
    } catch (error) {
      _handleRestoreFailure(
        AuthFailure.fromKind(
          AuthErrorKind.unknown,
          debugDetail: error.runtimeType.toString(),
        ),
      );
    }
  }

  void _handleRestoreFailure(AuthFailure failure) {
    if (_disposed) return;
    if (failure.kind == AuthErrorKind.canceled) {
      // A cancelled silent restore simply means the user is not signed in.
      _updateState(
        status: AuthStatus.unauthenticated,
        user: null,
        failure: null,
      );
      return;
    }
    _setFailure(failure, _AuthStage.initialize);
  }

  /// Starts an interactive Google sign-in.
  ///
  /// Ignored while another attempt is in progress or the user is signed in, so
  /// repeated taps cannot open multiple sign-in flows.
  Future<void> signIn() async {
    if (_disposed || _signingOut) return;
    if (_status != AuthStatus.unauthenticated && _status != AuthStatus.error) {
      return;
    }

    _signOutFailure = null;
    _updateState(
      status: AuthStatus.authenticating,
      user: null,
      failure: null,
      stage: _AuthStage.signIn,
    );

    try {
      final AppUser googleUser = await _service.authenticate();
      if (_disposed) return;
      final AppUser user = await _syncWithBackend(googleUser);
      if (_disposed) return;
      _updateState(
        status: AuthStatus.authenticated,
        user: user,
        failure: null,
      );
    } on AuthFailure catch (failure) {
      if (_disposed) return;
      if (failure.kind == AuthErrorKind.canceled) {
        // Cancellation is not fatal: stay on the login screen and show the
        // message in its error area.
        _updateState(
          status: AuthStatus.unauthenticated,
          user: null,
          failure: failure,
          stage: _AuthStage.signIn,
        );
      } else {
        _setFailure(failure, _AuthStage.signIn);
      }
    } catch (error) {
      if (_disposed) return;
      _setFailure(
        AuthFailure.fromKind(
          AuthErrorKind.unknown,
          debugDetail: error.runtimeType.toString(),
        ),
        _AuthStage.signIn,
      );
    }
  }

  /// Retries the failed operation shown on the error screen.
  Future<void> retry() {
    if (_disposed || _status != AuthStatus.error) return Future<void>.value();
    if (_stage == _AuthStage.signIn) {
      // On web the SDK-rendered Google button starts sign-in, so returning to
      // the login screen is the only way to retry after a backend failure.
      if (kIsWeb && !_supportsButtonAuth) {
        _updateState(
          status: AuthStatus.unauthenticated,
          user: null,
          failure: null,
          stage: _AuthStage.signIn,
        );
        return Future<void>.value();
      }
      return signIn();
    }
    return _restoreSession();
  }

  /// Signs out the current Google account.
  ///
  /// On success the provider moves to [AuthStatus.unauthenticated], which
  /// removes access to the dashboard and profile screens.
  Future<void> signOut() async {
    if (_disposed || _signingOut || _status != AuthStatus.authenticated) return;

    _signingOut = true;
    _signOutFailure = null;
    _notify();

    try {
      await _service.signOut();
      if (_disposed) return;
      // End the Supabase session as well. The backend is best-effort so a
      // revoked Google session can never trap the user inside the app.
      await _backend?.signOut();
      if (_disposed) return;
      _signingOut = false;
      _updateState(
        status: AuthStatus.unauthenticated,
        user: null,
        failure: null,
      );
    } on AuthFailure catch (failure) {
      if (_disposed) return;
      _signingOut = false;
      if (failure.kind == AuthErrorKind.accountDisconnected) {
        // Account was already disconnected on Google's side.
        _updateState(
          status: AuthStatus.unauthenticated,
          user: null,
          failure: null,
        );
      } else {
        _signOutFailure = failure;
        _notify();
      }
    } catch (error) {
      if (_disposed) return;
      _signingOut = false;
      _signOutFailure = AuthFailure.fromKind(
        AuthErrorKind.unknown,
        debugDetail: error.runtimeType.toString(),
      );
      _notify();
    }
  }

  Future<void> _handleSignInEvent(AppUser user) async {
    if (_disposed || _signingOut) return;
    // Events emitted while signIn() is awaiting its own result are redundant.
    if (_status == AuthStatus.authenticating) return;
    if (_status == AuthStatus.authenticated && _user?.id == user.id) return;

    _signOutFailure = null;
    if (_backend == null) {
      _updateState(
        status: AuthStatus.authenticated,
        user: user,
        failure: null,
      );
      return;
    }

    // Web button / One Tap events arrive asynchronously from the SDK. Show the
    // signing-in state while Supabase verifies the Google ID token.
    _updateState(
      status: AuthStatus.authenticating,
      user: null,
      failure: null,
      stage: _AuthStage.signIn,
    );
    try {
      final AppUser synced = await _syncWithBackend(user);
      if (_disposed) return;
      _updateState(
        status: AuthStatus.authenticated,
        user: synced,
        failure: null,
      );
    } on AuthFailure catch (failure) {
      if (_disposed) return;
      _setFailure(failure, _AuthStage.signIn);
    } catch (error) {
      if (_disposed) return;
      _setFailure(
        AuthFailure.fromKind(
          AuthErrorKind.unknown,
          debugDetail: error.runtimeType.toString(),
        ),
        _AuthStage.signIn,
      );
    }
  }

  Future<AppUser?> _restoreBackendSession() async {
    final AuthSessionBackend? backend = _backend;
    if (backend == null) return null;
    try {
      return await backend.restoreSession();
    } catch (_) {
      // Treat an unreadable or expired local session as signed out.
      return null;
    }
  }

  /// Exchanges Google identity for an application session when a backend is
  /// configured. Errors are converted into user-safe [AuthFailure]s.
  Future<AppUser> _syncWithBackend(AppUser googleUser) async {
    if (_backend == null) return googleUser;
    try {
      return await _backend.exchangeGoogleIdToken(googleUser);
    } on BackendException catch (error) {
      throw AuthFailure(
        error.network ? AuthErrorKind.network : AuthErrorKind.unknown,
        error.message,
        debugDetail: error.debugDetail ?? 'backend-sync',
      );
    } catch (error) {
      throw AuthFailure.fromKind(
        AuthErrorKind.unknown,
        debugDetail: error.runtimeType.toString(),
      );
    }
  }

  void _handleSignOutEvent() {
    if (_disposed || _signingOut) return;
    if (_status == AuthStatus.authenticated) {
      // Session ended outside this app's own sign-out call (for example an
      // expired or revoked session reported by the SDK).
      _updateState(
        status: AuthStatus.unauthenticated,
        user: null,
        failure: null,
      );
    }
  }

  void _handleStreamError(AuthFailure failure) {
    if (_disposed || _signingOut) return;
    if (_status == AuthStatus.authenticating) return;

    if (_status == AuthStatus.authenticated) {
      // Asynchronous One Tap / session hints must not sign out an active user.
      return;
    }

    if (_status == AuthStatus.initializing) {
      if (failure.kind == AuthErrorKind.canceled) return;
      _setFailure(failure, _AuthStage.initialize);
      return;
    }

    if (failure.kind == AuthErrorKind.canceled) {
      if (_status == AuthStatus.unauthenticated &&
          _failure?.message == failure.message) {
        return;
      }
      _updateState(
        status: AuthStatus.unauthenticated,
        user: null,
        failure: failure,
        stage: _AuthStage.signIn,
      );
    } else {
      if (_status == AuthStatus.error && _failure?.kind == failure.kind) {
        return;
      }
      _setFailure(failure, _AuthStage.signIn);
    }
  }

  void _setFailure(AuthFailure failure, _AuthStage stage) {
    _updateState(
      status: AuthStatus.error,
      user: null,
      failure: failure,
      stage: stage,
    );
  }

  void _updateState({
    required AuthStatus status,
    required AppUser? user,
    required AuthFailure? failure,
    _AuthStage? stage,
  }) {
    if (_disposed) return;
    _status = status;
    _user = user;
    _failure = failure;
    if (stage != null) _stage = stage;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _signInSubscription?.cancel();
    _signOutSubscription?.cancel();
    _errorSubscription?.cancel();
    super.dispose();
  }
}
