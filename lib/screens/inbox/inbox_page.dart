import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../models/mail_models.dart';
import '../../providers/compose_controller.dart';
import '../../providers/gmail_controller.dart';
import '../../widgets/common/app_widgets.dart';
import '../../widgets/mail/mail_list_tile.dart';

/// Real Gmail-backed inbox with folder/label switching, search, pagination and
/// message actions.
class InboxPage extends ConsumerStatefulWidget {
  const InboxPage({super.key});

  @override
  ConsumerState<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends ConsumerState<InboxPage> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounce;

  static const List<MailFolder> _folders = <MailFolder>[
    MailFolder.inbox,
    MailFolder.starred,
    MailFolder.sent,
    MailFolder.drafts,
    MailFolder.allMail,
    MailFolder.spam,
    MailFolder.trash,
  ];

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      ref.read(gmailControllerProvider.notifier).search(value);
    });
    setState(() {});
  }

  void _submitSearch(String value) {
    _debounce?.cancel();
    ref.read(gmailControllerProvider.notifier).search(value);
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchController.clear();
    ref.read(gmailControllerProvider.notifier).clearSearch();
    setState(() {});
  }

  void _selectFolder(MailFolder folder, {String? labelId}) {
    FocusScope.of(context).unfocus();
    ref
        .read(gmailControllerProvider.notifier)
        .selectFolder(folder, labelId: labelId);
  }

  Future<void> _openMessage(EmailMessage message, GmailState gmail) async {
    if (message.isDraft) {
      ref.read(composeControllerProvider.notifier).prefillDraft(message);
      context.go('/compose');
      return;
    }
    if (!message.isRead) {
      unawaited(
        ref
            .read(gmailControllerProvider.notifier)
            .setRead(message.id, true, fallback: message),
      );
    }
    await context.push(
      Uri(
        path: '/message/${message.id}',
        queryParameters: <String, String>{'folder': gmail.folder.id},
      ).toString(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final GmailState gmail = ref.watch(gmailControllerProvider);
    final GmailController controller = ref.read(gmailControllerProvider.notifier);
    final String folderTitle = gmail.folder == MailFolder.label
        ? (gmail.labelById(gmail.labelId ?? '')?.displayName ?? 'Label')
        : gmail.folder.title;

    return PageWidth(
      maxWidth: 1120,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            folderTitle,
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            gmail.isConnected && gmail.profile != null
                                ? '${gmail.profile!.emailAddress}'
                                    '${gmail.query.trim().isEmpty ? '' : ' • "${gmail.query.trim()}"'}'
                                : 'Search and manage your Gmail messages',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (gmail.isConnected)
                      IconButton(
                        key: const Key('inbox_refresh_button'),
                        tooltip: 'Refresh mailbox',
                        onPressed: () => controller.refresh(),
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('inbox_search_field'),
                  controller: _searchController,
                  onChanged: _onSearchChanged,
                  onSubmitted: _submitSearch,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Search emails',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: _searchController.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Clear search',
                            onPressed: _clearSearch,
                            icon: const Icon(Icons.close_rounded),
                          ),
                  ),
                ),
              ],
            ),
          ),
          if (!gmail.isConnected)
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: GmailGateCard(
                      state: gmail,
                      onConnect: () => controller.connect(prompt: true),
                      onRetry: () => controller.connect(prompt: true),
                    ),
                  ),
                ),
              ),
            )
          else ...<Widget>[
            _FolderStrip(
              gmail: gmail,
              folders: _folders,
              onSelect: _selectFolder,
            ),
            if (gmail.userLabels.isNotEmpty)
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: <Widget>[
                    const Padding(
                      padding: EdgeInsets.only(right: 8, top: 4, bottom: 4),
                      child: Icon(
                        Icons.label_outline_rounded,
                        size: 17,
                        color: AppColors.muted,
                      ),
                    ),
                    ...gmail.userLabels.map(
                      (MailLabel label) => Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(label.displayName),
                          selected: gmail.folder == MailFolder.label &&
                              gmail.labelId == label.id,
                          onSelected: (_) => _selectFolder(
                            MailFolder.label,
                            labelId: label.id,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (gmail.error != null && gmail.messages.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: InlineNotice(
                  message: gmail.error!,
                  actionLabel: 'Retry',
                  onAction: () => controller.refresh(),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 6),
              child: Row(
                children: <Widget>[
                  Text(
                    gmail.isLoading
                        ? 'Loading messages…'
                        : '${gmail.messages.length} message${gmail.messages.length == 1 ? '' : 's'} loaded',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: AppColors.muted,
                        ),
                  ),
                  const Spacer(),
                  if (gmail.query.trim().isNotEmpty)
                    TextButton(
                      onPressed: _clearSearch,
                      child: const Text('Clear search'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: _InboxBody(
                gmail: gmail,
                onRetry: () => controller.refresh(),
                onLoadMore: () => controller.loadMore(),
                onOpen: (EmailMessage message) => _openMessage(message, gmail),
                onToggleStar: (EmailMessage message) async {
                  final String? error =
                      await controller.toggleStar(message);
                  if (error != null && context.mounted) {
                    AppSnack.show(context, error, isError: true);
                  }
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FolderStrip extends StatelessWidget {
  const _FolderStrip({
    required this.gmail,
    required this.folders,
    required this.onSelect,
  });

  final GmailState gmail;
  final List<MailFolder> folders;
  final void Function(MailFolder folder, {String? labelId}) onSelect;

  IconData _iconFor(MailFolder folder) {
    switch (folder) {
      case MailFolder.inbox:
        return Icons.inbox_rounded;
      case MailFolder.starred:
        return Icons.star_rounded;
      case MailFolder.sent:
        return Icons.send_rounded;
      case MailFolder.drafts:
        return Icons.drafts_rounded;
      case MailFolder.allMail:
        return Icons.all_inbox_rounded;
      case MailFolder.spam:
        return Icons.report_gmailerrorred_rounded;
      case MailFolder.trash:
        return Icons.delete_outline_rounded;
      case MailFolder.label:
        return Icons.label_rounded;
    }
  }

  String _countFor(MailFolder folder) {
    switch (folder) {
      case MailFolder.inbox:
        if (gmail.inboxUnread > 0) return '${gmail.inboxUnread}';
        return '';
      case MailFolder.starred:
        return gmail.starredTotal > 0 ? '${gmail.starredTotal}' : '';
      case MailFolder.sent:
        return gmail.sentTotal > 0 ? '${gmail.sentTotal}' : '';
      case MailFolder.drafts:
        final int count = gmail.labelById('DRAFT')?.messagesTotal ?? 0;
        return count > 0 ? '$count' : '';
      case MailFolder.allMail:
      case MailFolder.spam:
      case MailFolder.trash:
      case MailFolder.label:
        return '';
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        itemCount: folders.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int index) {
          final MailFolder folder = folders[index];
          final bool selected = gmail.folder == folder;
          final String count = _countFor(folder);
          return ChoiceChip(
            avatar: Icon(
              _iconFor(folder),
              size: 16,
              color: selected ? Colors.white : AppColors.muted,
            ),
            label: Text(count.isEmpty ? folder.title : '${folder.title}  $count'),
            selected: selected,
            onSelected: (_) => onSelect(folder),
          );
        },
      ),
    );
  }
}

class _InboxBody extends StatelessWidget {
  const _InboxBody({
    required this.gmail,
    required this.onRetry,
    required this.onLoadMore,
    required this.onOpen,
    required this.onToggleStar,
  });

  final GmailState gmail;
  final VoidCallback onRetry;
  final VoidCallback onLoadMore;
  final ValueChanged<EmailMessage> onOpen;
  final ValueChanged<EmailMessage> onToggleStar;

  @override
  Widget build(BuildContext context) {
    if (gmail.isLoading && gmail.messages.isEmpty) {
      return const LoadingStateView(message: 'Fetching your messages…');
    }
    if (gmail.error != null && gmail.messages.isEmpty) {
      return ErrorStateView(
        title: 'Could not load emails',
        message: gmail.error!,
        onRetry: onRetry,
      );
    }
    if (gmail.messages.isEmpty) {
      final bool searching = gmail.query.trim().isNotEmpty;
      return EmptyStateView(
        icon: searching
            ? Icons.manage_search_rounded
            : Icons.inbox_outlined,
        title: searching ? 'No emails found' : 'No emails here yet',
        subtitle: searching
            ? 'Try a different search term or clear the search to see everything.'
            : gmail.folder == MailFolder.drafts
                ? 'Drafts you save from Compose will appear here.'
                : 'Messages in ${gmail.folder.title} will appear here once Gmail syncs them.',
      );
    }

    final bool showSenderAsMe =
        gmail.folder == MailFolder.sent || gmail.folder == MailFolder.drafts;
    final int extra = gmail.hasMore ? 1 : 0;

    return RefreshIndicator(
      onRefresh: () async {
        // Use the controller's refresh so labels/profile counts update too.
        onRetry();
      },
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        itemCount: gmail.messages.length + extra,
        itemBuilder: (BuildContext context, int index) {
          if (index >= gmail.messages.length) {
            return Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 10),
              child: OutlinedButton.icon(
                key: const Key('inbox_load_more_button'),
                onPressed: gmail.isLoadingMore ? null : onLoadMore,
                icon: gmail.isLoadingMore
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2.2),
                      )
                    : const Icon(Icons.expand_more_rounded, size: 19),
                label: Text(
                  gmail.isLoadingMore ? 'Loading more…' : 'Load more emails',
                ),
              ),
            );
          }
          final EmailMessage message = gmail.messages[index];
          return MailListTile(
            key: ValueKey<String>('mail-${message.id}'),
            message: message,
            showSenderAsMe: showSenderAsMe,
            onTap: () => onOpen(message),
            onToggleStar: () => onToggleStar(message),
          );
        },
      ),
    );
  }
}
