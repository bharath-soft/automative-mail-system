import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/activity_models.dart';
import 'supabase_repository_utils.dart';

// -----------------------------------------------------------------------------
// Activity log
// -----------------------------------------------------------------------------

abstract class ActivityRepository {
  Future<List<ActivityLogEntry>> fetchRecent({int limit = 20});
  Future<void> log({
    required String action,
    String? entityType,
    String? entityId,
    required String description,
    Map<String, dynamic> metadata = const <String, dynamic>{},
  });
}

class SupabaseActivityRepository implements ActivityRepository {
  SupabaseActivityRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<ActivityLogEntry>> fetchRecent({int limit = 20}) async {
    try {
      final String userId = requireUserId(_client);
      final List<dynamic> rows = await _client
          .from('email_activity_logs')
          .select('*')
          .eq('user_id', userId)
          .order('created_at', ascending: false)
          .limit(limit);
      return rows
          .whereType<Map>()
          .map((Map row) =>
              ActivityLogEntry.fromMap(Map<String, dynamic>.from(row)))
          .toList(growable: false);
    } catch (error) {
      throw mapBackendError(error, action: 'load recent activity');
    }
  }

  @override
  Future<void> log({
    required String action,
    String? entityType,
    String? entityId,
    required String description,
    Map<String, dynamic> metadata = const <String, dynamic>{},
  }) async {
    try {
      final String userId = requireUserId(_client);
      await _client.from('email_activity_logs').insert(<String, dynamic>{
        'user_id': userId,
        'action': action,
        'entity_type': entityType,
        'entity_id': entityId,
        'description': description,
        'metadata': metadata,
      });
    } catch (error) {
      throw mapBackendError(error, action: 'record activity');
    }
  }
}

class InMemoryActivityRepository implements ActivityRepository {
  final List<ActivityLogEntry> _items = <ActivityLogEntry>[];
  int _sequence = 0;

  @override
  Future<List<ActivityLogEntry>> fetchRecent({int limit = 20}) async {
    final List<ActivityLogEntry> sorted = List<ActivityLogEntry>.of(_items)
      ..sort((ActivityLogEntry a, ActivityLogEntry b) =>
          b.createdAt.compareTo(a.createdAt));
    return sorted.take(limit).toList(growable: false);
  }

  @override
  Future<void> log({
    required String action,
    String? entityType,
    String? entityId,
    required String description,
    Map<String, dynamic> metadata = const <String, dynamic>{},
  }) async {
    _items.add(
      ActivityLogEntry(
        id: 'activity-${++_sequence}',
        action: action,
        entityType: entityType,
        entityId: entityId,
        description: description,
        createdAt: DateTime.now(),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Connected accounts
// -----------------------------------------------------------------------------

abstract class ConnectedAccountRepository {
  Future<List<ConnectedAccount>> fetchAll();
  Future<ConnectedAccount> recordConnected({
    required String providerAccountId,
    required String email,
    required List<String> scopes,
  });
  Future<void> recordDisconnected(String providerAccountId);
}

class SupabaseConnectedAccountRepository implements ConnectedAccountRepository {
  SupabaseConnectedAccountRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<ConnectedAccount>> fetchAll() async {
    try {
      final String userId = requireUserId(_client);
      final List<dynamic> rows = await _client
          .from('connected_accounts')
          .select('*')
          .eq('user_id', userId)
          .order('connected_at', ascending: false);
      return rows
          .whereType<Map>()
          .map((Map row) =>
              ConnectedAccount.fromMap(Map<String, dynamic>.from(row)))
          .toList(growable: false);
    } catch (error) {
      throw mapBackendError(error, action: 'load connected accounts');
    }
  }

  @override
  Future<ConnectedAccount> recordConnected({
    required String providerAccountId,
    required String email,
    required List<String> scopes,
  }) async {
    try {
      final String userId = requireUserId(_client);
      final DateTime now = DateTime.now().toUtc();
      final Map<String, dynamic> row = await _client
          .from('connected_accounts')
          .upsert(
            <String, dynamic>{
              'user_id': userId,
              'provider': 'gmail',
              'provider_account_id': providerAccountId,
              'email': email,
              'scopes': scopes,
              'status': 'connected',
              'connected_at': now.toIso8601String(),
              'last_synced_at': now.toIso8601String(),
              'disconnected_at': null,
            },
            onConflict: 'user_id,provider,provider_account_id',
          )
          .select()
          .single();
      return ConnectedAccount.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'save the connected account');
    }
  }

  @override
  Future<void> recordDisconnected(String providerAccountId) async {
    try {
      final String userId = requireUserId(_client);
      await _client
          .from('connected_accounts')
          .update(<String, dynamic>{
            'status': 'disconnected',
            'disconnected_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('user_id', userId)
          .eq('provider', 'gmail')
          .eq('provider_account_id', providerAccountId);
    } catch (error) {
      throw mapBackendError(error, action: 'disconnect this account');
    }
  }
}

class InMemoryConnectedAccountRepository implements ConnectedAccountRepository {
  final List<ConnectedAccount> _items = <ConnectedAccount>[];
  int _sequence = 0;

  @override
  Future<List<ConnectedAccount>> fetchAll() async =>
      List<ConnectedAccount>.unmodifiable(_items);

  @override
  Future<ConnectedAccount> recordConnected({
    required String providerAccountId,
    required String email,
    required List<String> scopes,
  }) async {
    final DateTime now = DateTime.now();
    final ConnectedAccount account = ConnectedAccount(
      id: 'account-${++_sequence}',
      provider: 'gmail',
      providerAccountId: providerAccountId,
      email: email,
      scopes: scopes,
      status: 'connected',
      lastSyncedAt: now,
      connectedAt: now,
    );
    _items.removeWhere(
      (ConnectedAccount a) => a.providerAccountId == providerAccountId,
    );
    _items.add(account);
    return account;
  }

  @override
  Future<void> recordDisconnected(String providerAccountId) async {
    final int index = _items.indexWhere(
      (ConnectedAccount a) => a.providerAccountId == providerAccountId,
    );
    if (index == -1) return;
    final ConnectedAccount current = _items[index];
    _items[index] = ConnectedAccount(
      id: current.id,
      provider: current.provider,
      providerAccountId: current.providerAccountId,
      email: current.email,
      scopes: current.scopes,
      status: 'disconnected',
      lastSyncedAt: current.lastSyncedAt,
      connectedAt: current.connectedAt,
    );
  }
}

// -----------------------------------------------------------------------------
// Notification preferences
// -----------------------------------------------------------------------------

abstract class NotificationPreferencesRepository {
  Future<NotificationPreferences> fetch();
  Future<NotificationPreferences> save(NotificationPreferences preferences);
}

class SupabaseNotificationPreferencesRepository
    implements NotificationPreferencesRepository {
  SupabaseNotificationPreferencesRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<NotificationPreferences> fetch() async {
    try {
      final String userId = requireUserId(_client);
      final Map<String, dynamic>? row = await _client
          .from('notification_preferences')
          .select('*')
          .eq('user_id', userId)
          .maybeSingle();
      if (row != null) return NotificationPreferences.fromMap(row);
      final Map<String, dynamic> inserted = await _client
          .from('notification_preferences')
          .insert(<String, dynamic>{'user_id': userId})
          .select()
          .single();
      return NotificationPreferences.fromMap(inserted);
    } catch (error) {
      throw mapBackendError(error, action: 'load notification preferences');
    }
  }

  @override
  Future<NotificationPreferences> save(
    NotificationPreferences preferences,
  ) async {
    try {
      final String userId = requireUserId(_client);
      final Map<String, dynamic> row = await _client
          .from('notification_preferences')
          .upsert(
            <String, dynamic>{
              'user_id': userId,
              'new_email': preferences.newEmail,
              'scheduled_email': preferences.scheduledEmail,
              'automation_activity': preferences.automationActivity,
              'push_enabled': preferences.pushEnabled,
              'quiet_hours_start': preferences.quietHoursStart,
              'quiet_hours_end': preferences.quietHoursEnd,
              'utc_offset_minutes': preferences.utcOffsetMinutes,
            },
            onConflict: 'user_id',
          )
          .select()
          .single();
      return NotificationPreferences.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'save notification preferences');
    }
  }
}

class InMemoryNotificationPreferencesRepository
    implements NotificationPreferencesRepository {
  NotificationPreferences _preferences = const NotificationPreferences(
    userId: 'local-user',
    newEmail: true,
    scheduledEmail: true,
    automationActivity: true,
    pushEnabled: false,
  );

  @override
  Future<NotificationPreferences> fetch() async => _preferences;

  @override
  Future<NotificationPreferences> save(
    NotificationPreferences preferences,
  ) async {
    _preferences = preferences;
    return _preferences;
  }
}
