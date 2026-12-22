// Server-side Gmail REST helpers used by the Gmail broker and automation
// engine Edge Functions. Refresh tokens and access tokens never leave the
// server except the short-lived access token returned to the signed-in user's
// own authenticated session by `gmail-token`.

import { ApiError, fetchWithTimeout } from './http.ts';
import {
  base64EncodeUtf8,
  base64UrlEncodeBytes,
  buildGmailSendBody,
  OutgoingEmailInput,
} from './engine_logic.ts';

const GOOGLE_TOKEN_URL = 'https://oauth2.googleapis.com/token';
const GMAIL_API_BASE = 'https://gmail.googleapis.com/gmail/v1';

export class GmailServerError extends Error {
  status: number;
  code: string;
  reason: string;
  retryAfterSeconds: number | null;

  constructor(
    status: number,
    message: string,
    options: { code?: string; reason?: string; retryAfterSeconds?: number | null } = {},
  ) {
    super(message);
    this.name = 'GmailServerError';
    this.status = status;
    this.code = options.code ?? '';
    this.reason = options.reason ?? '';
    this.retryAfterSeconds = options.retryAfterSeconds ?? null;
  }
}

function clientCredentials(): { clientId: string; clientSecret: string } {
  const clientId =
    Deno.env.get('GOOGLE_OAUTH_CLIENT_ID') ??
    Deno.env.get('GMAIL_OAUTH_CLIENT_ID') ??
    '';
  const clientSecret =
    Deno.env.get('GOOGLE_OAUTH_CLIENT_SECRET') ??
    Deno.env.get('GMAIL_OAUTH_CLIENT_SECRET') ??
    '';
  if (!clientId.trim() || !clientSecret.trim()) {
    throw new GmailServerError(
      500,
      'Gmail authorization is not configured on the server.',
      { code: 'server_configuration' },
    );
  }
  return { clientId: clientId.trim(), clientSecret: clientSecret.trim() };
}

async function tokenEndpointRequest(
  params: Record<string, string>,
): Promise<Record<string, unknown>> {
  let res: Response;
  try {
    res = await fetchWithTimeout(
      GOOGLE_TOKEN_URL,
      {
        method: 'POST',
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          Accept: 'application/json',
        },
        body: new URLSearchParams(params).toString(),
      },
      20000,
    );
  } catch {
    throw new GmailServerError(
      503,
      'Could not reach Google. Check your connection and try again.',
      { code: 'network_error' },
    );
  }
  const text = await res.text();
  let json: Record<string, unknown> = {};
  try {
    json = (JSON.parse(text) as Record<string, unknown>) ?? {};
  } catch {
    json = {};
  }
  if (!res.ok) {
    const code = String(json['error'] ?? `http_${res.status}`);
    const description = String(json['error_description'] ?? '').slice(0, 240);
    const friendly =
      code === 'invalid_grant'
        ? 'Gmail access was revoked or expired. Please reconnect Gmail.'
        : code === 'invalid_client'
          ? 'Gmail authorization is not configured correctly on the server.'
          : description ||
            'Google rejected the authorization request. Please try again.';
    throw new GmailServerError(res.status === 400 || res.status === 401 ? res.status : 502, friendly, {
      code,
      reason: description,
      retryAfterSeconds: parseRetryAfter(res.headers.get('Retry-After')),
    });
  }
  return json;
}

function parseRetryAfter(value: string | null): number | null {
  if (!value) return null;
  const seconds = Number(value);
  return Number.isFinite(seconds) && seconds > 0 ? Math.min(seconds, 3600) : null;
}

/** Exchanges a one-time Google authorization code for tokens server-side. */
export async function exchangeAuthCode(
  code: string,
): Promise<{ accessToken: string; refreshToken: string | null; expiresIn: number }> {
  const { clientId, clientSecret } = clientCredentials();
  const baseParams: Record<string, string> = {
    code,
    client_id: clientId,
    client_secret: clientSecret,
    grant_type: 'authorization_code',
  };
  // GIS popup CodeClient flows complete via postMessage. Google accepts either
  // no redirect_uri or the literal `postmessage`; try both before giving up.
  let json: Record<string, unknown> | null = null;
  let lastError: unknown = null;
  for (const params of [baseParams, { ...baseParams, redirect_uri: 'postmessage' }]) {
    try {
      json = await tokenEndpointRequest(params);
      break;
    } catch (error) {
      lastError = error;
      if (
        error instanceof GmailServerError &&
        error.code === 'invalid_grant' &&
        !error.reason.toLowerCase().includes('redirect_uri')
      ) {
        throw error;
      }
    }
  }
  if (!json) {
    throw lastError instanceof Error
      ? lastError
      : new GmailServerError(502, 'Could not connect Gmail. Please try again.');
  }
  const accessToken = String(json['access_token'] ?? '');
  const refreshTokenRaw = json['refresh_token'];
  const refreshToken =
    typeof refreshTokenRaw === 'string' && refreshTokenRaw.trim()
      ? refreshTokenRaw.trim()
      : null;
  if (!accessToken) {
    throw new GmailServerError(502, 'Google did not return Gmail access. Please try again.');
  }
  return {
    accessToken,
    refreshToken,
    expiresIn: Number(json['expires_in'] ?? 3600) || 3600,
  };
}

/** Mints a fresh short-lived Gmail access token from a stored refresh token. */
export async function refreshAccessToken(refreshToken: string): Promise<{
  accessToken: string;
  expiresIn: number;
}> {
  const { clientId, clientSecret } = clientCredentials();
  const json = await tokenEndpointRequest({
    refresh_token: refreshToken,
    client_id: clientId,
    client_secret: clientSecret,
    grant_type: 'refresh_token',
  });
  const accessToken = String(json['access_token'] ?? '');
  if (!accessToken) {
    throw new GmailServerError(502, 'Google did not return Gmail access. Please reconnect Gmail.');
  }
  return {
    accessToken,
    expiresIn: Number(json['expires_in'] ?? 3600) || 3600,
  };
}

/** Revokes a Google refresh token (best effort, used on disconnect). */
export async function revokeGoogleToken(token: string): Promise<void> {
  try {
    await fetchWithTimeout(
      `https://oauth2.googleapis.com/revoke?token=${encodeURIComponent(token)}`,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
      },
      10000,
    );
  } catch {
    // Revocation is best effort; the stored token is already deleted.
  }
}

interface GmailRequestOptions {
  method?: 'GET' | 'POST' | 'PUT' | 'DELETE';
  body?: unknown;
  timeoutMs?: number;
}

export async function gmailRequest<T = Record<string, unknown>>(
  accessToken: string,
  path: string,
  options: GmailRequestOptions = {},
): Promise<T> {
  const headers: Record<string, string> = {
    Authorization: `Bearer ${accessToken}`,
    Accept: 'application/json',
  };
  if (options.body !== undefined) headers['Content-Type'] = 'application/json';
  let res: Response;
  try {
    res = await fetchWithTimeout(
      `${GMAIL_API_BASE}${path}`,
      {
        method: options.method ?? 'GET',
        headers,
        body: options.body === undefined ? undefined : JSON.stringify(options.body),
      },
      options.timeoutMs ?? 25000,
    );
  } catch (error) {
    if (error instanceof Error && error.name === 'AbortError') {
      throw new GmailServerError(504, 'Gmail request timed out. Please try again.', {
        code: 'timeout',
      });
    }
    throw new GmailServerError(
      503,
      'Could not reach Gmail. Check your connection and try again.',
      { code: 'network_error' },
    );
  }
  const text = await res.text();
  let json: Record<string, unknown> = {};
  if (text.trim()) {
    try {
      json = (JSON.parse(text) as Record<string, unknown>) ?? {};
    } catch {
      json = {};
    }
  }
  if (!res.ok) {
    const err = (json['error'] as Record<string, unknown> | string | undefined) ?? {};
    if (typeof err === 'string') {
      throw new GmailServerError(res.status, 'Gmail request failed.', {
        code: err,
        retryAfterSeconds: parseRetryAfter(res.headers.get('Retry-After')),
      });
    }
    const errors = Array.isArray(err['errors'])
      ? (err['errors'] as Array<Record<string, unknown>>)
      : [];
    const reason = String(errors[0]?.['reason'] ?? err['status'] ?? '');
    const status = Number(err['code'] ?? res.status) || res.status;
    const rawMessage = String(err['message'] ?? `Gmail request failed (${status}).`);
    const friendly =
      status === 401
        ? 'Gmail authorization expired. Please reconnect Gmail.'
        : status === 403 && /rate|quota/i.test(rawMessage)
          ? 'Gmail rate limit reached. Please try again shortly.'
          : status === 404
            ? 'This email is no longer available in Gmail.'
            : /invalid label/i.test(rawMessage)
              ? 'A selected Gmail label is not available.'
              : status === 429
                ? 'Gmail rate limit reached. Please try again shortly.'
                : 'Gmail request failed. Please try again.';
    throw new GmailServerError(status >= 500 ? 502 : status, friendly, {
      code: String(err['status'] ?? status),
      reason: reason || rawMessage.slice(0, 200),
      retryAfterSeconds: parseRetryAfter(res.headers.get('Retry-After')),
    });
  }
  return json as T;
}

export interface GmailProfile {
  emailAddress: string;
  messagesTotal: number;
  threadsTotal: number;
  historyId: string;
}

export async function getGmailProfile(accessToken: string): Promise<GmailProfile> {
  const json = await gmailRequest<Record<string, unknown>>(
    accessToken,
    '/users/me/profile',
  );
  return {
    emailAddress: String(json['emailAddress'] ?? ''),
    messagesTotal: Number(json['messagesTotal'] ?? 0) || 0,
    threadsTotal: Number(json['threadsTotal'] ?? 0) || 0,
    historyId: String(json['historyId'] ?? ''),
  };
}

export interface GmailHeader {
  name?: string;
  value?: string;
}

export interface GmailPayloadPart {
  partId?: string;
  mimeType?: string;
  filename?: string;
  headers?: GmailHeader[];
  body?: { size?: number; data?: string; attachmentId?: string };
  parts?: GmailPayloadPart[];
}

export interface GmailMessageResource {
  id?: string;
  threadId?: string;
  labelIds?: string[];
  snippet?: string;
  historyId?: string;
  internalDate?: string;
  payload?: GmailPayloadPart;
  sizeEstimate?: number;
}

export interface GmailLabel {
  id?: string;
  name?: string;
  type?: string;
}

export interface GmailHistoryEntry {
  id?: string;
  messagesAdded?: Array<{ message?: GmailMessageResource }>;
}

export async function getMessageFull(
  accessToken: string,
  messageId: string,
): Promise<GmailMessageResource> {
  return gmailRequest<GmailMessageResource>(
    accessToken,
    `/users/me/messages/${encodeURIComponent(messageId)}?format=full`,
  );
}

export async function getMessageMetadata(
  accessToken: string,
  messageId: string,
): Promise<GmailMessageResource> {
  return gmailRequest<GmailMessageResource>(
    accessToken,
    `/users/me/messages/${encodeURIComponent(messageId)}?format=metadata&metadataHeaders=From&metadataHeaders=To&metadataHeaders=Subject&metadataHeaders=Date&metadataHeaders=Message-ID`,
  );
}

export async function listLabels(accessToken: string): Promise<GmailLabel[]> {
  const json = await gmailRequest<{ labels?: GmailLabel[] }>(
    accessToken,
    '/users/me/labels',
  );
  return Array.isArray(json.labels) ? json.labels : [];
}

export async function createLabel(accessToken: string, name: string): Promise<GmailLabel> {
  const json = await gmailRequest<GmailLabel>(accessToken, '/users/me/labels', {
    method: 'POST',
    body: {
      name,
      labelListVisibility: 'labelShow',
      messageListVisibility: 'show',
    },
  });
  return json;
}

export interface GmailHistoryResponse {
  history?: GmailHistoryEntry[];
  nextPageToken?: string;
  historyId?: string;
}

export async function listHistory(
  accessToken: string,
  startHistoryId: string,
  pageToken?: string,
): Promise<GmailHistoryResponse> {
  const params = new URLSearchParams({
    startHistoryId,
    historyTypes: 'messageAdded',
    labelId: 'INBOX',
    maxResults: '50',
  });
  if (pageToken) params.set('pageToken', pageToken);
  return gmailRequest<GmailHistoryResponse>(
    accessToken,
    `/users/me/history?${params.toString()}`,
  );
}

export async function modifyMessageLabels(
  accessToken: string,
  messageId: string,
  addLabelIds: string[],
  removeLabelIds: string[],
): Promise<void> {
  const body: Record<string, string[]> = {};
  if (addLabelIds.length) body['addLabelIds'] = addLabelIds;
  if (removeLabelIds.length) body['removeLabelIds'] = removeLabelIds;
  if (!Object.keys(body).length) return;
  await gmailRequest(
    accessToken,
    `/users/me/messages/${encodeURIComponent(messageId)}/modify`,
    { method: 'POST', body },
  );
}

export async function sendGmailMessage(
  accessToken: string,
  input: OutgoingEmailInput,
): Promise<{ id: string; threadId: string }> {
  const body = buildGmailSendBody(input);
  const json = await gmailRequest<{ id?: string; threadId?: string }>(
    accessToken,
    '/users/me/messages/send',
    { method: 'POST', body },
  );
  return {
    id: String(json.id ?? ''),
    threadId: String(json.threadId ?? input.threadId ?? ''),
  };
}

/** Decodes Gmail's base64url body data to UTF-8 text. */
export function decodeGmailBase64Url(data: string): string {
  try {
    const cleaned = data.replace(/-/g, '+').replace(/_/g, '/');
    const padded = cleaned + '='.repeat((4 - (cleaned.length % 4)) % 4);
    const binary = atob(padded);
    const bytes = new Uint8Array(binary.length);
    for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
    return new TextDecoder('utf-8', { fatal: false }).decode(bytes);
  } catch {
    return '';
  }
}

export { base64EncodeUtf8, base64UrlEncodeBytes };
