import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../models/template_models.dart';
import '../../providers/compose_controller.dart';
import '../../providers/template_controller.dart';
import '../../widgets/common/app_widgets.dart';

/// Reusable compose templates stored per user in Supabase.
class TemplatesPage extends ConsumerWidget {
  const TemplatesPage({super.key});

  String _errorMessage(Object error) {
    if (error is AppException) return error.message;
    return 'Please check your connection and try again.';
  }

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, {
    EmailTemplate? existing,
  }) async {
    final EmailTemplateDraft? draft = await showDialog<EmailTemplateDraft>(
      context: context,
      builder: (BuildContext dialogContext) => _TemplateDialog(existing: existing),
    );
    if (draft == null || !context.mounted) return;
    final String? error = existing == null
        ? await ref.read(emailTemplatesControllerProvider.notifier).create(draft)
        : await ref
            .read(emailTemplatesControllerProvider.notifier)
            .updateTemplate(existing.id, draft);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(
        context,
        existing == null ? 'Template created' : 'Template updated',
        isSuccess: true,
      );
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    EmailTemplate template,
  ) async {
    final bool confirmed = await showConfirmDialog(
      context,
      title: 'Delete template?',
      message: 'Delete "${template.name}"? You will not be able to use it in Compose afterwards.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !context.mounted) return;
    final String? error = await ref
        .read(emailTemplatesControllerProvider.notifier)
        .delete(template.id);
    if (!context.mounted) return;
    if (error != null) {
      AppSnack.show(context, error, isError: true);
    } else {
      AppSnack.show(context, 'Template deleted', isSuccess: true);
    }
  }

  void _useInCompose(BuildContext context, WidgetRef ref, EmailTemplate template) {
    ref.read(composeControllerProvider.notifier).applyTemplate(template);
    context.go('/compose');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<EmailTemplate>> templatesAsync =
        ref.watch(emailTemplatesControllerProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Email templates'),
        actions: <Widget>[
          IconButton(
            tooltip: 'Refresh templates',
            onPressed: () =>
                ref.read(emailTemplatesControllerProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh_rounded),
          ),
          IconButton(
            key: const Key('templates_add_button'),
            tooltip: 'New template',
            onPressed: () => _edit(context, ref),
            icon: const Icon(Icons.add_rounded),
          ),
          const SizedBox(width: 4),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: AppColors.border),
        ),
      ),
      body: PageWidth(
        maxWidth: 860,
        child: templatesAsync.when(
          loading: () => const LoadingStateView(message: 'Loading templates…'),
          error: (Object error, StackTrace _) => ErrorStateView(
            title: 'Could not load templates',
            message: _errorMessage(error),
            onRetry: () =>
                ref.read(emailTemplatesControllerProvider.notifier).refresh(),
          ),
          data: (List<EmailTemplate> templates) {
            if (templates.isEmpty) {
              return EmptyStateView(
                icon: Icons.description_outlined,
                title: 'No templates yet',
                subtitle:
                    'Save common subjects and messages once, then apply them in Compose with a single tap.',
                actionLabel: 'Create template',
                onAction: () => _edit(context, ref),
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
              itemCount: templates.length + 1,
              itemBuilder: (BuildContext context, int index) {
                if (index == 0) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      '${templates.length} template${templates.length == 1 ? '' : 's'} · stored privately in your Supabase workspace',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  );
                }
                final EmailTemplate template = templates[index - 1];
                final String bodyPreview =
                    template.body.trim().replaceAll('\n', ' ');
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: AppCard(
                    key: ValueKey<String>('template-${template.id}'),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: AppColors.amberSoft,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.description_outlined,
                                color: Color(0xFFB4570C),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  Text(
                                    template.name,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w800,
                                      color: AppColors.ink,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Updated ${AppFormatters.shortDate(template.updatedAt)}',
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Edit template',
                              onPressed: () =>
                                  _edit(context, ref, existing: template),
                              icon: const Icon(Icons.edit_outlined, size: 19),
                              visualDensity: VisualDensity.compact,
                            ),
                            IconButton(
                              tooltip: 'Delete template',
                              onPressed: () => _delete(context, ref, template),
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 19,
                                color: AppColors.danger,
                              ),
                              visualDensity: VisualDensity.compact,
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          template.subject.trim().isEmpty
                              ? '(No subject)'
                              : template.subject.trim(),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: AppColors.ink,
                          ),
                        ),
                        if (bodyPreview.isNotEmpty) ...<Widget>[
                          const SizedBox(height: 4),
                          Text(
                            bodyPreview,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              height: 1.45,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            onPressed: () =>
                                _useInCompose(context, ref, template),
                            icon: const Icon(Icons.edit_note_rounded, size: 18),
                            label: const Text('Use in Compose'),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size(0, 42),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}

class _TemplateDialog extends StatefulWidget {
  const _TemplateDialog({this.existing});

  final EmailTemplate? existing;

  @override
  State<_TemplateDialog> createState() => _TemplateDialogState();
}

class _TemplateDialogState extends State<_TemplateDialog> {
  late final TextEditingController _name;
  late final TextEditingController _subject;
  late final TextEditingController _body;
  String? _error;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.existing?.name ?? '');
    _subject = TextEditingController(text: widget.existing?.subject ?? '');
    _body = TextEditingController(text: widget.existing?.body ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    _subject.dispose();
    _body.dispose();
    super.dispose();
  }

  void _submit() {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give this template a name.');
      return;
    }
    Navigator.of(context).pop(
      EmailTemplateDraft(
        name: name,
        subject: _subject.text.trim(),
        body: _body.text,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.existing == null ? 'New template' : 'Edit template'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (_error != null) ...<Widget>[
                InlineNotice(message: _error!),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const Key('template_name_field'),
                controller: _name,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Template name',
                  hintText: 'e.g. Meeting follow-up',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _subject,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Subject',
                  hintText: 'e.g. Thanks for meeting today',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _body,
                minLines: 5,
                maxLines: 10,
                keyboardType: TextInputType.multiline,
                decoration: const InputDecoration(
                  labelText: 'Body',
                  alignLabelWithHint: true,
                  hintText: 'Write the reusable message…',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('template_save_button'),
          onPressed: _submit,
          child: const Text('Save template'),
        ),
      ],
    );
  }
}
