/// Central configuration for the Automated Mail System.
///
/// Only public, client-safe identifiers live here. The Google OAuth client
/// secret, Supabase secret/service-role keys and OAuth tokens are deliberately
/// absent: they must never be shipped in a Flutter client.
class AppConfig {
  const AppConfig._();

  static const String appName = 'AutoMail';
  static const String appVersion = '1.0.0';

  // ---------------------------------------------------------------------------
  // Supabase
  // ---------------------------------------------------------------------------
  static const String supabaseUrl =
      'https://etqadogrxirqdxgleczk.supabase.co';

  /// Supabase publishable key (safe for clients when RLS is enabled).
  static const String supabasePublishableKey =
      'sb_publishable_XBSJOVsdL496ABet6yPxbQ_kHCsQJBQ';

  // ---------------------------------------------------------------------------
  // Google OAuth (Web client ID is public; the secret stays in Google Cloud /
  // Supabase Auth provider settings only).
  // ---------------------------------------------------------------------------
  static const String googleWebClientId =
      '300985842173-ndcmrl4lf1g95s0cma06ba8fjc53kmh7.apps.googleusercontent.com';

  /// Least-privilege Gmail scope: one scope covers reading, composing, sending,
  /// organising and trashing messages in the user's mailbox.
  static const String gmailModifyScope =
      'https://www.googleapis.com/auth/gmail.modify';

  static const List<String> gmailScopes = <String>[gmailModifyScope];

  static const String gmailApiBaseUrl = 'https://gmail.googleapis.com/gmail/v1';

  static const String webAppUrl = 'http://localhost:8080';
}
