import 'dart:async';

import 'package:automated_mail_system/core/errors/app_exception.dart';
import 'package:automated_mail_system/models/user_model.dart';
import 'package:automated_mail_system/providers/auth_provider.dart';
import 'package:automated_mail_system/services/auth_session_backend.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_google_auth_service.dart';

const AppUser _persistedUser = AppUser(
  id: 'supabase-restored-1',
  displayName: 'Restored User',
  email: 'restored@example.com',
  photoUrl: 'https://example.com/avatar.png',
  authenticationProvider: 'google',
  isAuthenticated: true,
);

class _FakeAuthSessionBackend implements AuthSessionBackend {
  AppUser? restoredUser;
  Object? restoreError;
  Completer<AppUser?>? restoreCompleter;
  AppUser? exchangeResult;
  AppUser? exchangedFor;
  bool throwOnExchange = false;
  int restoreCalls = 0;
  int exchangeCalls = 0;
  int signOutCalls = 0;

  @override
  Future<AppUser> exchangeGoogleIdToken(AppUser googleUser) async {
    exchangeCalls++;
    exchangedFor = googleUser;
    if (throwOnExchange) {
      throw const BackendException('Backend rejected the identity token.');
    }
    return exchangeResult ??
        AppUser(
          id: 'supabase-${googleUser.id}',
          displayName: googleUser.displayName,
          email: googleUser.email,
          photoUrl: googleUser.photoUrl,
          authenticationProvider: 'google',
          isAuthenticated: true,
        );
  }

  @override
  Future<AppUser?> restoreSession() async {
    restoreCalls++;
    final Completer<AppUser?>? completer = restoreCompleter;
    if (completer != null) return completer.future;
    if (restoreError != null) throw restoreError!;
    return restoredUser;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }
}

void main() {
  late FakeGoogleAuthService service;
  late _FakeAuthSessionBackend backend;
  late AuthProvider provider;

  setUp(() {
    service = FakeGoogleAuthService();
    backend = _FakeAuthSessionBackend();
    provider = AuthProvider(service: service, backend: backend);
  });

  tearDown(() async {
    provider.dispose();
    await service.close();
  });

  test('restores a persisted Supabase session when Google has no account',
      () async {
    backend.restoredUser = _persistedUser;

    await provider.initialize();

    expect(provider.status, AuthStatus.authenticated);
    expect(provider.user?.id, _persistedUser.id);
    expect(provider.user?.displayName, _persistedUser.displayName);
    expect(provider.user?.email, _persistedUser.email);
    expect(provider.failure, isNull);
    expect(service.restoreCalls, 1);
    expect(backend.restoreCalls, 1);
    expect(backend.exchangeCalls, 0);
  });

  test('prefers a fresh Google session and syncs it with Supabase', () async {
    service.onRestore = () async => sampleUser;
    backend.restoredUser = _persistedUser;

    await provider.initialize();

    expect(provider.status, AuthStatus.authenticated);
    expect(provider.user?.id, 'supabase-${sampleUser.id}');
    expect(backend.exchangedFor?.email, sampleUser.email);
    expect(backend.exchangeCalls, 1);
    expect(backend.restoreCalls, 0);
  });

  test('falls back to signed out when the backend session cannot be read',
      () async {
    backend.restoreError = StateError('corrupt storage');

    await provider.initialize();

    expect(provider.status, AuthStatus.unauthenticated);
    expect(provider.user, isNull);
    expect(provider.failure, isNull);
    expect(backend.restoreCalls, 1);
  });

  test('sign out also ends the persisted backend session', () async {
    backend.restoredUser = _persistedUser;
    await provider.initialize();
    expect(provider.status, AuthStatus.authenticated);

    await provider.signOut();

    expect(provider.status, AuthStatus.unauthenticated);
    expect(backend.signOutCalls, 1);
    expect(service.signOutCalls, 1);
  });

  test('a late backend restore does not override a Google sign-in event',
      () async {
    backend.restoreCompleter = Completer<AppUser?>();
    final Future<void> initialization = provider.initialize();
    await Future<void>.delayed(Duration.zero);
    expect(backend.restoreCalls, 1);
    expect(provider.status, AuthStatus.initializing);

    service.emitSignIn(sampleUser);
    await Future<void>.delayed(Duration.zero);
    expect(provider.status, AuthStatus.authenticated);
    expect(provider.user?.id, 'supabase-${sampleUser.id}');

    backend.restoreCompleter!.complete(_persistedUser);
    await initialization;

    expect(provider.status, AuthStatus.authenticated);
    expect(provider.user?.id, 'supabase-${sampleUser.id}');
    expect(provider.user?.id, isNot(_persistedUser.id));
  });
}
