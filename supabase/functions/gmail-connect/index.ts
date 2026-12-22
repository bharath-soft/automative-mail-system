// gmail-connect: exchanges a Google authorization code (from GIS CodeClient
// popup) for tokens server-side, stores the refresh token in Supabase Vault via
// a service-role-only RPC and seeds the automation history cursor.

import {
  ApiError,
  errorMessage,
  jsonResponse,
  preflight,
  readJsonBody,
} from '../_shared/http.ts';
import {
  exchangeAuthCode,
  getGmailProfile,
  GmailServerError,
} from '../_shared/gmail.ts';
import { eqFilter, requireUser, rest, rpc } from '../_shared/supabase.ts';

function errorResponse(error: unknown): Response {
  if (error instanceof ApiError) {
    return jsonResponse({ error: error.message, code: error.code }, error.status);
  }
  if (error instanceof GmailServerError) {
    const status = error.code === 'invalid_grant' ? 409 : error.status >= 500 ? 502 : 400;
    return jsonResponse(
      { error: error.message, code: error.code || 'gmail_error' },
      status,
    );
  }
  return jsonResponse(
    { error: errorMessage(error, 'Could not connect Gmail. Please try again.') },
    500,
  );
}

Deno.serve(async (req: Request) => {
  const preflightResponse = preflight(req);
  if (preflightResponse) return preflightResponse;
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed.' }, 405);
  }

  try {
    const user = await requireUser(req);
    const body = await readJsonBody(req);
    const code = String(body['serverAuthCode'] ?? body['code'] ?? '').trim();
    if (!code || code.length > 4096) {
      throw new ApiError(400, 'Google authorization code is missing.', {
        code: 'missing_code',
      });
    }

    const tokens = await exchangeAuthCode(code);
    if (!tokens.refreshToken) {
      // If a previous connection already stored a refresh token, reuse it.
      const existing = await rpc<Array<{ refresh_token?: string }>>(
        'get_gmail_refresh_token',
        { p_user_id: user.id },
      );
      if (!existing?.length || !existing[0]?.refresh_token) {
        throw new ApiError(
          409,
          'Google did not grant long-lived Gmail access. Remove AutoMail from your Google Account permissions and connect again.',
          { code: 'refresh_token_missing' },
        );
      }
    }

    const profile = await getGmailProfile(tokens.accessToken);
    if (!profile.emailAddress) {
      throw new ApiError(502, 'Could not read the Gmail account profile. Please try again.');
    }

    let refreshToken = tokens.refreshToken;
    if (!refreshToken) {
      const existing = await rpc<Array<{ refresh_token?: string }>>(
        'get_gmail_refresh_token',
        { p_user_id: user.id },
      );
      refreshToken = String(existing?.[0]?.refresh_token ?? '');
    }
    if (!refreshToken) {
      throw new ApiError(
        409,
        'Google did not grant long-lived Gmail access. Remove AutoMail from your Google Account permissions and connect again.',
        { code: 'refresh_token_missing' },
      );
    }

    const accountId = await rpc<string>('store_gmail_credential', {
      p_user_id: user.id,
      p_email: profile.emailAddress,
      p_refresh_token: refreshToken,
    });

    // Seed the history cursor so the engine only processes mail that arrives
    // after this connection (never an existing backlog).
    try {
      await rest('automation_account_state?on_conflict=user_id', {
        method: 'POST',
        body: {
          user_id: user.id,
          account_id: typeof accountId === 'string' ? accountId : null,
          last_history_id: profile.historyId,
          last_polled_at: new Date().toISOString(),
          last_error: null,
        },
        prefer: 'resolution=merge-duplicates,return=minimal',
      });
    } catch {
      // The engine will seed the cursor on its first run if this fails.
    }

    // Reflect the latest connection time on the visible account metadata.
    try {
      await rest(
        `connected_accounts?user_id=${eqFilter(user.id)}&provider=eq.gmail`,
        {
          method: 'PATCH',
          body: {
            status: 'connected',
            last_synced_at: new Date().toISOString(),
            disconnected_at: null,
          },
          prefer: 'return=minimal',
        },
      );
    } catch {
      // Metadata is informational.
    }

    return jsonResponse({
      connected: true,
      email: profile.emailAddress,
      accessToken: tokens.accessToken,
      expiresIn: tokens.expiresIn,
    });
  } catch (error) {
    return errorResponse(error);
  }
});
