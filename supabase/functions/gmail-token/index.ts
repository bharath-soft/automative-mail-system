// gmail-token: mints a short-lived Gmail access token for the signed-in user
// from the refresh token stored in Supabase Vault. The refresh token never
// leaves the server.

import {
  ApiError,
  errorMessage,
  jsonResponse,
  preflight,
} from '../_shared/http.ts';
import { refreshAccessToken, GmailServerError } from '../_shared/gmail.ts';
import { eqFilter, requireUser, rest, rpc } from '../_shared/supabase.ts';

Deno.serve(async (req: Request) => {
  const preflightResponse = preflight(req);
  if (preflightResponse) return preflightResponse;
  if (req.method !== 'POST' && req.method !== 'GET') {
    return jsonResponse({ error: 'Method not allowed.' }, 405);
  }

  try {
    const user = await requireUser(req);
    const rows = await rpc<
      Array<{ account_id?: string; email?: string; refresh_token?: string }>
    >('get_gmail_refresh_token', { p_user_id: user.id });
    const credential = Array.isArray(rows) ? rows[0] : undefined;
    if (!credential?.refresh_token) {
      return jsonResponse(
        {
          error: 'Connect Gmail to continue.',
          code: 'not_connected',
        },
        404,
      );
    }
    try {
      const token = await refreshAccessToken(credential.refresh_token);
      return jsonResponse({
        accessToken: token.accessToken,
        expiresIn: token.expiresIn,
        email: credential.email ?? '',
      });
    } catch (error) {
      if (error instanceof GmailServerError && error.code === 'invalid_grant') {
        try {
          await rest(
            `connected_accounts?user_id=${eqFilter(user.id)}&provider=eq.gmail`,
            {
              method: 'PATCH',
              body: {
                status: 'error',
                disconnected_at: new Date().toISOString(),
              },
              prefer: 'return=minimal',
            },
          );
        } catch {
          // Best effort metadata update.
        }
        return jsonResponse(
          {
            error: 'Gmail access was revoked or expired. Please reconnect Gmail.',
            code: 'reconnect_required',
          },
          409,
        );
      }
      throw error;
    }
  } catch (error) {
    if (error instanceof ApiError) {
      return jsonResponse({ error: error.message, code: error.code }, error.status);
    }
    if (error instanceof GmailServerError) {
      return jsonResponse(
        { error: error.message, code: error.code || 'gmail_error' },
        error.status >= 500 ? 502 : 400,
      );
    }
    return jsonResponse(
      { error: errorMessage(error, 'Could not refresh Gmail access. Please try again.') },
      500,
    );
  }
});
