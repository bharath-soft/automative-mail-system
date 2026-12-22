import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/reminder_model.dart';
import 'supabase_repository_utils.dart';

abstract class ReminderRepository {
  Future<List<Reminder>> fetchAll();
  Future<Reminder> create({required String title, DateTime? dueAt});
  Future<Reminder> setCompleted(String id, bool completed);
  Future<void> delete(String id);
}

class SupabaseReminderRepository implements ReminderRepository {
  SupabaseReminderRepository(this._client);

  final SupabaseClient _client;

  @override
  Future<List<Reminder>> fetchAll() async {
    try {
      final String userId = requireUserId(_client);
      final List<dynamic> rows = await _client
          .from('reminders')
          .select('*')
          .eq('user_id', userId)
          .order('is_completed', ascending: true)
          .order('created_at', ascending: false);
      return rows
          .whereType<Map>()
          .map((Map row) => Reminder.fromMap(Map<String, dynamic>.from(row)))
          .toList(growable: false);
    } catch (error) {
      throw mapBackendError(error, action: 'load reminders');
    }
  }

  @override
  Future<Reminder> create({required String title, DateTime? dueAt}) async {
    try {
      final String userId = requireUserId(_client);
      final Map<String, dynamic> row = await _client
          .from('reminders')
          .insert(<String, dynamic>{
            'user_id': userId,
            'title': title,
            'due_at': dueAt?.toUtc().toIso8601String(),
          })
          .select()
          .single();
      return Reminder.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'add this reminder');
    }
  }

  @override
  Future<Reminder> setCompleted(String id, bool completed) async {
    try {
      final String userId = requireUserId(_client);
      final Map<String, dynamic> row = await _client
          .from('reminders')
          .update(<String, dynamic>{
            'is_completed': completed,
            'completed_at':
                completed ? DateTime.now().toUtc().toIso8601String() : null,
          })
          .eq('id', id)
          .eq('user_id', userId)
          .select()
          .single();
      return Reminder.fromMap(row);
    } catch (error) {
      throw mapBackendError(error, action: 'update this reminder');
    }
  }

  @override
  Future<void> delete(String id) async {
    try {
      final String userId = requireUserId(_client);
      await _client
          .from('reminders')
          .delete()
          .eq('id', id)
          .eq('user_id', userId);
    } catch (error) {
      throw mapBackendError(error, action: 'delete this reminder');
    }
  }
}

class InMemoryReminderRepository implements ReminderRepository {
  final List<Reminder> _items = <Reminder>[];
  int _sequence = 0;

  InMemoryReminderRepository({bool seedDefaults = true}) {
    if (seedDefaults) {
      final DateTime now = DateTime.now();
      _items.addAll(<Reminder>[
        Reminder(
          id: 'rem-1',
          title: 'Reply to project review email',
          isCompleted: false,
          createdAt: now.subtract(const Duration(hours: 3)),
        ),
        Reminder(
          id: 'rem-2',
          title: 'Follow up on internship application',
          dueAt: now.add(const Duration(days: 2)),
          isCompleted: false,
          createdAt: now.subtract(const Duration(days: 1)),
        ),
      ]);
      _sequence = 2;
    }
  }

  @override
  Future<List<Reminder>> fetchAll() async =>
      List<Reminder>.unmodifiable(_items);

  @override
  Future<Reminder> create({required String title, DateTime? dueAt}) async {
    final Reminder reminder = Reminder(
      id: 'rem-${++_sequence}',
      title: title,
      dueAt: dueAt,
      isCompleted: false,
      createdAt: DateTime.now(),
    );
    _items.insert(0, reminder);
    return reminder;
  }

  @override
  Future<Reminder> setCompleted(String id, bool completed) async {
    final int index = _items.indexWhere((Reminder r) => r.id == id);
    if (index == -1) throw StateError('Reminder not found');
    final Reminder current = _items[index];
    final Reminder updated = Reminder(
      id: current.id,
      title: current.title,
      dueAt: current.dueAt,
      isCompleted: completed,
      completedAt: completed ? DateTime.now() : null,
      createdAt: current.createdAt,
    );
    _items[index] = updated;
    return updated;
  }

  @override
  Future<void> delete(String id) async {
    _items.removeWhere((Reminder r) => r.id == id);
  }
}
