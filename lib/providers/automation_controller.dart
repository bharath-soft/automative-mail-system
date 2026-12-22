import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/app_exception.dart';
import '../models/automation_models.dart';
import 'app_providers.dart';

class AutomationController extends AsyncNotifier<AutomationState> {
  @override
  Future<AutomationState> build() {
    return ref.watch(appServicesProvider).automation.fetchState();
  }

  Future<void> refresh() async {
    state = const AsyncLoading<AutomationState>();
    state = await AsyncValue.guard<AutomationState>(
      () => ref.read(appServicesProvider).automation.fetchState(),
    );
  }

  Future<String?> _reload() async {
    try {
      final AutomationState next =
          await ref.read(appServicesProvider).automation.fetchState();
      if (!ref.mounted) return null;
      state = AsyncData<AutomationState>(next);
      return null;
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not refresh automation settings. Please try again.';
    }
  }

  Future<String?> saveTemplate({
    String? id,
    required AutoReplyTemplateDraft draft,
  }) async {
    try {
      final repo = ref.read(appServicesProvider).automation;
      if (id == null || id.isEmpty) {
        await repo.createTemplate(draft);
      } else {
        await repo.updateTemplate(id, draft);
      }
      return await _reload();
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not save this auto-reply template. Please try again.';
    }
  }

  Future<String?> setTemplateActive(String id, bool active) async {
    AutoReplyTemplate? template;
    for (final AutoReplyTemplate item
        in state.value?.templates ?? const <AutoReplyTemplate>[]) {
      if (item.id == id) {
        template = item;
        break;
      }
    }
    if (template == null) return 'That template could not be found.';
    return saveTemplate(
      id: id,
      draft: AutoReplyTemplateDraft(
        name: template.name,
        subject: template.subject,
        body: template.body,
        isActive: active,
        startAt: template.startAt,
        endAt: template.endAt,
        conditions: template.conditions,
      ),
    );
  }

  Future<String?> deleteTemplate(String id) async {
    try {
      await ref.read(appServicesProvider).automation.deleteTemplate(id);
      return await _reload();
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not delete this auto-reply template. Please try again.';
    }
  }

  Future<String?> saveRule({
    String? id,
    required AutomationRuleDraft draft,
  }) async {
    try {
      final repo = ref.read(appServicesProvider).automation;
      if (id == null || id.isEmpty) {
        await repo.createRule(draft);
      } else {
        await repo.updateRule(id, draft);
      }
      return await _reload();
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not save this rule. Please try again.';
    }
  }

  Future<String?> setRuleEnabled(AutomationRule rule, bool enabled) async {
    return saveRule(
      id: rule.id,
      draft: AutomationRuleDraft(
        name: rule.name,
        isEnabled: enabled,
        conditions: rule.conditions,
        actions: rule.actions,
      ),
    );
  }

  Future<String?> deleteRule(String id) async {
    try {
      await ref.read(appServicesProvider).automation.deleteRule(id);
      return await _reload();
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not delete this rule. Please try again.';
    }
  }
}

final AsyncNotifierProvider<AutomationController, AutomationState>
    automationControllerProvider =
    AsyncNotifierProvider<AutomationController, AutomationState>(
  AutomationController.new,
);
