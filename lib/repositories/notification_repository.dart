import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/notification_models.dart';
import 'supabase_repository_utils.dart';

/// Backend-owned notification records and FCM device token registration.
///
/// Clients may only read their own notifications and flip `is_read`; inserts
/// and deletes are reserved for the server role and blocked by RLS/triggers.
/// Device tokens are registered through security-definer RPCs scoped to
/// `auth.uid()`.
abstract class NotificationRepository {
  Future<List<AppNotification>> fetchRecent({int limit = 50});
  Future<void> markRead(String id);
  Future<void> markAllRead();
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
    String? deviceLabel,
    String? appVersion,
  });
  Future<void> unregisterDeviceToken(String token);
}

class SupabaseNotificationRepository implements NotificationRepository {
  SupabaseNotificationRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<AppNotification>> fetchRecent({int limit = 50}) async {
    try {
      final String userId = requireUserId(_client);
      final List<dynamic> rows = await _client
          .from('notifications')
          .select('*')
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(limit);
      return rows
          .whereType<Map>()
          .map((Map row) =>
              AppNotification.fromMap(Map<String, dynamic>.from(row)))
          .toList(growable: false);
    } catch (error) {
      throw mapBackendError(error, action: 'load notifications');
    }
  }

  @override
  Future<void> markRead(String id) async {
    try {
      final String userId = requireUserId(_client);
      await _client
          .from('notifications')
          .update(<String, dynamic>{'is_read': true})
          .eq('id', id)
          .eq('user_id', userId);
    } catch (error) {
      throw mapBackendError(error, action: 'update this notification');
    }
  }

  @override
  Future<void> markAllRead() async {
    try {
      final String userId = requireUserId(_client);
      await _client
          .from('notifications')
          .update(<String, dynamic>{'is_read': true})
          .eq('user_id', userId)
          .eq('is_read', false);
    } catch (error) {
      throw mapBackendError(error, action: 'update notifications');
    }
  }

  @override
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
    String? deviceLabel,
    String? appVersion,
  }) async {
    try {
      requireUserId(_client);
      await _client.rpc<dynamic>(
        'register_device_token',
        params: <String, dynamic>{
          'p_token': token,
          'p_platform': platform,
          'p_device_label': deviceLabel,
          'p_app_version': appVersion,
        },
      );
    } catch (error) {
      throw mapBackendError(error, action: 'register this device');
    }
  }

  @override
  Future<void> unregisterDeviceToken(String token) async {
    try {
      requireUserId(_client);
      await _client.rpc<dynamic>(
        'unregister_device_token',
        params: <String, dynamic>{'p_token': token},
      );
    } catch (error) {
      throw mapBackendError(error, action: 'unregister this device');
    }
  }
}

class InMemoryNotificationRepository implements NotificationRepository {
  final List<AppNotification> _items = <AppNotification>[];
  final Map<String, String> _deviceTokens = <String, String>{};
  int _sequence = 0;

  InMemoryNotificationRepository() {
    final DateTime now = DateTime.now();
    _items.add(
      AppNotification(
        id: 'notification-${++_sequence}',
        userId: 'local-user',
        title: 'Welcome to AutoMail',
        body:
            'Connect Gmail, schedule emails and let automation rules organise your inbox.',
        type: 'system',
        isRead: false,
        actionRoute: '/more/settings',
        createdAt: now,
      ),
    );
  }

  @override
  Future<List<AppNotification>> fetchRecent({int limit = 50}) async {
    final List<AppNotification> sorted = List<AppNotification>.of(_items)
      ..sort((AppNotification a, AppNotification b) =>
          b.createdAt.compareTo(a.createdAt));
    return sorted.take(limit).toList(growable: false);
  }

  @override
  Future<void> markRead(String id) async {
    final int index =
        _items.indexWhere((AppNotification item) => item.id == id);
    if (index == -1) return;
    final AppNotification current = _items[index];
    if (current.isRead) return;
    _items[index] = AppNotification(
      id: current.id,
      userId: current.userId,
      title: current.title,
      body: current.body,
      type: current.type,
      isRead: true,
      actionRoute: current.actionRoute,
      metadata: current.metadata,
      createdAt: current.createdAt,
      readAt: DateTime.now(),
    );
  }

  @override
  Future<void> markAllRead() async {
    for (int i = 0; i < _items.length; i++) {
      final AppNotification current = _items[i];
      if (current.isRead) continue;
      _items[i] = AppNotification(
        id: current.id,
        userId: current.userId,
        title: current.title,
        body: current.body,
        type: current.type,
        isRead: true,
        actionRoute: current.actionRoute,
        metadata: current.metadata,
        createdAt: current.createdAt,
        readAt: DateTime.now(),
      );
    }
  }

  @override
  Future<void> registerDeviceToken({
    required String token,
    required String platform,
    String? deviceLabel,
    String? appVersion,
  }) async {
    final String clean = token.trim();
    if (clean.isEmpty) return;
    _deviceTokens[clean] = platform;
  }

  @override
  Future<void> unregisterDeviceToken(String token) async {
    _deviceTokens.remove(token.trim());
  }

  /// Visible to tests to assert token registration without exposing tokens
  /// through logs.
  int get registeredDeviceCount => _deviceTokens.length;

  /// Test helper: inserts a notification as the backend engine would.
  void addNotification(AppNotification notification) {
    _items.insert(0, notification);
  }
}
