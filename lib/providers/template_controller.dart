import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/errors/app_exception.dart';
import '../models/template_models.dart';
import 'app_providers.dart';

class EmailTemplatesController extends AsyncNotifier<List<EmailTemplate>> {
  @override
  Future<List<EmailTemplate>> build() {
    return ref.watch(appServicesProvider).templates.fetchAll();
  }

  Future<void> refresh() async {
    state = const AsyncLoading<List<EmailTemplate>>();
    state = await AsyncValue.guard<List<EmailTemplate>>(
      () => ref.read(appServicesProvider).templates.fetchAll(),
    );
  }

  Future<String?> create(EmailTemplateDraft draft) async {
    try {
      await ref.read(appServicesProvider).templates.create(draft);
      await refresh();
      return null;
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not save this template. Please try again.';
    }
  }

  Future<String?> updateTemplate(String id, EmailTemplateDraft draft) async {
    try {
      await ref.read(appServicesProvider).templates.update(id, draft);
      await refresh();
      return null;
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not update this template. Please try again.';
    }
  }

  Future<String?> delete(String id) async {
    try {
      await ref.read(appServicesProvider).templates.delete(id);
      await refresh();
      return null;
    } on AppException catch (error) {
      return error.message;
    } catch (_) {
      return 'Could not delete this template. Please try again.';
    }
  }
}

final AsyncNotifierProvider<EmailTemplatesController, List<EmailTemplate>>
    emailTemplatesControllerProvider =
    AsyncNotifierProvider<EmailTemplatesController, List<EmailTemplate>>(
  EmailTemplatesController.new,
);
