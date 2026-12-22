import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/config/app_config.dart';
import '../repositories/automation_repository.dart';
import '../repositories/gmail_repository.dart';
import '../repositories/in_memory_gmail_repository.dart';
import '../repositories/misc_repositories.dart';
import '../repositories/notification_repository.dart';
import '../repositories/reminder_repository.dart';
import '../repositories/schedule_repository.dart';
import '../repositories/template_repository.dart';
import '../services/gmail_backend.dart';
import '../services/gmail_service.dart';
import '../services/google_auth_service.dart';
import '../services/push_messaging.dart';

typedef GmailTokenRequester = Future<String?> Function({bool prompt});

/// In-memory-only holder for the Gmail OAuth access token.
///
/// Nothing here is written to shared preferences, local storage or Supabase.
/// Clearing [accessToken] on disconnect or sign-out drops access immediately.
class GmailSession {
  String? accessToken;

  bool get hasToken => accessToken != null && accessToken!.isNotEmpty;

  void clear() => accessToken = null;
}

/// Dependency container for the application.
///
/// Production wires real Supabase repositories and the Gmail REST API. The
/// in-memory variant exists only for widget tests and for `AutomatedMailApp`
/// when it is pumped without production services.
class AppServices {
  AppServices._({
    required this.demoMode,
    required this.autoConnectGmail,
    required this.googleAuth,
    required this.gmailSession,
    required this.requestGmailToken,
    required this.gmailDisconnector,
    required this.gmail,
    required this.schedule,
    required this.templates,
    required this.automation,
    required this.reminders,
    required this.activity,
    required this.accounts,
    required this.notificationPreferences,
    required this.notifications,
    required this.pushMessaging,
  });

  final bool demoMode;
  final bool autoConnectGmail;
  final GoogleAuthService googleAuth;
  final GmailSession gmailSession;
  final GmailTokenRequester requestGmailToken;
  final Future<void> Function()? gmailDisconnector;

  final GmailRepository gmail;
  final ScheduleRepository schedule;
  final EmailTemplateRepository templates;
  final AutomationRepository automation;
  final ReminderRepository reminders;
  final ActivityRepository activity;
  final ConnectedAccountRepository accounts;
  final NotificationPreferencesRepository notificationPreferences;
  final NotificationRepository notifications;
  final PushMessaging pushMessaging;

  factory AppServices.production({
    required SupabaseClient client,
    required GoogleAuthService googleAuth,
  }) {
    final GmailSession session = GmailSession();
    final GmailService gmailService = GmailService(
      accessTokenProvider: () async => session.accessToken,
    );
    final SupabaseGmailBackend gmailBackend = SupabaseGmailBackend(
      client: client,
      googleAuth: googleAuth,
    );
    return AppServices._(
      demoMode: false,
      autoConnectGmail: true,
      googleAuth: googleAuth,
      gmailSession: session,
      requestGmailToken: ({bool prompt = true}) async {
        final GmailTokenResult? result =
            prompt ? await gmailBackend.authorize() : await gmailBackend.restore();
        return result?.accessToken;
      },
      gmailDisconnector: gmailBackend.disconnect,
      gmail: GmailApiRepository(gmailService),
      schedule: SupabaseScheduleRepository(client),
      templates: SupabaseEmailTemplateRepository(client),
      automation: SupabaseAutomationRepository(client),
      reminders: SupabaseReminderRepository(client),
      activity: SupabaseActivityRepository(client),
      accounts: SupabaseConnectedAccountRepository(client),
      notificationPreferences: SupabaseNotificationPreferencesRepository(client),
      notifications: SupabaseNotificationRepository(client),
      pushMessaging: FirebasePushMessaging(),
    );
  }

  factory AppServices.inMemory({
    GoogleAuthService? googleAuth,
    String ownerEmail = 'anita.sharma@example.com',
    bool autoConnectGmail = true,
    PushMessaging? pushMessaging,
  }) {
    final GmailSession session = GmailSession();
    final InMemoryGmailRepository gmail =
        InMemoryGmailRepository(ownerEmail: ownerEmail);
    return AppServices._(
      demoMode: true,
      autoConnectGmail: autoConnectGmail,
      googleAuth: googleAuth ?? GoogleAuthService(),
      gmailSession: session,
      requestGmailToken: ({bool prompt = true}) async => 'demo-gmail-token',
      gmailDisconnector: null,
      gmail: gmail,
      schedule: InMemoryScheduleRepository(),
      templates: InMemoryEmailTemplateRepository(),
      automation: InMemoryAutomationRepository(),
      reminders: InMemoryReminderRepository(),
      activity: InMemoryActivityRepository(),
      accounts: InMemoryConnectedAccountRepository(),
      notificationPreferences: InMemoryNotificationPreferencesRepository(),
      notifications: InMemoryNotificationRepository(),
      pushMessaging: pushMessaging ?? NoopPushMessaging(),
    );
  }

  /// Client-safe metadata that is shown in the UI/settings.
  List<String> get gmailScopes => AppConfig.gmailScopes;
}
