/// Platform-appropriate Google sign-in button.
///
/// - Web builds use the Google Identity Services rendered button
///   (`google_sign_in_button_web.dart`).
/// - All other platforms use the app-styled "Continue with Google" button
///   (`google_sign_in_button_stub.dart`).
library;

export 'google_sign_in_button_stub.dart'
    if (dart.library.js_interop) 'google_sign_in_button_web.dart';
