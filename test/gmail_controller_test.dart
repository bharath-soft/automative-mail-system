import 'package:automated_mail_system/app/app_services.dart';
import 'package:automated_mail_system/core/errors/app_exception.dart';
import 'package:automated_mail_system/providers/app_providers.dart';
import 'package:automated_mail_system/providers/gmail_controller.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('fetchMessage asks to connect Gmail when no account is connected',
      () async {
    final AppServices services = AppServices.inMemory(autoConnectGmail: false);
    final ProviderContainer container = ProviderContainer.test(
      overrides: [
        appServicesProvider.overrideWithValue(services),
      ],
    );

    await expectLater(
      container.read(gmailControllerProvider.notifier).fetchMessage('msg-1'),
      throwsA(
        isA<GmailAuthException>().having(
          (GmailAuthException error) => error.message,
          'message',
          contains('not connected'),
        ),
      ),
    );

    final GmailState state = container.read(gmailControllerProvider);
    expect(state.status, GmailConnectionStatus.disconnected);
    expect(state.connectionError, isNull);
  });

  test('fetchMessage keeps the reconnect message when Gmail needs attention',
      () async {
    final AppServices services = AppServices.inMemory(autoConnectGmail: false);
    final ProviderContainer container = ProviderContainer.test(
      overrides: [
        appServicesProvider.overrideWithValue(services),
      ],
    );
    final GmailController controller =
        container.read(gmailControllerProvider.notifier);
    controller.handleExternalFailure(GmailApiException.unauthenticated());
    expect(
      container.read(gmailControllerProvider).status,
      GmailConnectionStatus.error,
    );

    await expectLater(
      controller.fetchMessage('msg-1'),
      throwsA(
        isA<GmailAuthException>().having(
          (GmailAuthException error) => error.message,
          'message',
          contains('Reconnect Gmail'),
        ),
      ),
    );

    final GmailState state = container.read(gmailControllerProvider);
    expect(state.status, GmailConnectionStatus.error);
    expect(
      state.connectionError,
      'Gmail access expired. Reconnect Gmail to continue.',
    );
  });
}
