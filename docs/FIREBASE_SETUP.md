# Firebase Cloud Messaging setup

AutoMail ships with in-app notifications working out of the box and optional FCM
push delivery. Push is **off** until a Firebase project is connected; when it is
missing, `FirebasePushMessaging.initialize()` returns `null` and the app keeps
working with the notification centre only.

## 1. Create the Firebase project and apps

1. Create a Firebase project in the Firebase console.
2. Add an **Android app** whose Android package name matches
   `android/app/build.gradle.kts` (`applicationId`, currently
   `com.example.automated_mail_system`, or your renamed id).
3. Add a **Web app** if you want browser push as well.
4. Download the Android `google-services.json` and place it at:

   ```text
   android/app/google-services.json
   ```

   Do **not** commit this file if your organisation treats Firebase project
   configuration as private; add it to `.gitignore` instead.

## 2. Enable the Android Gradle plugin

The Dart code and `POST_NOTIFICATIONS` permission are already present; the
Flutter default template does not apply the Google Services Gradle plugin yet.

Add the plugin to `android/settings.gradle.kts`:

```kotlin
plugins {
    // existing plugins...
    id("com.google.gms.google-services") version "4.4.4" apply false
}
```

Apply it in `android/app/build.gradle.kts`:

```kotlin
plugins {
    id("com.android.application")
    id("dev.flutter.flutter-gradle-plugin")
    id("com.google.gms.google-services")
}
```

`lib/services/push_messaging.dart` calls `Firebase.initializeApp()` lazily when
the first signed-in session starts, so no native options need to be passed on
Android once `google-services.json` and the plugin are in place.

## 3. Web push configuration (optional)

Web builds accept Firebase web config through compile-time dart-defines:

```powershell
flutter build web --release `
  --dart-define=FIREBASE_WEB_API_KEY=... `
  --dart-define=FIREBASE_WEB_APP_ID=... `
  --dart-define=FIREBASE_WEB_MESSAGING_SENDER_ID=... `
  --dart-define=FIREBASE_WEB_PROJECT_ID=... `
  --dart-define=FIREBASE_WEB_AUTH_DOMAIN=... `
  --dart-define=FIREBASE_WEB_STORAGE_BUCKET=... `
  --dart-define=FIREBASE_WEB_MEASUREMENT_ID=... `
  --dart-define=FIREBASE_WEB_VAPID_KEY=...
```

Notes:

- Generate the Web Push certificate (VAPID key pair) in
  **Firebase console → Project settings → Cloud Messaging → Web configuration**
  and pass the public key as `FIREBASE_WEB_VAPID_KEY`.
- Web background delivery additionally needs a Firebase service worker at
  `web/firebase-messaging-sw.js` containing your web app config (from the same
  Firebase console page). Without it, web can still request tokens and handle
  foreground messages when the tab is open, but closed-tab push will not work.
- Opening `web/index.html` and using `web/manifest.json` with the Web app's
  values is recommended for installability.

## 4. Backend push delivery (FCM HTTP v1)

The `automation-engine` Edge Function sends notifications through the FCM HTTP
v1 API when the `FCM_SERVICE_ACCOUNT_JSON` secret is present:

1. In Google Cloud / Firebase console, generate a service account key JSON for
   a service account with permission to send FCM messages (for example the
   Firebase Admin SDK service account).
2. Store the **entire JSON document** as a Supabase Edge Function secret:

   ```powershell
   npx --yes supabase@latest secrets set FCM_SERVICE_ACCOUNT_JSON="<path-or-pasted-json>" `
     --project-ref etqadogrxirqdxgleczk
   ```

   Prefer setting it from a file or an environment variable so the value is not
   left in shell history. Never put this JSON in the Flutter app or in git.
3. No redeploy is normally required for secret changes, but redeploying the
   function is harmless:

   ```powershell
   npx --yes supabase@latest functions deploy automation-engine `
     --use-api --remote=etqadogrxirqdxgleczk --no-verify-jwt --yes
   ```

Delivery rules implemented in `supabase/functions/_shared/notify.ts`:

- A notification row is written to `public.notifications` first, subject to the
  user's category preferences (`new_email`, `scheduled_email`, and
  `automation_activity`/automation failures). `notifications` is server-created
  and read-only except for marking read.
- Push is sent only when **Push notifications** is enabled (`push_enabled`) and
  the current time is outside the user's quiet hours, evaluated with the
  user's selected UTC offset.
- Each push carries `data: { type, notificationId, route }`. Tapping it opens
  the matching in-app route (`/message/<id>`, `/schedule`, `/more/automation`,
  `/more/settings`, `/more/reminders`, `/notifications`). Routes are
  allow-listed in `PushMessaging.routeFromData` before navigation.
- Device tokens are registered on sign-in and whenever the Settings push toggle
  is enabled, through the security-definer RPCs `register_device_token` /
  `unregister_device_token` which always scope writes to `auth.uid()`. The
  backend deactivates tokens that FCM reports as `UNREGISTERED`.
- Signing out best-effort unregisters the current device token.

## 5. Android notification permission

`android/app/src/main/AndroidManifest.xml` already declares:

```xml
<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
```

On Android 13+ the app calls `FirebaseMessaging.requestPermission()` from
`FirebasePushMessaging.requestToken()`; the result is reflected in Settings
(push stays off when denied).

## 6. Verification checklist

- `firebase_core` and `firebase_messaging` are in `pubspec.yaml`.
- Foreground message → `foregroundMessages` event refreshes the notification
  centre and badge.
- Background/terminated notification tap → `onMessageOpenedApp` /
  `getInitialMessage` routes to the allow-listed screen.
- Token rotation → `onTokenRefresh` re-registers the new token.
- Backend sends only when `FCM_SERVICE_ACCOUNT_JSON` is configured and the user
  has an active device token.

## 7. Current project status

This repository snapshot does **not** contain `google-services.json`, any
Firebase web dart-defines, or the `FCM_SERVICE_ACCOUNT_JSON` Edge secret, and
there is no Android emulator/device in the build environment. As a result,
native push delivery, background/terminated push and tap deep links have been
implemented and covered with fakes/widget tests but **not** verified end-to-end
against a live Firebase project yet. Follow the steps above to enable them.
