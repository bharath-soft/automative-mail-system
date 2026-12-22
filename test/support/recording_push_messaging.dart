import 'dart:async';

import 'package:automated_mail_system/services/push_messaging.dart';

/// Deterministic [PushMessaging] test double that records calls and lets tests
/// emit token refreshes, foreground messages and notification taps.
class RecordingPushMessaging implements PushMessaging {
  final StreamController<String> _tokens =
      StreamController<String>.broadcast();
  final StreamController<String> _routes = StreamController<String>.broadcast();
  final StreamController<void> _foreground =
      StreamController<void>.broadcast();

  String? initialToken;
  String? requestedToken;

  int initializeCalls = 0;
  int requestTokenCalls = 0;
  int disposeCalls = 0;

  @override
  Stream<String> get tokenRefresh => _tokens.stream;

  @override
  Stream<String> get openedRoutes => _routes.stream;

  @override
  Stream<void> get foregroundMessages => _foreground.stream;

  @override
  Future<String?> initialize() async {
    initializeCalls++;
    return initialToken;
  }

  @override
  Future<String?> requestToken() async {
    requestTokenCalls++;
    return requestedToken ?? initialToken;
  }

  void emitTokenRefresh(String token) {
    if (!_tokens.isClosed) _tokens.add(token);
  }

  void emitOpenedRoute(String route) {
    if (!_routes.isClosed) _routes.add(route);
  }

  void emitForegroundMessage() {
    if (!_foreground.isClosed) _foreground.add(null);
  }

  @override
  Future<void> dispose() async {
    disposeCalls++;
    await _tokens.close();
    await _routes.close();
    await _foreground.close();
  }
}
