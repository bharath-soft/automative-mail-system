import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/app_services.dart';
import 'app/router.dart';
import 'core/config/app_config.dart';
import 'core/theme/app_theme.dart';
import 'models/auth_failure.dart';
import 'models/user_model.dart';
import 'providers/app_providers.dart';
import 'providers/auth_provider.dart';
import 'screens/auth/auth_error_screen.dart';
import 'screens/auth/auth_loading_screen.dart';
import 'screens/auth/login_screen.dart';
import 'services/auth_session_backend.dart';
import 'services/google_auth_service.dart';
import 'services/push_messaging.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Register the FCM background handler before Firebase initializes. It is a
  // safe no-op when Firebase configuration is absent.
  try {
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  } catch (_) {
    // Non-Firebase builds continue with in-app notifications only.
  }

  // Initialize Supabase with the public project URL and publishable key. These
  // values are safe for client apps; Row Level Security protects every row.
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
  );

  final SupabaseClient client = Supabase.instance.client;
  final GoogleAuthService googleAuth = GoogleAuthService();
  final AuthProvider auth = AuthProvider(
    service: googleAuth,
    backend: SupabaseAuthBackend(client: client, googleAuth: googleAuth),
  );
  final AppServices services = AppServices.production(
    client: client,
    googleAuth: googleAuth,
  );

  runApp(AutomatedMailApp(authProvider: auth, services: services));
}

class AutomatedMailApp extends StatefulWidget {
  const AutomatedMailApp({
    super.key,
    this.authProvider,
    this.services,
  });

  /// Optional injected provider used by tests. When omitted, the app creates
  /// and owns the shared provider.
  final AuthProvider? authProvider;

  /// Dependency container for the authenticated application. Production passes
  /// the real Supabase/Gmail container; tests without services get the
  /// in-memory container.
  final AppServices? services;

  @override
  State<AutomatedMailApp> createState() => _AutomatedMailAppState();
}

class _AutomatedMailAppState extends State<AutomatedMailApp> {
  late final AuthProvider _auth;
  late final AppServices _services;
  late final bool _ownsAuthProvider;

  GoRouter? _router;
  String? _routerUserId;
  AuthStatus _lastStatus = AuthStatus.initializing;

  @override
  void initState() {
    super.initState();
    _ownsAuthProvider = widget.authProvider == null;
    _auth = widget.authProvider ?? AuthProvider();
    _services = widget.services ?? AppServices.inMemory();
    // Google authentication is initialized exactly once for the application.
    _auth.initialize();
  }

  @override
  void dispose() {
    _router?.dispose();
    if (_ownsAuthProvider) _auth.dispose();
    super.dispose();
  }

  GoRouter _routerFor(AppUser user) {
    final bool needsNewRouter = _router == null ||
        _routerUserId != user.id ||
        _lastStatus != AuthStatus.authenticated;
    if (needsNewRouter) {
      _router?.dispose();
      _routerUserId = user.id;
      _router = createAppRouter(auth: _auth, user: user);
    }
    return _router!;
  }

  @override
  Widget build(BuildContext context) {
    return ProviderScope(
      overrides: [
        appServicesProvider.overrideWithValue(_services),
      ],
      child: ListenableBuilder(
        listenable: _auth,
        builder: (BuildContext context, Widget? _) {
          final AuthStatus status = _auth.status;
          final AppUser? user = _auth.user;
          final String appKey = 'automail-${status.name}-${user?.id ?? ''}';

          if (status == AuthStatus.authenticated && user != null) {
            final GoRouter router = _routerFor(user);
            _lastStatus = AuthStatus.authenticated;
            return MaterialApp.router(
              // Resetting the app whenever the auth state changes guarantees
              // that authenticated screens cannot stay visible after sign-out.
              key: ValueKey<String>(appKey),
              debugShowCheckedModeBanner: false,
              title: 'AutoMail',
              theme: AppTheme.light(),
              routerConfig: router,
            );
          }

          _lastStatus = status;
          final Widget home = switch (status) {
            AuthStatus.initializing => const AuthLoadingScreen(
                message: 'Checking your account…',
              ),
            AuthStatus.authenticating => const AuthLoadingScreen(
                message: 'Signing you in…',
              ),
            AuthStatus.unauthenticated => LoginScreen(provider: _auth),
            AuthStatus.error => AuthErrorScreen(
                failure:
                    _auth.failure ?? AuthFailure.fromKind(AuthErrorKind.unknown),
                onRetry: _auth.retry,
              ),
            AuthStatus.authenticated => const AuthLoadingScreen(
                message: 'Checking your account…',
              ),
          };

          return MaterialApp(
            key: ValueKey<String>(appKey),
            debugShowCheckedModeBanner: false,
            title: 'AutoMail',
            theme: AppTheme.light(),
            home: home,
          );
        },
      ),
    );
  }
}
