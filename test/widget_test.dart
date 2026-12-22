import 'dart:async';

import 'package:automated_mail_system/main.dart';
import 'package:automated_mail_system/models/auth_failure.dart';
import 'package:automated_mail_system/models/user_model.dart';
import 'package:automated_mail_system/providers/auth_provider.dart';
import 'package:material_ui/material_ui.dart';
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

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(AutomatedMailApp(authProvider: provider));
    await tester.pump();
  }

  Finder navDestination(String label) {
    return find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text(label),
    );
  }

  Future<void> tapSignOutButton(WidgetTester tester) async {
    final Finder button = find.byKey(const Key('sign_out_button'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  group('TEST 1: application startup without a connected account', () {
    testWidgets('shows the branded login screen and no dashboard', (WidgetTester tester) async {
      await pumpApp(tester);

      expect(provider.status, AuthStatus.unauthenticated);
      expect(find.text('Welcome to AutoMail'), findsOneWidget);
      expect(
        find.text('Simplify your email management with intelligent email automation.'),
        findsOneWidget,
      );
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byKey(const Key('open_account_button')), findsNothing);
    });

    testWidgets('shows the loading screen while the session is being restored', (WidgetTester tester) async {
      final Completer<AppUser?> restore = Completer<AppUser?>();
      service.onRestore = () => restore.future;

      await tester.pumpWidget(AutomatedMailApp(authProvider: provider));
      await tester.pump();

      expect(find.text('Checking your account…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      restore.complete(null);
      await tester.pumpAndSettle();

      expect(find.text('Welcome to AutoMail'), findsOneWidget);
    });
  });

  group('TEST 2 & 3: continue with Google', () {
    testWidgets('tapping the button shows the loading screen and then the dashboard', (WidgetTester tester) async {
      final Completer<AppUser> signIn = Completer<AppUser>();
      service.onAuthenticate = () => signIn.future;

      await pumpApp(tester);
      await tester.tap(find.text('Continue with Google'));
      await tester.pump();

      expect(service.authenticateCalls, 1);
      expect(find.text('Signing you in…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      signIn.complete(sampleUser);
      await tester.pumpAndSettle();

      expect(provider.status, AuthStatus.authenticated);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('AutoMail'), findsOneWidget);
      expect(find.text('Welcome to AutoMail'), findsNothing);
    });

    testWidgets('rapid repeated taps start only one authentication flow', (WidgetTester tester) async {
      final Completer<AppUser> signIn = Completer<AppUser>();
      service.onAuthenticate = () => signIn.future;

      await pumpApp(tester);
      await tester.tap(find.text('Continue with Google'));
      await tester.pump();

      // The login button is replaced by the loading screen while signing in.
      expect(find.text('Continue with Google'), findsNothing);
      expect(service.authenticateCalls, 1);

      signIn.complete(sampleUser);
      await tester.pumpAndSettle();
      expect(provider.status, AuthStatus.authenticated);
    });
  });

  group('TEST 4 & 5: authenticated state', () {
    testWidgets('restores a connected account straight to the dashboard', (WidgetTester tester) async {
      service.onRestore = () async => sampleUser;

      await pumpApp(tester);
      await tester.pumpAndSettle();

      expect(provider.status, AuthStatus.authenticated);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Welcome to AutoMail'), findsNothing);
      expect(find.byKey(const Key('open_account_button')), findsOneWidget);
      // Initials fallback for the profile avatar when no photo is available.
      expect(
        find.descendant(
          of: find.byKey(const Key('open_account_button')),
          matching: find.text('AS'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('profile screen shows the Google name, email and connection status', (WidgetTester tester) async {
      service.onRestore = () async => sampleUser;
      await pumpApp(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_account_button')));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.byKey(const Key('profile_name'))).data, 'Anita Sharma');
      expect(
        tester.widget<Text>(find.byKey(const Key('profile_email'))).data,
        'anita.sharma@example.com',
      );
      expect(find.text('Connected to Google'), findsOneWidget);
      expect(find.byKey(const Key('sign_out_button')), findsOneWidget);
    });

    testWidgets('preserves the existing five-tab dashboard navigation', (WidgetTester tester) async {
      service.onRestore = () async => sampleUser;
      await pumpApp(tester);
      await tester.pumpAndSettle();

      for (final String label in <String>['Home', 'Inbox', 'Compose', 'Schedule', 'More']) {
        expect(navDestination(label), findsOneWidget);
      }
      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Quick actions'), findsOneWidget);

      await tester.tap(navDestination('Inbox'));
      await tester.pumpAndSettle();
      expect(find.text('Search emails'), findsOneWidget);

      await tester.tap(navDestination('Compose'));
      await tester.pumpAndSettle();
      expect(find.text('New message'), findsOneWidget);
      expect(find.text('To'), findsOneWidget);
      expect(find.text('Subject'), findsOneWidget);

      await tester.tap(navDestination('Schedule'));
      await tester.pumpAndSettle();
      expect(find.text('No scheduled emails'), findsOneWidget);

      await tester.tap(navDestination('More'));
      await tester.pumpAndSettle();
      expect(find.text('More & settings'), findsOneWidget);
      expect(find.text('Anita Sharma · anita.sharma@example.com'), findsOneWidget);

      await tester.tap(navDestination('Home'));
      await tester.pumpAndSettle();
      expect(find.text('Overview'), findsOneWidget);
    });

    testWidgets('More > Account opens the account profile screen', (WidgetTester tester) async {
      service.onRestore = () async => sampleUser;
      await pumpApp(tester);
      await tester.pumpAndSettle();

      await tester.tap(navDestination('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();

      expect(find.text('Connected to Google'), findsOneWidget);
      expect(find.byKey(const Key('sign_out_button')), findsOneWidget);
    });
  });

  group('TEST 6: sign out', () {
    testWidgets('cancelling the confirmation dialog keeps the user signed in', (WidgetTester tester) async {
      service.onRestore = () async => sampleUser;
      await pumpApp(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_account_button')));
      await tester.pumpAndSettle();
      await tapSignOutButton(tester);

      expect(find.text('Sign out of AutoMail?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();

      expect(service.signOutCalls, 0);
      expect(provider.status, AuthStatus.authenticated);
      expect(find.text('Connected to Google'), findsOneWidget);
    });

    testWidgets('confirming sign out returns to the login screen and blocks authenticated screens', (WidgetTester tester) async {
      service.onRestore = () async => sampleUser;
      await pumpApp(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_account_button')));
      await tester.pumpAndSettle();
      await tapSignOutButton(tester);
      await tester.tap(find.byKey(const Key('confirm_sign_out_button')));
      await tester.pumpAndSettle();

      expect(service.signOutCalls, 1);
      expect(provider.status, AuthStatus.unauthenticated);
      expect(provider.user, isNull);
      expect(find.text('Welcome to AutoMail'), findsOneWidget);
      expect(find.text('Connected to Google'), findsNothing);
      expect(find.byType(NavigationBar), findsNothing);
      expect(find.byKey(const Key('open_account_button')), findsNothing);
    });

    testWidgets('sign-out failure stays on the profile screen with a friendly error', (WidgetTester tester) async {
      service.onRestore = () async => sampleUser;
      service.onSignOut = () async =>
          throw AuthFailure.fromKind(AuthErrorKind.network);
      await pumpApp(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('open_account_button')));
      await tester.pumpAndSettle();
      await tapSignOutButton(tester);
      await tester.tap(find.byKey(const Key('confirm_sign_out_button')));
      await tester.pumpAndSettle();

      expect(provider.status, AuthStatus.authenticated);
      expect(find.byKey(const Key('sign_out_error_box')), findsOneWidget);
      expect(find.text('Please check your internet connection.'), findsOneWidget);
      expect(find.byKey(const Key('sign_out_button')), findsOneWidget);
    });
  });

  group('TEST 7: cancelled authentication', () {
    testWidgets('cancellation keeps the app stable and shows the message on the login screen', (WidgetTester tester) async {
      service.onAuthenticate = () async =>
          throw AuthFailure.fromKind(AuthErrorKind.canceled);

      await pumpApp(tester);
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(provider.status, AuthStatus.unauthenticated);
      expect(find.text('Welcome to AutoMail'), findsOneWidget);
      expect(find.byKey(const Key('login_error_box')), findsOneWidget);
      expect(find.text('Google sign-in was cancelled.'), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      // The user can immediately try again.
      service.onAuthenticate = () async => sampleUser;
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(provider.status, AuthStatus.authenticated);
      expect(find.byType(NavigationBar), findsOneWidget);
    });
  });

  group('TEST 8: authentication errors', () {
    testWidgets('network failure shows a friendly error and Try again recovers', (WidgetTester tester) async {
      service.onAuthenticate = () async =>
          throw AuthFailure.fromKind(AuthErrorKind.network);

      await pumpApp(tester);
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(provider.status, AuthStatus.error);
      expect(find.text('Please check your internet connection.'), findsOneWidget);
      expect(find.byKey(const Key('auth_retry_button')), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);

      service.onAuthenticate = () async => sampleUser;
      await tester.tap(find.byKey(const Key('auth_retry_button')));
      await tester.pumpAndSettle();

      expect(provider.status, AuthStatus.authenticated);
      expect(find.byType(NavigationBar), findsOneWidget);
    });

    testWidgets('invalid OAuth configuration shows the configuration message', (WidgetTester tester) async {
      service.onRestore = () async =>
          throw AuthFailure.fromKind(AuthErrorKind.configuration);

      await pumpApp(tester);
      await tester.pumpAndSettle();

      expect(provider.status, AuthStatus.error);
      expect(find.text('Configuration problem'), findsOneWidget);
      expect(find.text('Google authentication configuration is invalid.'), findsOneWidget);
    });

    testWidgets('unsupported platform shows the platform message', (WidgetTester tester) async {
      service.platformSupported = false;

      await pumpApp(tester);
      await tester.pumpAndSettle();

      expect(provider.status, AuthStatus.error);
      expect(find.text('Platform not supported'), findsOneWidget);
      expect(find.text('Google sign-in is not available on this platform.'), findsOneWidget);
      expect(service.initializeCalls, 0);
    });

    testWidgets('internal exception details are never shown to the user', (WidgetTester tester) async {
      service.onAuthenticate = () async =>
          throw StateError('token=secret-token-value stack trace');

      await pumpApp(tester);
      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(find.text('Google sign-in failed. Please try again.'), findsOneWidget);
      expect(find.textContaining('secret-token-value'), findsNothing);
    });
  });
}
