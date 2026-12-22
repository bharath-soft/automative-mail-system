import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../app/app_services.dart';
import '../core/config/app_config.dart';
import '../core/errors/app_exception.dart';
import '../models/mail_models.dart';
import '../repositories/gmail_repository.dart';
import 'app_providers.dart';

enum GmailConnectionStatus { disconnected, connecting, connected, error }

class GmailState {
  const GmailState({
    this.status = GmailConnectionStatus.disconnected,
    this.profile,
    this.labels = const <MailLabel>[],
    this.folder = MailFolder.inbox,
    this.labelId,
    this.query = '',
    this.messages = const <EmailMessage>[],
    this.nextPageToken,
    this.isLoading = false,
    this.isLoadingMore = false,
    this.error,
    this.connectionError,
  });

  final GmailConnectionStatus status;
  final GmailProfile? profile;
  final List<MailLabel> labels;
  final MailFolder folder;
  final String? labelId;
  final String query;
  final List<EmailMessage> messages;
  final String? nextPageToken;
  final bool isLoading;
  final bool isLoadingMore;
  final String? error;
  final String? connectionError;

  bool get isConnected => status == GmailConnectionStatus.connected;
  bool get isConnecting => status == GmailConnectionStatus.connecting;
  bool get hasMore => nextPageToken != null && nextPageToken!.isNotEmpty;

  List<MailLabel> get userLabels => labels
      .where((MailLabel label) =>
          !label.isSystem &&
          !label.id.startsWith('CATEGORY_') &&
          label.name != 'INBOX' &&
          label.name != 'SENT' &&
          label.name != 'DRAFT' &&
          label.name != 'SPAM' &&
          label.name != 'TRASH' &&
          label.name != 'STARRED' &&
          label.name != 'IMPORTANT' &&
          label.name != 'UNREAD')
      .toList(growable: false);

  MailLabel? labelById(String id) {
    for (final MailLabel label in labels) {
      if (label.id == id) return label;
    }
    return null;
  }

  int get inboxTotal => labelById('INBOX')?.messagesTotal ?? 0;
  int get inboxUnread => labelById('INBOX')?.messagesUnread ?? 0;
  int get sentTotal => labelById('SENT')?.messagesTotal ?? 0;
  int get starredTotal => labelById('STARRED')?.messagesTotal ?? 0;

  static const Object _unset = Object();

  GmailState copyWith({
    GmailConnectionStatus? status,
    Object? profile = _unset,
    List<MailLabel>? labels,
    MailFolder? folder,
    Object? labelId = _unset,
    String? query,
    List<EmailMessage>? messages,
    Object? nextPageToken = _unset,
    bool? isLoading,
    bool? isLoadingMore,
    Object? error = _unset,
    Object? connectionError = _unset,
  }) {
    return GmailState(
      status: status ?? this.status,
      profile:
          identical(profile, _unset) ? this.profile : profile as GmailProfile?,
      labels: labels ?? this.labels,
      folder: folder ?? this.folder,
      labelId: identical(labelId, _unset) ? this.labelId : labelId as String?,
      query: query ?? this.query,
      messages: messages ?? this.messages,
      nextPageToken: identical(nextPageToken, _unset)
          ? this.nextPageToken
          : nextPageToken as String?,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      error: identical(error, _unset) ? this.error : error as String?,
      connectionError: identical(connectionError, _unset)
          ? this.connectionError
          : connectionError as String?,
    );
  }
}

/// Owns the Gmail connection, in-memory OAuth token and mailbox listing state.
///
/// All mailbox data comes from the real Gmail API in production; the
/// [AppServices.inMemory] variant substitutes an in-memory repository for tests.
class GmailController extends Notifier<GmailState> {
  late AppServices _services;
  int _loadGeneration = 0;

  GmailRepository get _repo => _services.gmail;

  @override
  GmailState build() {
    _services = ref.watch(appServicesProvider);
    ref.onDispose(() {
      // The token is memory-only and disappears with this provider container.
    });
    if (_services.autoConnectGmail) {
      Future<void>.microtask(() async {
        if (!ref.mounted) return;
        // Start from a clean state so [connect] does not treat the initial
        // "connecting" placeholder as an in-flight connection.
        state = const GmailState();
        await connect(prompt: false);
      });
      return const GmailState(status: GmailConnectionStatus.connecting);
    }
    return const GmailState();
  }

  void _set(GmailState next) {
    if (ref.mounted) state = next;
  }

  // ---------------------------------------------------------------------------
  // Connection lifecycle
  // ---------------------------------------------------------------------------

  Future<void> connect({bool prompt = true}) async {
    if (!ref.mounted) return;
    if (state.isConnecting) return;
    if (state.isConnected) return;

    _set(state.copyWith(
      status: GmailConnectionStatus.connecting,
      connectionError: null,
      error: null,
    ));

    try {
      final String? token = await _services.requestGmailToken(prompt: prompt);
      if (!ref.mounted) return;
      if (token == null || token.isEmpty) {
        _set(state.copyWith(
          status: GmailConnectionStatus.disconnected,
          connectionError: null,
        ));
        return;
      }
      _services.gmailSession.accessToken = token;

      final List<dynamic> results =
          await Future.wait<dynamic>(<Future<dynamic>>[
        _repo.getProfile(),
        _repo.listLabels(),
      ]);
      if (!ref.mounted) return;
      final GmailProfile profile = results[0] as GmailProfile;
      final List<MailLabel> labels = results[1] as List<MailLabel>;

      await _recordConnected(profile);
      await _logActivity(
        action: 'gmail_connected',
        entityType: 'gmail_account',
        entityId: profile.emailAddress,
        description: 'Connected Gmail account ${profile.emailAddress}',
      );
      if (!ref.mounted) return;

      _set(state.copyWith(
        status: GmailConnectionStatus.connected,
        profile: profile,
        labels: labels,
        folder: MailFolder.inbox,
        labelId: null,
        query: '',
        messages: const <EmailMessage>[],
        nextPageToken: null,
        connectionError: null,
        error: null,
      ));
      await _loadMessages(reset: true);
    } on GmailAuthException catch (error) {
      _clearToken();
      _set(state.copyWith(
        status: GmailConnectionStatus.error,
        connectionError: error.message,
      ));
    } on GmailApiException catch (error) {
      if (error.isUnauthorized) _clearToken();
      _set(state.copyWith(
        status: GmailConnectionStatus.error,
        connectionError: error.message,
      ));
    } on AppException catch (error) {
      _clearToken();
      _set(state.copyWith(
        status: GmailConnectionStatus.error,
        connectionError: error.message,
      ));
    } catch (_) {
      _clearToken();
      _set(state.copyWith(
        status: GmailConnectionStatus.error,
        connectionError:
            'Could not connect Gmail. Check your connection and try again.',
      ));
    }
  }

  Future<void> disconnect() async {
    final GmailProfile? profile = state.profile;
    _clearToken();
    _loadGeneration++;
    _set(const GmailState());
    try {
      await _services.gmailDisconnector?.call();
    } catch (_) {
      // Server cleanup is best effort; local disconnect already succeeded.
    }
    if (profile != null) {
      try {
        await _services.accounts.recordDisconnected(profile.emailAddress);
      } catch (_) {
        // Metadata update is best effort; local disconnect already succeeded.
      }
      await _logActivity(
        action: 'gmail_disconnected',
        entityType: 'gmail_account',
        entityId: profile.emailAddress,
        description: 'Disconnected Gmail account ${profile.emailAddress}',
      );
    }
  }

  void _clearToken() {
    _services.gmailSession.clear();
  }

  Future<void> _recordConnected(GmailProfile profile) async {
    try {
      await _services.accounts.recordConnected(
        providerAccountId: profile.emailAddress,
        email: profile.emailAddress,
        scopes: AppConfig.gmailScopes,
      );
    } catch (_) {
      // Connection metadata is informational; Gmail still works if this fails.
    }
  }

  Future<void> _logActivity({
    required String action,
    String? entityType,
    String? entityId,
    required String description,
  }) async {
    try {
      await _services.activity.log(
        action: action,
        entityType: entityType,
        entityId: entityId,
        description: description,
      );
    } catch (_) {
      // Activity logging must never block a mailbox action.
    }
  }

  // ---------------------------------------------------------------------------
  // Folder, search and pagination
  // ---------------------------------------------------------------------------

  Future<void> selectFolder(MailFolder folder, {String? labelId}) async {
    if (!state.isConnected) return;
    _set(state.copyWith(
      folder: folder,
      labelId: labelId,
      messages: const <EmailMessage>[],
      nextPageToken: null,
      error: null,
    ));
    await _loadMessages(reset: true);
  }

  Future<void> search(String rawQuery) async {
    if (!state.isConnected) return;
    final String query = rawQuery.trim();
    _set(state.copyWith(query: query, error: null));
    await _loadMessages(reset: true);
  }

  Future<void> clearSearch() => search('');

  Future<void> loadMore() async {
    if (!state.isConnected || state.isLoading || state.isLoadingMore) return;
    if (!state.hasMore) return;
    await _loadMessages(reset: false);
  }

  Future<void> refresh() async {
    if (!state.isConnected) return;
    try {
      final List<dynamic> results =
          await Future.wait<dynamic>(<Future<dynamic>>[
        _repo.getProfile(),
        _repo.listLabels(),
      ]);
      if (!ref.mounted || !state.isConnected) return;
      _set(state.copyWith(
        profile: results[0] as GmailProfile,
        labels: results[1] as List<MailLabel>,
      ));
    } on GmailApiException catch (error) {
      if (error.isUnauthorized) {
        _clearToken();
        _set(state.copyWith(
          status: GmailConnectionStatus.error,
          connectionError: error.message,
          isLoading: false,
          isLoadingMore: false,
        ));
        return;
      }
    } catch (_) {
      // Keep cached labels/profile; the message reload below reports errors.
    }
    await _loadMessages(reset: true);
  }

  Future<void> _loadMessages({required bool reset}) async {
    if (!state.isConnected) return;
    final int generation;
    if (reset) {
      generation = ++_loadGeneration;
      _set(state.copyWith(
        isLoading: true,
        isLoadingMore: false,
        error: null,
      ));
    } else {
      if (state.isLoadingMore || !state.hasMore) return;
      generation = _loadGeneration;
      _set(state.copyWith(isLoadingMore: true, error: null));
    }

    final MailFolder folder = state.folder;
    final String? labelId = state.labelId;
    final String query = state.query;
    final String? pageToken = reset ? null : state.nextPageToken;

    try {
      final MailPage page;
      if (folder == MailFolder.drafts) {
        page = await _repo.listDrafts(
          pageToken: pageToken,
          query: query,
        );
      } else {
        page = await _repo.listMessages(
          folder: folder,
          labelId: labelId,
          query: query,
          pageToken: pageToken,
        );
      }
      if (!ref.mounted || generation != _loadGeneration) return;
      final List<EmailMessage> messages = reset
          ? page.messages
          : <EmailMessage>[...state.messages, ...page.messages];
      _set(state.copyWith(
        messages: messages,
        nextPageToken: page.nextPageToken,
        isLoading: false,
        isLoadingMore: false,
        error: null,
      ));
    } on GmailApiException catch (error) {
      if (!ref.mounted || generation != _loadGeneration) return;
      if (error.isUnauthorized) {
        _clearToken();
        _set(state.copyWith(
          status: GmailConnectionStatus.error,
          connectionError: error.message,
          isLoading: false,
          isLoadingMore: false,
        ));
        return;
      }
      _set(state.copyWith(
        isLoading: false,
        isLoadingMore: false,
        error: error.message,
      ));
    } on AppException catch (error) {
      if (!ref.mounted || generation != _loadGeneration) return;
      _set(state.copyWith(
        isLoading: false,
        isLoadingMore: false,
        error: error.message,
      ));
    } catch (_) {
      if (!ref.mounted || generation != _loadGeneration) return;
      _set(state.copyWith(
        isLoading: false,
        isLoadingMore: false,
        error: 'Could not load emails. Please try again.',
      ));
    }
  }

  // ---------------------------------------------------------------------------
  // Message detail & mutations
  // ---------------------------------------------------------------------------

  Future<EmailMessage> fetchMessage(
    String id, {
    MailFolder? folderOverride,
  }) async {
    if (!state.isConnected) {
      // A deep link to an email while Gmail is not connected should explain
      // the problem without turning an unconnected account into an error.
      if (state.status == GmailConnectionStatus.error) {
        throw GmailAuthException(
          state.connectionError ??
              'Gmail access expired. Reconnect Gmail to continue.',
          debugDetail: 'gmail-not-connected',
        );
      }
      throw const GmailAuthException(
        'Gmail is not connected. Connect Gmail to view this email.',
        debugDetail: 'gmail-not-connected',
      );
    }
    try {
      return await _repo.getMessage(
        id,
        folderOverride: folderOverride ?? state.folder,
      );
    } on GmailApiException catch (error) {
      if (error.isUnauthorized) {
        _clearToken();
        _set(state.copyWith(
          status: GmailConnectionStatus.error,
          connectionError: error.message,
          messages: const <EmailMessage>[],
          isLoading: false,
        ));
      }
      rethrow;
    }
  }

  EmailMessage _currentMessage(EmailMessage fallback) {
    for (final EmailMessage message in state.messages) {
      if (message.id == fallback.id) return message;
    }
    return fallback;
  }

  void _applyUpdate(EmailMessage updated, {bool remove = false}) {
    final int index =
        state.messages.indexWhere((EmailMessage m) => m.id == updated.id);
    if (index == -1) return;
    final List<EmailMessage> list = List<EmailMessage>.of(state.messages);
    if (remove) {
      list.removeAt(index);
    } else {
      list[index] = updated;
    }
    _set(state.copyWith(messages: list));
  }

  Future<String?> setRead(String id, bool read,
      {EmailMessage? fallback}) async {
    if (!state.isConnected) return 'Connect Gmail to update this email.';
    EmailMessage? local = fallback;
    for (final EmailMessage message in state.messages) {
      if (message.id == id) {
        local = message;
        break;
      }
    }
    if (local != null && local.isRead == read) return null;
    try {
      await _repo.modifyMessage(
        id,
        addLabelIds: read ? const <String>[] : const <String>['UNREAD'],
        removeLabelIds: read ? const <String>['UNREAD'] : const <String>[],
        threadHint: local?.threadId,
        folderOverride: state.folder,
      );
      if (local != null) {
        final Set<String> labels = local.labelIds.toSet();
        if (read) {
          labels.remove('UNREAD');
        } else {
          labels.add('UNREAD');
        }
        final EmailMessage updated =
            local.copyWith(labelIds: labels.toList(growable: false));
        final bool removeFromUnreadSearch =
            read && state.query.toLowerCase().contains('is:unread');
        _applyUpdate(updated, remove: removeFromUnreadSearch);
      }
      _refreshLabelsQuietly();
      return null;
    } on AppException catch (error) {
      return _actionError(error);
    } catch (_) {
      return 'Could not update this email. Please try again.';
    }
  }

  Future<String?> toggleStar(EmailMessage message) async {
    if (!state.isConnected) return 'Connect Gmail to update this email.';
    final EmailMessage current = _currentMessage(message);
    final bool makeStarred = !current.isStarred;
    try {
      await _repo.modifyMessage(
        current.id,
        addLabelIds: makeStarred ? const <String>['STARRED'] : const <String>[],
        removeLabelIds:
            makeStarred ? const <String>[] : const <String>['STARRED'],
        threadHint: current.threadId,
        folderOverride: state.folder,
      );
      final Set<String> labels = current.labelIds.toSet();
      if (makeStarred) {
        labels.add('STARRED');
      } else {
        labels.remove('STARRED');
      }
      final EmailMessage updated =
          current.copyWith(labelIds: labels.toList(growable: false));
      final bool removeFromStarred =
          !makeStarred && state.folder == MailFolder.starred;
      _applyUpdate(updated, remove: removeFromStarred);
      _refreshLabelsQuietly();
      return null;
    } on AppException catch (error) {
      return _actionError(error);
    } catch (_) {
      return 'Could not update this email. Please try again.';
    }
  }

  Future<String?> archive(EmailMessage message) async {
    if (!state.isConnected) return 'Connect Gmail to update this email.';
    final EmailMessage current = _currentMessage(message);
    try {
      await _repo.modifyMessage(
        current.id,
        removeLabelIds: const <String>['INBOX'],
        threadHint: current.threadId,
        folderOverride: state.folder,
      );
      final Set<String> labels = current.labelIds.toSet()..remove('INBOX');
      final EmailMessage updated =
          current.copyWith(labelIds: labels.toList(growable: false));
      _applyUpdate(updated, remove: state.folder == MailFolder.inbox);
      _logActivity(
        action: 'email_archived',
        entityType: 'email',
        entityId: current.id,
        description: 'Archived "${current.displaySubject}"',
      );
      _refreshLabelsQuietly();
      return null;
    } on AppException catch (error) {
      return _actionError(error);
    } catch (_) {
      return 'Could not archive this email. Please try again.';
    }
  }

  Future<String?> trash(EmailMessage message) async {
    if (!state.isConnected) return 'Connect Gmail to update this email.';
    final EmailMessage current = _currentMessage(message);
    try {
      await _repo.trashMessage(current.id);
      final Set<String> labels = current.labelIds.toSet()
        ..remove('INBOX')
        ..add('TRASH');
      final EmailMessage updated =
          current.copyWith(labelIds: labels.toList(growable: false));
      _applyUpdate(updated, remove: state.folder != MailFolder.trash);
      _logActivity(
        action: 'email_trashed',
        entityType: 'email',
        entityId: current.id,
        description: 'Moved "${current.displaySubject}" to Bin',
      );
      _refreshLabelsQuietly();
      return null;
    } on AppException catch (error) {
      return _actionError(error);
    } catch (_) {
      return 'Could not move this email to Bin. Please try again.';
    }
  }

  Future<String?> untrash(EmailMessage message) async {
    if (!state.isConnected) return 'Connect Gmail to update this email.';
    final EmailMessage current = _currentMessage(message);
    try {
      await _repo.untrashMessage(current.id);
      final Set<String> labels = current.labelIds.toSet()
        ..remove('TRASH')
        ..add('INBOX');
      final EmailMessage updated =
          current.copyWith(labelIds: labels.toList(growable: false));
      _applyUpdate(updated, remove: state.folder == MailFolder.trash);
      _logActivity(
        action: 'email_restored',
        entityType: 'email',
        entityId: current.id,
        description: 'Restored "${current.displaySubject}" from Bin',
      );
      _refreshLabelsQuietly();
      return null;
    } on AppException catch (error) {
      return _actionError(error);
    } catch (_) {
      return 'Could not restore this email. Please try again.';
    }
  }

  Future<String?> deleteForever(EmailMessage message) async {
    if (!state.isConnected) return 'Connect Gmail to update this email.';
    final EmailMessage current = _currentMessage(message);
    try {
      await _repo.deleteMessage(current.id);
      _applyUpdate(current, remove: true);
      _logActivity(
        action: 'email_deleted',
        entityType: 'email',
        entityId: current.id,
        description: 'Permanently deleted "${current.displaySubject}"',
      );
      _refreshLabelsQuietly();
      return null;
    } on AppException catch (error) {
      return _actionError(error);
    } catch (_) {
      return 'Could not delete this email. Please try again.';
    }
  }

  Future<Uint8List> fetchAttachment({
    required String messageId,
    required String attachmentId,
  }) async {
    try {
      return await _repo.getAttachment(
        messageId: messageId,
        attachmentId: attachmentId,
      );
    } on GmailApiException catch (error) {
      _actionError(error);
      rethrow;
    }
  }

  /// Called by controllers that share the Gmail token (for example Compose)
  /// when the API reports an expired or revoked authorization.
  void handleExternalFailure(Object error) {
    if (error is GmailApiException && error.isUnauthorized) {
      _actionError(error);
    }
  }

  String _actionError(AppException error) {
    if (error is GmailApiException && error.isUnauthorized) {
      _clearToken();
      _set(state.copyWith(
        status: GmailConnectionStatus.error,
        connectionError: error.message,
        messages: const <EmailMessage>[],
        isLoading: false,
        isLoadingMore: false,
      ));
    }
    return error.message;
  }

  Future<void> _refreshLabelsQuietly() async {
    if (!state.isConnected) return;
    try {
      final List<MailLabel> labels = await _repo.listLabels();
      if (!ref.mounted || !state.isConnected) return;
      _set(state.copyWith(labels: labels));
    } catch (_) {
      // Non-critical: counts refresh on the next pull-to-refresh.
    }
  }
}

final NotifierProvider<GmailController, GmailState> gmailControllerProvider =
    NotifierProvider<GmailController, GmailState>(GmailController.new);
