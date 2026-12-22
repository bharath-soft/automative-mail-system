import 'package:automated_mail_system/app/app_services.dart';
import 'package:automated_mail_system/main.dart';
import 'package:automated_mail_system/providers/auth_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_google_auth_service.dart';

/// Shared widget-test harness that signs in a deterministic Google user and
/// pumps the real application with either in-memory or injected services.
class WidgetHarness {
  WidgetHarness({AppServices? services})
      : services = services ?? AppServices.inMemory() {
    google = FakeGoogleAuthService()..onRestore = () async => sampleUser;
    provider = AuthProvider(service: google);
  }

  final AppServices services;
  late final FakeGoogleAuthService google;
  late final AuthProvider provider;

  Future<void> pump(
    WidgetTester tester, {
    Size size = const Size(800, 1400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      AutomatedMailApp(authProvider: provider, services: services),
    );
    await tester.pumpAndSettle();
  }

  Future<void> dispose() async {
    provider.dispose();
    await google.close();
  }
}

Finder navDestination(String label) {
  return find.descendant(
    of: find.byType(NavigationBar),
    matching: find.text(label),
  );
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}
