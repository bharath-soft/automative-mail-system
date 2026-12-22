// Minimal Supabase REST / Auth helper using the service role key inside Edge
// Functions only. Secrets are read from the function environment and never
// logged or returned to clients.

import { ApiError, fetchWithTimeout } from './http.ts';

export function requireEnv(name: string): string {
  const value = Deno.env.get(name);
  if (!value || !value.trim()) {
    throw new ApiError(500, `Server configuration is missing (${name}).`);
  }
  return value.trim();
}

function supabaseUrl(): string {
  return requireEnv('SUPABASE_URL').replace(/\/+$/, '');
}

function serviceHeaders(extra: Record<string, string> = {}): Record<string, string> {
  const serviceKey = requireEnv('SUPABASE_SERVICE_ROLE_KEY');
  return {
    apikey: serviceKey,
    Authorization: `Bearer ${serviceKey}`,
    Accept: 'application/json',
    ...extra,
  };
}

export interface AuthenticatedUser {
  id: string;
  email: string;
}

/**
 * Validates the signed-in user's Supabase access token with GoTrue and returns
 * the trusted user id. The user's JWT is never trusted without verification.
 */
export async function requireUser(req: Request): Promise<AuthenticatedUser> {
  const header = req.headers.get('Authorization') ?? '';
  const token = header.replace(/^Bearer\s+/i, '').trim();
  if (!token) {
    throw new ApiError(401, 'Sign in is required.', { code: 'unauthorized' });
  }
  const anonKey =
    Deno.env.get('SUPABASE_ANON_KEY') ?? requireEnv('SUPABASE_SERVICE_ROLE_KEY');
  let res: Response;
  try {
    res = await fetchWithTimeout(
      `${supabaseUrl()}/auth/v1/user`,
      {
        method: 'GET',
        headers: {
          Authorization: `Bearer ${token}`,
          apikey: anonKey,
          Accept: 'application/json',
        },
      },
      15000,
    );
  } catch {
    throw new ApiError(502, 'Could not verify your session. Please try again.');
  }
  if (!res.ok) {
    throw new ApiError(401, 'Your session has expired. Please sign in again.', {
      code: 'unauthorized',
    });
  }
  const user = (await res.json()) as { id?: string; email?: string };
  if (!user?.id) {
    throw new ApiError(401, 'Your session has expired. Please sign in again.', {
      code: 'unauthorized',
    });
  }
  return { id: user.id, email: String(user.email ?? '') };
}

export interface RestOptions {
  method?: 'GET' | 'POST' | 'PATCH' | 'DELETE';
  body?: unknown;
  prefer?: string;
  timeoutMs?: number;
}

/** Calls the Supabase PostgREST API with the service role key. */
export async function rest<T = unknown>(
  path: string,
  options: RestOptions = {},
): Promise<T> {
  const headers = serviceHeaders();
  if (options.body !== undefined) {
    headers['Content-Type'] = 'application/json';
  }
  if (options.prefer) headers['Prefer'] = options.prefer;
  let res: Response;
  try {
    res = await fetchWithTimeout(
      `${supabaseUrl()}/rest/v1/${path.replace(/^\/+/, '')}`,
      {
        method: options.method ?? 'GET',
        headers,
        body: options.body === undefined ? undefined : JSON.stringify(options.body),
      },
      options.timeoutMs ?? 20000,
    );
  } catch (error) {
    throw new ApiError(502, 'Database request failed. Please try again.', {
      details: error instanceof Error ? error.name : 'network',
    });
  }
  const text = await res.text();
  if (!res.ok) {
    let detail = text.slice(0, 300);
    try {
      const parsed = JSON.parse(text) as { message?: string; code?: string };
      if (parsed?.message) detail = parsed.message;
    } catch {
      // Keep the truncated body.
    }
    throw new ApiError(
      res.status === 409 ? 409 : res.status >= 500 ? 502 : res.status,
      res.status === 409
        ? 'This record already exists.'
        : 'A server request failed. Please try again.',
      { details: detail },
    );
  }
  if (!text.trim()) return undefined as T;
  try {
    return JSON.parse(text) as T;
  } catch {
    return text as T;
  }
}

/** Calls a Postgres function exposed through PostgREST. */
export async function rpc<T = unknown>(
  functionName: string,
  args: Record<string, unknown> = {},
  options: { timeoutMs?: number } = {},
): Promise<T> {
  return rest<T>(`rpc/${functionName}`, {
    method: 'POST',
    body: args,
    timeoutMs: options.timeoutMs,
  });
}

export function eqFilter(value: string): string {
  return `eq.${encodeURIComponent(value)}`;
}
