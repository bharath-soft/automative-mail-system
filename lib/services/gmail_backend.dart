import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../core/errors/app_exception.dart';
import 'google_auth_service.dart';

/// Short-lived Gmail access granted by the AutoMail backend broker.
class GmailTokenResult {
  const GmailTokenResult({
    required this.accessToken,
    required this.email,
    required this.expiresIn,
  });

  final String accessToken;
  final String email;
  final int expiresIn;
}

/// Server-backed Gmail authorization broker.
///
/// The Flutter client never sees the OAuth client secret or the stored Gmail
/// refresh token. It sends the one-time Google authorization code to the
/// `gmail-connect` Edge Function, receives a short-lived access token in
/// memory, and asks `gmail-token` for a new short-lived token later.
abstract class GmailBackend {
  /// Runs the interactive Google consent flow and stores the refresh token
  /// server-side. Returns `null` when the user does not grant access.
  Future<GmailTokenResult?> authorize();

  /// Restores an existing server-side Gmail credential without user
  /// interaction. Returns `null` when this user has not connected Gmail.
  Future<GmailTokenResult?> restore();

  /// Deletes the server-side credential and revokes it with Google.
  Future<void> disconnect();
}

class SupabaseGmailBackend implements GmailBackend {
  SupabaseGmailBackend({
    required SupabaseClient client,
    required GoogleAuthService googleAuth,
  })  : _client = client,
        _googleAuth = googleAuth;

  final SupabaseClient _client;
  final GoogleAuthService _googleAuth;

  @override
  Future<GmailTokenResult?> authorize() async {
    final String? code = await _googleAuth.requestGmailServerAuthCode();
    if (code == null || code.isEmpty) return null;
    try {
      final FunctionResponse response = await _client.functions.invoke(
        'gmail-connect',
        body: <String, dynamic>{'serverAuthCode': code},
      );
      return _parseTokenResponse(response.data, fallbackEmail: '');
    } on FunctionException catch (error) {
      throw _mapFunctionError(error, fallback: 'Could not connect Gmail.');
    } on GmailAuthException {
      rethrow;
    } catch (_) {
      throw const GmailAuthException(
        'Could not reach AutoMail to connect Gmail. Check your connection and try again.',
        debugDetail: 'gmail-connect-network',
      );
    }
  }

  @override
  Future<GmailTokenResult?> restore() async {
    try {
      final FunctionResponse response = await _client.functions.invoke(
        'gmail-token',
        body: const <String, dynamic>{},
      );
      return _parseTokenResponse(response.data, fallbackEmail: '');
    } on FunctionException catch (error) {
      final Map<String, dynamic>? body = _errorBody(error);
      final String code = (body?['code'] ?? '').toString();
      if (error.status == 404 || code == 'not_connected') return null;
      throw _mapFunctionError(error, fallback: 'Could not restore Gmail.');
    } on GmailAuthException {
      rethrow;
    } catch (_) {
      throw const GmailAuthException(
        'Could not reach AutoMail to restore Gmail. Check your connection and try again.',
        debugDetail: 'gmail-token-network',
      );
    }
  }

  @override
  Future<void> disconnect() async {
    try {
      await _client.functions.invoke(
        'gmail-disconnect',
        body: const <String, dynamic>{},
      );
    } catch (_) {
      // Local disconnect still succeeds; the user can retry server cleanup.
    }
  }

  GmailTokenResult _parseTokenResponse(
    dynamic data, {
    required String fallbackEmail,
  }) {
    if (data is! Map) {
      throw const GmailAuthException(
        'Could not connect Gmail. Please try again.',
        debugDetail: 'gmail-invalid-response',
      );
    }
    final Map<dynamic, dynamic> map = data;
    final String accessToken = (map['accessToken'] ?? '').toString().trim();
    if (accessToken.isEmpty) {
      throw const GmailAuthException(
        'Could not connect Gmail. Please try again.',
        debugDetail: 'gmail-missing-access-token',
      );
    }
    final int parsedExpires = int.tryParse(
          (map['expiresIn'] ?? '3600').toString(),
        ) ??
        3600;
    return GmailTokenResult(
      accessToken: accessToken,
      email: (map['email'] ?? fallbackEmail).toString(),
      expiresIn: parsedExpires,
    );
  }

  Map<String, dynamic>? _errorBody(FunctionException error) {
    final dynamic details = error.details;
    if (details is Map) {
      return Map<String, dynamic>.from(details);
    }
    if (details is String && details.trim().isNotEmpty) {
      try {
        final dynamic decoded = _decodeJson(details);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {
        // Fall through to no structured body.
      }
    }
    return null;
  }

  GmailAuthException _mapFunctionError(
    FunctionException error, {
    required String fallback,
  }) {
    final Map<String, dynamic>? body = _errorBody(error);
    final dynamic messageValue = body?['error'] ?? body?['message'];
    String message = messageValue is String ? messageValue.trim() : '';
    if (message.isEmpty && error.details is String) {
      message = (error.details as String).trim();
    }
    if (message.isEmpty || message.length > 300) {
      message = '$fallback Please try again.';
    }
    String code = (body?['code'] ?? '').toString();
    if (code.isEmpty && error.reasonPhrase != null) {
      code = error.reasonPhrase!.trim();
    }
    if (error.status == 409 && code == 'refresh_token_missing') {
      return GmailAuthException(
        message,
        debugDetail: 'gmail-refresh-token-missing',
      );
    }
    if (error.status == 409 || code == 'reconnect_required') {
      return GmailAuthException(
        message,
        debugDetail: 'gmail-reconnect-required',
      );
    }
    if (error.status == 0) {
      return const GmailAuthException(
        'Could not reach AutoMail. Check your internet connection and try again.',
        debugDetail: 'gmail-backend-network',
      );
    }
    if (error.status == 401) {
      return const GmailAuthException(
        'Your session has expired. Please sign in again.',
        debugDetail: 'gmail-session-expired',
      );
    }
    if (error.status >= 500) {
      return GmailAuthException(
        message,
        debugDetail: 'gmail-backend-${error.status}',
      );
    }
    return GmailAuthException(
      message,
      debugDetail: 'gmail-backend-${error.status}',
    );
  }
}

dynamic _decodeJson(String value) => jsonDecode(value);
