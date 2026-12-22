import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';

/// Background FCM handler. Registered from `main()` so terminated/background
/// messages can be delivered by the OS. It avoids logging message contents.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (_) {
    // Firebase project configuration may not be bundled in this build.
  }
}

/// Abstraction over Firebase Cloud Messaging so the app compiles and runs
/// gracefully when Firebase credentials are not configured and so widget tests
/// can inject a no-op implementation.
abstract class PushMessaging {
  Stream<String> get tokenRefresh;
  Stream<String> get openedRoutes;
  Stream<void> get foregroundMessages;

  /// Requests permission, reads the current FCM token and starts listeners.
  /// Returns `null` when Firebase is not configured or permission is denied.
  Future<String?> initialize();

  /// Re-requests permission (for example from the Settings switch) and returns
  /// the current FCM token, or `null` when push messaging is unavailable.
  Future<String?> requestToken();

  Future<void> dispose();

  static String platformName() {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.iOS:
        return 'ios';
      case TargetPlatform.macOS:
        return 'macos';
      case TargetPlatform.windows:
        return 'windows';
      case TargetPlatform.linux:
        return 'linux';
      case TargetPlatform.fuchsia:
        return 'android';
    }
  }

  /// Extracts a safe in-app route from a push payload.
  static String? routeFromData(Map<String, dynamic> data) {
    final String raw = (data['route'] ?? '').toString().trim();
    if (raw.isEmpty) return null;
    if (!raw.startsWith('/')) return null;
    // Only allow navigation inside known AutoMail routes.
    const List<String> allowedPrefixes = <String>[
      '/message/',
      '/more/',
      '/schedule',
      '/inbox',
      '/compose',
      '/home',
      '/notifications',
    ];
    if (!allowedPrefixes.any(raw.startsWith)) return null;
    return raw;
  }
}

/// No-op implementation for tests and demo mode.
class NoopPushMessaging implements PushMessaging {
  final StreamController<String> _tokens =
      StreamController<String>.broadcast();
  final StreamController<String> _routes =
      StreamController<String>.broadcast();
  final StreamController<void> _foreground = StreamController<void>.broadcast();

  @override
  Stream<String> get tokenRefresh => _tokens.stream;

  @override
  Stream<String> get openedRoutes => _routes.stream;

  @override
  Stream<void> get foregroundMessages => _foreground.stream;

  @override
  Future<String?> initialize() async => null;

  @override
  Future<String?> requestToken() async => null;

  @override
  Future<void> dispose() async {
    await _tokens.close();
    await _routes.close();
    await _foreground.close();
  }
}

/// Optional Firebase web configuration supplied at build time, for example:
/// `--dart-define=FIREBASE_WEB_API_KEY=... --dart-define=FIREBASE_WEB_APP_ID=...`.
/// Native builds read `google-services.json` (Android) or
/// `GoogleService-Info.plist` (Apple) instead.
const String _firebaseWebApiKey = String.fromEnvironment('FIREBASE_WEB_API_KEY');
const String _firebaseWebAppId = String.fromEnvironment('FIREBASE_WEB_APP_ID');
const String _firebaseWebMessagingSenderId =
    String.fromEnvironment('FIREBASE_WEB_MESSAGING_SENDER_ID');
const String _firebaseWebProjectId =
    String.fromEnvironment('FIREBASE_WEB_PROJECT_ID');
const String _firebaseWebAuthDomain =
    String.fromEnvironment('FIREBASE_WEB_AUTH_DOMAIN');
const String _firebaseWebStorageBucket =
    String.fromEnvironment('FIREBASE_WEB_STORAGE_BUCKET');
const String _firebaseWebMeasurementId =
    String.fromEnvironment('FIREBASE_WEB_MEASUREMENT_ID');
const String _firebaseWebVapidKey =
    String.fromEnvironment('FIREBASE_WEB_VAPID_KEY');

FirebaseOptions? _firebaseOptionsFromDefines() {
  if (!kIsWeb) return null;
  if (_firebaseWebApiKey.isEmpty ||
      _firebaseWebAppId.isEmpty ||
      _firebaseWebMessagingSenderId.isEmpty ||
      _firebaseWebProjectId.isEmpty) {
    return null;
  }
  return FirebaseOptions(
    apiKey: _firebaseWebApiKey,
    appId: _firebaseWebAppId,
    messagingSenderId: _firebaseWebMessagingSenderId,
    projectId: _firebaseWebProjectId,
    authDomain: _firebaseWebAuthDomain.isEmpty ? null : _firebaseWebAuthDomain,
    storageBucket:
        _firebaseWebStorageBucket.isEmpty ? null : _firebaseWebStorageBucket,
    measurementId:
        _firebaseWebMeasurementId.isEmpty ? null : _firebaseWebMeasurementId,
  );
}

/// Firebase Cloud Messaging implementation.
///
/// Firebase is only initialized when native/web Firebase configuration is
/// present (google-services.json on Android, the `FIREBASE_WEB_*` dart-defines
/// on web). If configuration is missing or initialization fails, [initialize]
/// returns `null` and in-app notifications keep working.
class FirebasePushMessaging implements PushMessaging {
  final StreamController<String> _tokens =
      StreamController<String>.broadcast();
  final StreamController<String> _routes =
      StreamController<String>.broadcast();
  final StreamController<void> _foreground = StreamController<void>.broadcast();

  StreamSubscription<String>? _tokenSub;
  StreamSubscription<RemoteMessage>? _messageSub;
  StreamSubscription<RemoteMessage>? _openedSub;
  bool _initialized = false;
  bool _disposed = false;

  @override
  Stream<String> get tokenRefresh => _tokens.stream;

  @override
  Stream<String> get openedRoutes => _routes.stream;

  @override
  Stream<void> get foregroundMessages => _foreground.stream;

  @override
  Future<String?> initialize() async {
    if (_initialized) return null;
    _initialized = true;
    try {
      if (Firebase.apps.isEmpty) {
        // Native builds use google-services.json / GoogleService-Info.plist
        // through the default Firebase app options. Web builds use the
        // optional FIREBASE_WEB_* dart-defines when supplied.
        final FirebaseOptions? options = _firebaseOptionsFromDefines();
        if (!kIsWeb || options != null) {
          await Firebase.initializeApp(options: options);
        } else {
          return null;
        }
      }
      final FirebaseMessaging messaging = FirebaseMessaging.instance;
      await messaging.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
      // ignore: deprecated_member_use
      _tokenSub = messaging.onTokenRefresh.listen((String token) {
        final String clean = token.trim();
        if (clean.isNotEmpty && !_tokens.isClosed) _tokens.add(clean);
      });
      _messageSub = FirebaseMessaging.onMessage.listen((RemoteMessage message) {
        if (!_foreground.isClosed) _foreground.add(null);
      });
      _openedSub =
          FirebaseMessaging.onMessageOpenedApp.listen((RemoteMessage message) {
        final String? route = PushMessaging.routeFromData(message.data);
        if (route != null && !_routes.isClosed) _routes.add(route);
      });
      final RemoteMessage? initial = await messaging.getInitialMessage();
      if (initial != null) {
        final String? route = PushMessaging.routeFromData(initial.data);
        if (route != null && !_routes.isClosed) _routes.add(route);
      }
      return await requestToken();
    } catch (_) {
      // Firebase configuration is optional for the in-app experience.
      return null;
    }
  }

  @override
  Future<String?> requestToken() async {
    if (!_initialized) return initialize();
    try {
      final FirebaseMessaging messaging = FirebaseMessaging.instance;
      final NotificationSettings settings = await messaging.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (settings.authorizationStatus == AuthorizationStatus.denied) {
        return null;
      }
      // Standard FCM registration token consumed by the backend's FCM v1
      // `messages:send` endpoint. The newer FID registration API targets a
      // different delivery mode, so the token API is kept intentionally.
      // ignore: deprecated_member_use
      final String? token = kIsWeb && _firebaseWebVapidKey.isNotEmpty
          // ignore: deprecated_member_use
          ? await messaging.getToken(vapidKey: _firebaseWebVapidKey)
          // ignore: deprecated_member_use
          : await messaging.getToken();
      final String clean = (token ?? '').trim();
      return clean.isEmpty ? null : clean;
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _tokenSub?.cancel();
    await _messageSub?.cancel();
    await _openedSub?.cancel();
    await _tokens.close();
    await _routes.close();
    await _foreground.close();
  }
}
