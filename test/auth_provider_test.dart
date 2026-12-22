import 'dart:async';

import 'package:automated_mail_system/models/auth_failure.dart';
import 'package:automated_mail_system/models/user_model.dart';
import 'package:automated_mail_system/providers/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_google_auth_service.dart';

void main() {
  late FakeGoogleAuthService service;
  late AuthProvider provider;

  setUp(() {
    service = FakeGoogleAuthService();
    provider = AuthProvider(service: service);
  });

  tearDown(() async {
    provider.dispose();
    await service.close();
  });

  group('AppUser', () {
    test('uses Google profile fields when present', () {
      const AppUser user = AppUser(
        id: 'id-1',
        displayName: 'Anita Sharma',
        email: 'anita@example.com',
        photoUrl: 'https://example.com/photo.jpg',
      );
      expect(user.effectiveName, 'Anita Sharma');
      expect(user.initials, 'AS');
      expect(user.authenticationProvider, 'google');
      expect(user.isAuthenticated, isTrue);
    });

    test('falls back to the email local part when display name is missing', () {
      const AppUser user = AppUser(
        id: 'id-2',
        displayName: '   ',
        email: 'rahul.k@example.com',
      );
      expect(user.effectiveName, 'rahul.k');
      expect(user.initials, 'R');
    });
  });

  group('initialize and restore', () {
    test('initializes once and shows unauthenticated when no account exists', () async {
      final List<AuthStatus> seen = <AuthStatus>[];
      provider.addListener(() => seen.add(provider.status));

      await provider.initialize();
      expect(provider.status, AuthStatus.unauthenticated);
      expect(provider.user, isNull);
      expect(provider.failure, isNull);
      expect(service.initializeCalls, 1);
      expect(service.restoreCalls, 1);
      expect(seen, <AuthStatus>[AuthStatus.initializing, AuthStatus.unauthenticated]);
    });

    test('repeated initialize() calls reuse the first initialization', () async {
      await provider.initialize();
      await provider.initialize();
      expect(service.initializeCalls, 1);
      expect(service.restoreCalls, 1);
    });

    test('restores an existing account into the authenticated state', () async {
      service.onRestore = () async => sampleUser;

      await provider.initialize();

      expect(provider.status, AuthStatus.authenticated);
      expect(provider.user?.id, sampleUser.id);
      expect(provider.user?.email, sampleUser.email);
      expect(provider.user?.displayName, sampleUser.displayName);
      expect(provider.failure, isNull);
    });

    test('unsupported platform produces a friendly error without initializing the plugin', () async {
      service.platformSupported = false;

      await provider.initialize();

      expect(provider.status, AuthStatus.error);
      expect(provider.failure?.kind, AuthErrorKind.unsupportedPlatform);
      expect(provider.failure?.message, 'Google sign-in is not available on this platform.');
      expect(service.initializeCalls, 0);
      expect(service.restoreCalls, 0);
    });

    test('initialization failure is mapped to the configuration error state', () async {
      service.onInitialize = () async =>
          throw AuthFailure.fromKind(AuthErrorKind.configuration);

      await provider.initialize();

      expect(provider.status, AuthStatus.error);
      expect(provider.failure?.kind, AuthErrorKind.configuration);
      expect(provider.failure?.message, 'Google authentication configuration is invalid.');
    });

    test('network failure during restore shows the network error state', () async {
      service.onRestore = () async => throw AuthFailure.fromKind(AuthErrorKind.network);

      await provider.initialize();

      expect(provider.status, AuthStatus.error);
      expect(provider.failure?.kind, AuthErrorKind.network);
      expect(provider.failure?.message, 'Please check your internet connection.');
    });

    test('cancelled silent restore is treated as signed out, not an error', () async {
      service.onRestore = () async => throw AuthFailure.fromKind(AuthErrorKind.canceled);

      await provider.initialize();

      expect(provider.status, AuthStatus.unauthenticated);
      expect(provider.failure, isNull);
    });

    test('unexpected errors never expose raw exception text', () async {
      service.onRestore = () async => throw StateError('internal secret detail');

      await provider.initialize();

      expect(provider.status, AuthStatus.error);
      expect(provider.failure?.kind, AuthErrorKind.unknown);
      expect(provider.failure?.message, 'Google sign-in failed. Please try again.');
      expect(provider.failure?.message.contains('secret'), isFalse);
    });
  });

  group('signIn', () {
    test('moves through authenticating to authenticated with the mapped user', () async {
      await provider.initialize();
      final List<AuthStatus> seen = <AuthStatus>[];
      provider.addListener(() => seen.add(provider.status));
      final Completer<AppUser> completer = Completer<AppUser>();
      service.onAuthenticate = () => completer.future;

      final Future<void> pending = provider.signIn();
      expect(provider.status, AuthStatus.authenticating);
      expect(provider.user, isNull);

      completer.complete(sampleUser);
      await pending;

      expect(provider.status, AuthStatus.authenticated);
      expect(provider.user?.email, sampleUser.email);
      expect(service.authenticateCalls, 1);
      expect(seen, <AuthStatus>[AuthStatus.authenticating, AuthStatus.authenticated]);
    });

    test('ignores duplicate taps while a sign-in is already in progress', () async {
      await provider.initialize();
      final Completer<AppUser> completer = Completer<AppUser>();
      service.onAuthenticate = () => completer.future;

      final Future<void> first = provider.signIn();
      final Future<void> second = provider.signIn();
      final Future<void> third = provider.signIn();
      expect(service.authenticateCalls, 1);

      completer.complete(sampleUser);
      await Future.wait(<Future<void>>[first, second, third]);

      expect(service.authenticateCalls, 1);
      expect(provider.status, AuthStatus.authenticated);
    });

    test('does nothing when already authenticated', () async {
      service.onRestore = () async => sampleUser;
      await provider.initialize();

      await provider.signIn();

      expect(service.authenticateCalls, 0);
      expect(provider.status, AuthStatus.authenticated);
    });

    test('cancellation stays on the login screen with a clear message', () async {
      await provider.initialize();
      service.onAuthenticate = () async =>
          throw AuthFailure.fromKind(AuthErrorKind.canceled);

      await provider.signIn();

      expect(provider.status, AuthStatus.unauthenticated);
      expect(provider.user, isNull);
      expect(provider.failure?.kind, AuthErrorKind.canceled);
      expect(provider.failure?.message, 'Google sign-in was cancelled.');
    });

    test('a later successful attempt clears a previous cancellation message', () async {
      await provider.initialize();
      service.onAuthenticate = () async =>
          throw AuthFailure.fromKind(AuthErrorKind.canceled);
      await provider.signIn();
      expect(provider.failure, isNotNull);

      service.onAuthenticate = () async => sampleUser;
      await provider.signIn();

      expect(provider.status, AuthStatus.authenticated);
      expect(provider.failure, isNull);
    });

    test('configuration, network and generic failures map to the error state', () async {
      await provider.initialize();
      final Map<AuthErrorKind, String> expected = <AuthErrorKind, String>{
        AuthErrorKind.configuration: 'Google authentication configuration is invalid.',
        AuthErrorKind.network: 'Please check your internet connection.',
        AuthErrorKind.unknown: 'Google sign-in failed. Please try again.',
        AuthErrorKind.accountDisconnected:
            'Your Google account was disconnected. Please sign in again.',
      };

      for (final MapEntry<AuthErrorKind, String> entry in expected.entries) {
        provider.dispose();
        service = FakeGoogleAuthService();
        provider = AuthProvider(service: service);
        await provider.initialize();
        service.onAuthenticate = () async => throw AuthFailure.fromKind(entry.key);

        await provider.signIn();

        expect(provider.status, AuthStatus.error, reason: entry.key.name);
        expect(provider.failure?.kind, entry.key, reason: entry.key.name);
        expect(provider.failure?.message, entry.value, reason: entry.key.name);
        expect(provider.user, isNull);
      }
    });
  });

  group('stream events (web button / SDK events)', () {
    test('a sign-in event authenticates the user', () async {
      await provider.initialize();

      service.emitSignIn(sampleUser);
      await pumpEventQueue();

      expect(provider.status, AuthStatus.authenticated);
      expect(provider.user?.id, sampleUser.id);
    });

    test('sign-in events are ignored while signIn() is awaiting its own result', () async {
      await provider.initialize();
      final Completer<AppUser> completer = Completer<AppUser>();
      service.onAuthenticate = () => completer.future;

      final Future<void> pending = provider.signIn();
      service.emitSignIn(sampleUser);
      await pumpEventQueue();
      expect(provider.status, AuthStatus.authenticating);

      const AppUser second = AppUser(
        id: 'google-user-456',
        displayName: 'Rahul Kumar',
        email: 'rahul@example.com',
      );
      completer.complete(second);
      await pending;

      expect(provider.status, AuthStatus.authenticated);
      expect(provider.user?.id, 'google-user-456');
    });

    test('duplicate sign-in events for the same user are harmless', () async {
      service.onRestore = () async => sampleUser;
      await provider.initialize();
      int notifications = 0;
      provider.addListener(() => notifications++);

      service.emitSignIn(sampleUser);
      await pumpEventQueue();

      expect(notifications, 0);
      expect(provider.status, AuthStatus.authenticated);
    });

    test('a cancelled event while signed out shows the inline message', () async {
      await provider.initialize();

      service.emitError(AuthFailure.fromKind(AuthErrorKind.canceled));
      await pumpEventQueue();

      expect(provider.status, AuthStatus.unauthenticated);
      expect(provider.failure?.message, 'Google sign-in was cancelled.');
    });

    test('a non-cancelled event error shows the error state', () async {
      await provider.initialize();

      service.emitError(AuthFailure.fromKind(AuthErrorKind.network));
      await pumpEventQueue();

      expect(provider.status, AuthStatus.error);
      expect(provider.failure?.message, 'Please check your internet connection.');
    });

    test('event errors while authenticated do not sign the user out', () async {
      service.onRestore = () async => sampleUser;
      await provider.initialize();

      service.emitError(AuthFailure.fromKind(AuthErrorKind.unknown));
      await pumpEventQueue();

      expect(provider.status, AuthStatus.authenticated);
      expect(provider.user?.id, sampleUser.id);
    });

    test('cancelled events during initialization are ignored', () async {
      final Completer<AppUser?> restore = Completer<AppUser?>();
      service.onRestore = () => restore.future;

      final Future<void> init = provider.initialize();
      await pumpEventQueue();
      service.emitError(AuthFailure.fromKind(AuthErrorKind.canceled));
      await pumpEventQueue();
      expect(provider.status, AuthStatus.initializing);
      expect(provider.failure, isNull);

      restore.complete(null);
      await init;
      expect(provider.status, AuthStatus.unauthenticated);
      expect(provider.failure, isNull);
    });

    test('a sign-out event signs out an authenticated user', () async {
      service.onRestore = () async => sampleUser;
      await provider.initialize();

      service.emitSignOut();
      await pumpEventQueue();

      expect(provider.status, AuthStatus.unauthenticated);
      expect(provider.user, isNull);
    });
  });

  group('signOut', () {
    test('clears the session after a successful sign-out', () async {
      service.onRestore = () async => sampleUser;
      await provider.initialize();

      await provider.signOut();

      expect(service.signOutCalls, 1);
      expect(provider.status, AuthStatus.unauthenticated);
      expect(provider.user, isNull);
      expect(provider.isSigningOut, isFalse);
      expect(provider.signOutFailure, isNull);
    });

    test('ignores duplicate sign-out requests while one is in progress', () async {
      service.onRestore = () async => sampleUser;
      await provider.initialize();
      final Completer<void> completer = Completer<void>();
      service.onSignOut = () => completer.future;

      final Future<void> first = provider.signOut();
      final Future<void> second = provider.signOut();
      expect(provider.isSigningOut, isTrue);
      expect(service.signOutCalls, 1);

      completer.complete();
      await Future.wait(<Future<void>>[first, second]);
      expect(provider.status, AuthStatus.unauthenticated);
    });

    test('keeps the user signed in when sign-out fails and exposes the failure', () async {
      service.onRestore = () async => sampleUser;
      await provider.initialize();
      service.onSignOut = () async =>
          throw AuthFailure.fromKind(AuthErrorKind.network);

      await provider.signOut();

      expect(provider.status, AuthStatus.authenticated);
      expect(provider.user?.id, sampleUser.id);
      expect(provider.isSigningOut, isFalse);
      expect(provider.signOutFailure?.kind, AuthErrorKind.network);
      expect(provider.signOutFailure?.message, 'Please check your internet connection.');
    });

    test('an already disconnected account is treated as signed out', () async {
      service.onRestore = () async => sampleUser;
      await provider.initialize();
      service.onSignOut = () async =>
          throw AuthFailure.fromKind(AuthErrorKind.accountDisconnected);

      await provider.signOut();

      expect(provider.status, AuthStatus.unauthenticated);
      expect(provider.user, isNull);
    });

    test('does nothing when not authenticated', () async {
      await provider.initialize();

      await provider.signOut();

      expect(service.signOutCalls, 0);
      expect(provider.status, AuthStatus.unauthenticated);
    });
  });

  group('retry', () {
    test('re-attempts sign-in after a sign-in failure', () async {
      await provider.initialize();
      service.onAuthenticate = () async =>
          throw AuthFailure.fromKind(AuthErrorKind.network);
      await provider.signIn();
      expect(provider.status, AuthStatus.error);

      service.onAuthenticate = () async => sampleUser;
      await provider.retry();

      expect(provider.status, AuthStatus.authenticated);
      expect(service.authenticateCalls, 2);
    });

    test('re-runs session restore after an initialization failure without re-initializing the plugin', () async {
      service.onRestore = () async =>
          throw AuthFailure.fromKind(AuthErrorKind.network);
      await provider.initialize();
      expect(provider.status, AuthStatus.error);
      expect(service.initializeCalls, 1);

      service.onRestore = () async => sampleUser;
      await provider.retry();

      expect(provider.status, AuthStatus.authenticated);
      expect(service.initializeCalls, 1);
      expect(service.restoreCalls, 2);
    });

    test('is a no-op unless the provider is in the error state', () async {
      await provider.initialize();

      await provider.retry();

      expect(provider.status, AuthStatus.unauthenticated);
      expect(service.restoreCalls, 1);
      expect(service.authenticateCalls, 0);
    });
  });
}
