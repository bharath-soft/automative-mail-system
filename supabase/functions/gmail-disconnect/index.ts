// gmail-disconnect: deletes the stored Gmail refresh token from Vault, marks
// the account disconnected and best-effort revokes the token with Google.

import {
  ApiError,
  errorMessage,
  jsonResponse,
  preflight,
} from '../_shared/http.ts';
import { revokeGoogleToken } from '../_shared/gmail.ts';
import { eqFilter, requireUser, rest, rpc } from '../_shared/supabase.ts';

Deno.serve(async (req: Request) => {
  const preflightResponse = preflight(req);
  if (preflightResponse) return preflightResponse;
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed.' }, 405);
  }

  try {
    const user = await requireUser(req);
    let revoked: Array<{ email?: string; refresh_token?: string }> = [];
    try {
      revoked = await rpc<Array<{ email?: string; refresh_token?: string }>>(
        'delete_gmail_credential',
        { p_user_id: user.id },
      );
    } catch (error) {
      if (!(error instanceof ApiError && error.status === 404)) throw error;
    }
    const token = Array.isArray(revoked) ? revoked[0]?.refresh_token : undefined;
    if (token) {
      await revokeGoogleToken(token);
    }
    try {
      await rest(`automation_account_state?user_id=${eqFilter(user.id)}`, {
        method: 'DELETE',
        prefer: 'return=minimal',
      });
    } catch {
      // Best effort cleanup.
    }
    return jsonResponse({ disconnected: true });
  } catch (error) {
    if (error instanceof ApiError) {
      return jsonResponse({ error: error.message, code: error.code }, error.status);
    }
    return jsonResponse(
      { error: errorMessage(error, 'Could not disconnect Gmail. Please try again.') },
      500,
    );
  }
});
