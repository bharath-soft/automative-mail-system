import 'package:automated_mail_system/models/automation_models.dart';
import 'package:automated_mail_system/repositories/automation_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/widget_harness.dart';

Future<void> _openAutomation(WidgetTester tester) async {
  await tester.tap(navDestination('More'));
  await tester.pumpAndSettle();
  await tapVisible(tester, find.byKey(const Key('more_automation_tile')));
  expect(find.text('Auto-reply & rules'), findsOneWidget);
}

void main() {
  testWidgets('Automation renders templates, rules, rule runs and history',
      (WidgetTester tester) async {
    final WidgetHarness harness = WidgetHarness();
    addTearDown(harness.dispose);
    final InMemoryAutomationRepository repo =
        harness.services.automation as InMemoryAutomationRepository;

    await repo.createTemplate(
      AutoReplyTemplateDraft(
        name: 'Holiday auto-reply',
        subject: 'Away until Monday',
        body: 'Hi {{sender_name}}, I am away and will reply on Monday.',
        isActive: true,
        startAt: DateTime(2026, 12, 20, 9),
        endAt: DateTime(2026, 12, 31, 18),
        conditions: const <String, dynamic>{
          'senders': <String>['clients@', 'customers@'],
          'subject_keywords': <String>['invoice'],
        },
      ),
    );
    final AutomationRule rule = await repo.createRule(
      const AutomationRuleDraft(
        name: 'Invoice filing',
        isEnabled: true,
        conditions: <String, dynamic>{
          'from_contains': 'billing@',
          'has_attachment': true,
        },
        actions: <String, dynamic>{
          'add_label': 'Invoices',
          'category': 'updates',
          'mark_read': true,
          'star': true,
          'archive': true,
        },
      ),
    );
    repo.addRuleRun(
      AutomationRuleRun(
        id: 'run-1',
        ruleId: rule.id,
        ruleName: 'Invoice filing',
        gmailMessageId: 'gmail-1',
        senderEmail: 'billing@shop.example',
        subject: 'Invoice 42',
        actionsApplied: const <Map<String, dynamic>>[
          <String, dynamic>{
            'action': 'add_label',
            'label': 'Invoices',
            'status': 'succeeded',
          },
          <String, dynamic>{'action': 'mark_read', 'status': 'succeeded'},
        ],
        status: 'succeeded',
        executedAt: DateTime.now().subtract(const Duration(minutes: 5)),
      ),
    );
    repo.addHistory(
      AutoReplyHistoryEntry(
        id: 'history-1',
        senderEmail: 'client@example.com',
        subject: 'Quick question',
        repliedAt: DateTime.now().subtract(const Duration(minutes: 2)),
        status: 'sent',
        attempts: 2,
        replyMessageId: 'reply-1',
      ),
    );

    await harness.pump(tester);
    await _openAutomation(tester);

    // Templates.
    expect(find.text('Auto-reply templates'), findsOneWidget);
    expect(find.text('Holiday auto-reply'), findsOneWidget);
    expect(find.text('Away until Monday'), findsOneWidget);
    expect(
      find.text('Senders: clients@, customers@ • Subject keywords: invoice'),
      findsOneWidget,
    );
    expect(find.text('Out of office'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Paused'), findsOneWidget);

    // Rules.
    expect(find.text('Automation rules'), findsOneWidget);
    expect(find.text('Invoice filing'), findsWidgets);
    expect(
      find.text('From contains "billing@" • Has attachment'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Apply label "Invoices" • Categorise as updates • Mark as read • '
        'Star message • Archive from inbox',
      ),
      findsOneWidget,
    );

    // Execution history is below the fold on compact layouts.
    final Finder scrollable = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.text('Replied to client@example.com'),
      220,
      scrollable: scrollable,
    );
    await tester.pumpAndSettle();
    expect(find.text('Rule execution history'), findsOneWidget);
    expect(
      find.text('Label "Invoices" • Mark as read'),
      findsOneWidget,
    );
    expect(find.textContaining('billing@shop.example'), findsOneWidget);
    expect(find.text('Auto-reply history'), findsOneWidget);
    expect(find.text('Replied to client@example.com'), findsOneWidget);
    expect(find.text('2 delivery attempts'), findsOneWidget);
  });

  testWidgets('Template dialog validates input and creates an active template',
      (WidgetTester tester) async {
    final WidgetHarness harness = WidgetHarness();
    addTearDown(harness.dispose);
    final InMemoryAutomationRepository repo =
        harness.services.automation as InMemoryAutomationRepository;
    await harness.pump(tester);
    await _openAutomation(tester);

    await tester.tap(find.text('Add template'));
    await tester.pumpAndSettle();
    expect(find.text('New auto-reply template'), findsOneWidget);

    // Name and body are required.
    await tapVisible(
      tester,
      find.byKey(const Key('auto_reply_save_button')),
    );
    expect(find.text('Give this auto-reply template a name.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('auto_reply_name_field')),
      'Weekend cover',
    );
    await tapVisible(
      tester,
      find.byKey(const Key('auto_reply_save_button')),
    );
    expect(find.text('Write the automatic reply message.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('auto_reply_subject_field')),
      'Weekend auto-reply',
    );
    await tester.enterText(
      find.byKey(const Key('auto_reply_body_field')),
      'Hi {{sender_name}}, I will reply on Monday.',
    );
    await tapVisible(
      tester,
      find.byKey(const Key('auto_reply_senders_field')),
    );
    await tester.enterText(
      find.byKey(const Key('auto_reply_senders_field')),
      'clients@, customers@',
    );
    await tapVisible(
      tester,
      find.byKey(const Key('auto_reply_subject_keywords_field')),
    );
    await tester.enterText(
      find.byKey(const Key('auto_reply_subject_keywords_field')),
      'invoice, urgent',
    );
    await tapVisible(
      tester,
      find.byKey(const Key('auto_reply_save_button')),
    );

    expect(find.text('Auto-reply template created'), findsOneWidget);
    expect(find.text('Weekend cover'), findsOneWidget);
    expect(find.text('Weekend auto-reply'), findsOneWidget);
    expect(
      find.text('Senders: clients@, customers@ • Subject keywords: invoice, urgent'),
      findsOneWidget,
    );

    final AutomationState state = await repo.fetchState();
    final AutoReplyTemplate created = state.templates
        .firstWhere((AutoReplyTemplate t) => t.name == 'Weekend cover');
    expect(created.isActive, isTrue);
    expect(created.subject, 'Weekend auto-reply');
    expect(created.conditions['senders'], <String>['clients@', 'customers@']);
    expect(
      created.conditions['subject_keywords'],
      <String>['invoice', 'urgent'],
    );

    // Only one template may stay active.
    final Iterable<AutoReplyTemplate> active =
        state.templates.where((AutoReplyTemplate t) => t.isActive);
    expect(active, hasLength(1));
    expect(active.single.name, 'Weekend cover');

    // Toggling the new template pauses it and persists the change.
    await tapVisible(
      tester,
      find.byKey(ValueKey<String>('auto-reply-toggle-${created.id}')),
    );
    expect(find.text('Auto-reply paused'), findsOneWidget);
    final AutomationState afterToggle = await repo.fetchState();
    expect(
      afterToggle.templates
          .firstWhere((AutoReplyTemplate t) => t.id == created.id)
          .isActive,
      isFalse,
    );
  });

  testWidgets('Rule dialog validates input and creates a rule with actions',
      (WidgetTester tester) async {
    final WidgetHarness harness = WidgetHarness();
    addTearDown(harness.dispose);
    final InMemoryAutomationRepository repo =
        harness.services.automation as InMemoryAutomationRepository;
    await harness.pump(tester);
    await _openAutomation(tester);

    expect(find.text('No automation rules yet'), findsOneWidget);
    await tapVisible(tester, find.text('Add rule').first);
    expect(find.text('New automation rule'), findsOneWidget);

    // A name and at least one action are required.
    await tester.tap(find.byKey(const Key('automation_rule_save_button')));
    await tester.pumpAndSettle();
    expect(find.text('Give this rule a name.'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('automation_rule_name_field')),
      'Billing filing',
    );
    await tester.tap(find.byKey(const Key('automation_rule_save_button')));
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Choose at least one action: a label, category, mark as read, star or archive.',
      ),
      findsOneWidget,
    );

    // Fill conditions and choose two actions.
    await tapVisible(
      tester,
      find.byKey(const Key('automation_rule_from_field')),
    );
    await tester.enterText(
      find.byKey(const Key('automation_rule_from_field')),
      'billing@',
    );
    await tapVisible(
      tester,
      find.byKey(const Key('automation_rule_add_label_field')),
    );
    await tester.enterText(
      find.byKey(const Key('automation_rule_add_label_field')),
      'Invoices',
    );
    await tapVisible(
      tester,
      find.byKey(const Key('automation_rule_mark_read_field')),
    );
    await tapVisible(
      tester,
      find.byKey(const Key('automation_rule_save_button')),
    );

    expect(find.text('Automation rule created'), findsOneWidget);
    expect(find.text('Billing filing'), findsOneWidget);
    expect(find.text('From contains "billing@"'), findsOneWidget);
    expect(
      find.text('Apply label "Invoices" • Mark as read'),
      findsOneWidget,
    );
    expect(find.text('Enabled'), findsOneWidget);

    AutomationState state = await repo.fetchState();
    final AutomationRule created = state.rules.single;
    expect(created.name, 'Billing filing');
    expect(created.isEnabled, isTrue);
    expect(created.conditions['from_contains'], 'billing@');
    expect(created.actions['add_label'], 'Invoices');
    expect(created.actions['mark_read'], isTrue);
    expect(created.actions['star'], isFalse);
    expect(created.actions['archive'], isFalse);
    expect(created.actions.containsKey('label'), isFalse);

    // Pausing the rule persists through the controller.
    await tapVisible(
      tester,
      find.byKey(ValueKey<String>('automation-rule-toggle-${created.id}')),
    );
    expect(find.text('Rule paused'), findsOneWidget);
    state = await repo.fetchState();
    expect(state.rules.single.isEnabled, isFalse);
    expect(state.rules.single.actions['add_label'], 'Invoices');
  });
}
