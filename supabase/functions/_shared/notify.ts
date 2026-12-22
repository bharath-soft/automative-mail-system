// Notification record creation + optional Firebase Cloud Messaging delivery.
//
// FCM is optional: when FCM_SERVICE_ACCOUNT_JSON is not configured the engine
// still stores in-app notifications and skips push delivery.

import {
  base64UrlEncodeUtf8,
  isNotificationCategoryEnabled,
  isWithinQuietHours,
  NotificationPrefsLike,
  truncateText,
} from './engine_logic.ts';
import { eqFilter, rest } from './supabase.ts';
import { fetchWithTimeout } from './http.ts';

export interface NotificationInput {
  type: 'new_email' | 'scheduled_email' | 'automation_activity' | 'system' | 'reminder' | 'automation_failed';
  title: string;
  body: string;
  actionRoute?: string | null;
  metadata?: Record<string, unknown>;
}

export interface NotificationRow {
  id: string;
  title: string;
  body: string;
  type: string;
  action_route?: string | null;
}

export const DEFAULT_PREFERENCES: NotificationPrefsLike = {
  new_email: true,
  scheduled_email: true,
  automation_activity: true,
  push_enabled: false,
  quiet_hours_start: null,
  quiet_hours_end: null,
  utc_offset_minutes: 0,
};

export async function fetchPreferences(userId: string): Promise<NotificationPrefsLike> {
  try {
    const rows = await rest<Array<Record<string, unknown>>>(
      `notification_preferences?user_id=${eqFilter(userId)}&select=*&limit=1`,
    );
    if (Array.isArray(rows) && rows.length) {
      return { ...DEFAULT_PREFERENCES, ...rows[0] } as NotificationPrefsLike;
    }
  } catch {
    // Fall back to safe defaults (in-app notifications on, push off).
  }
  return { ...DEFAULT_PREFERENCES };
}

interface ServiceAccount {
  client_email?: string;
  private_key?: string;
  project_id?: string;
  token_uri?: string;
}

interface FcmConfig {
  clientEmail: string;
  privateKey: string;
  projectId: string;
  tokenUri: string;
}

function loadFcmConfig(): FcmConfig | null {
  const raw = Deno.env.get('FCM_SERVICE_ACCOUNT_JSON');
  if (!raw || !raw.trim()) return null;
  try {
    const parsed = JSON.parse(raw) as ServiceAccount;
    if (!parsed.client_email || !parsed.private_key || !parsed.project_id) {
      return null;
    }
    return {
      clientEmail: parsed.client_email,
      privateKey: parsed.private_key,
      projectId: parsed.project_id,
      tokenUri: parsed.token_uri || 'https://oauth2.googleapis.com/token',
    };
  } catch {
    return null;
  }
}

let cachedAccessToken: { token: string; expiresAt: number } | null = null;

function pemToPkcs8(pem: string): Uint8Array {
  const cleaned = pem
    .replace(/-----BEGIN PRIVATE KEY-----/g, '')
    .replace(/-----END PRIVATE KEY-----/g, '')
    .replace(/\s+/g, '');
  const binary = atob(cleaned);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

async function getGoogleAccessToken(config: FcmConfig): Promise<string | null> {
  if (cachedAccessToken && cachedAccessToken.expiresAt > Date.now() + 60000) {
    return cachedAccessToken.token;
  }
  try {
    const now = Math.floor(Date.now() / 1000);
    const encoder = new TextEncoder();
    const header = base64UrlEncodeUtf8(JSON.stringify({ alg: 'RS256', typ: 'JWT' }));
    const payload = base64UrlEncodeUtf8(
      JSON.stringify({
        iss: config.clientEmail,
        scope: 'https://www.googleapis.com/auth/firebase.messaging',
        aud: config.tokenUri,
        iat: now,
        exp: now + 3600,
      }),
    );
    const signingInput = `${header}.${payload}`;
    const key = await crypto.subtle.importKey(
      'pkcs8',
      pemToPkcs8(config.privateKey),
      { name: 'RSASSA-PKCS1-v1_5', hash: 'SHA-256' },
      false,
      ['sign'],
    );
    const signature = new Uint8Array(
      await crypto.subtle.sign('RSASSA-PKCS1-v1_5', key, encoder.encode(signingInput)),
    );
    // The JWT signature is raw binary bytes, so base64url encode them directly.
    const binarySignature = btoa(String.fromCharCode(...signature))
      .replace(/\+/g, '-')
      .replace(/\//g, '_')
      .replace(/=+$/g, '');
    const jwt = `${signingInput}.${binarySignature}`;

    const res = await fetchWithTimeout(
      config.tokenUri,
      {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: new URLSearchParams({
          grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
          assertion: jwt,
        }).toString(),
      },
      15000,
    );
    if (!res.ok) return null;
    const json = (await res.json()) as { access_token?: string; expires_in?: number };
    if (!json.access_token) return null;
    cachedAccessToken = {
      token: json.access_token,
      expiresAt: Date.now() + (Number(json.expires_in ?? 3600) || 3600) * 1000,
    };
    return cachedAccessToken.token;
  } catch {
    return null;
  }
}

async function sendFcmToToken(
  config: FcmConfig,
  accessToken: string,
  deviceToken: string,
  notification: NotificationRow,
  route: string | null,
): Promise<'ok' | 'invalid' | 'error'> {
  const data: Record<string, string> = {
    type: String(notification.type ?? 'system'),
    notificationId: String(notification.id ?? ''),
  };
  if (route) data['route'] = route;
  const message: Record<string, unknown> = {
    token: deviceToken,
    notification: {
      title: truncateText(notification.title, 120),
      body: truncateText(notification.body, 240),
    },
    data,
    android: {
      priority: 'high',
      notification: {
        channel_id: 'automail_notifications',
        sound: 'default',
      },
    },
    apns: {
      payload: { aps: { sound: 'default', badge: 1 } },
    },
  };
  if (route && /^https?:\/\//i.test(route)) {
    message['webpush'] = { fcm_options: { link: route } };
  }
  let res: Response;
  try {
    res = await fetchWithTimeout(
      `https://fcm.googleapis.com/v1/projects/${encodeURIComponent(config.projectId)}/messages:send`,
      {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${accessToken}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({ message }),
      },
      15000,
    );
  } catch {
    return 'error';
  }
  if (res.ok) return 'ok';
  const text = await res.text();
  if (
    res.status === 404 ||
    /UNREGISTERED|registration token is not a valid|InvalidRegistration/i.test(text)
  ) {
    return 'invalid';
  }
  return 'error';
}

/** Sends a high-priority push to all active devices for the user. Best effort. */
export async function sendPushToUser(
  userId: string,
  notification: NotificationRow,
  route: string | null,
): Promise<number> {
  const config = loadFcmConfig();
  if (!config) return 0;
  let accessToken: string | null = null;
  try {
    accessToken = await getGoogleAccessToken(config);
  } catch {
    accessToken = null;
  }
  if (!accessToken) return 0;
  let devices: Array<{ token?: string }> = [];
  try {
    devices = await rest<Array<{ token?: string }>>(
      `device_tokens?user_id=${eqFilter(userId)}&is_active=eq.true&select=token&limit=50`,
    );
  } catch {
    return 0;
  }
  let delivered = 0;
  for (const device of devices ?? []) {
    const token = String(device?.token ?? '').trim();
    if (!token) continue;
    const outcome = await sendFcmToToken(config, accessToken, token, notification, route);
    if (outcome === 'ok') {
      delivered++;
    } else if (outcome === 'invalid') {
      try {
        await rest(`device_tokens?token=${eqFilter(token)}`, {
          method: 'PATCH',
          body: { is_active: false },
          prefer: 'return=minimal',
        });
      } catch {
        // Ignore cleanup failures.
      }
    }
  }
  return delivered;
}

/**
 * Persists an in-app notification (respecting category preferences) and then
 * attempts push delivery outside quiet hours when push is enabled.
 */
export async function createNotification(
  userId: string,
  prefs: NotificationPrefsLike,
  input: NotificationInput,
  now: Date = new Date(),
): Promise<NotificationRow | null> {
  if (!isNotificationCategoryEnabled(prefs, input.type)) return null;
  const payload = {
    user_id: userId,
    type: input.type,
    title: truncateText(input.title, 180),
    body: truncateText(input.body, 600),
    action_route: input.actionRoute ?? null,
    metadata: input.metadata ?? {},
    is_read: false,
  };
  let rows: NotificationRow[] | undefined;
  try {
    rows = await rest<NotificationRow[]>('notifications', {
      method: 'POST',
      body: payload,
      prefer: 'return=representation',
    });
  } catch {
    return null;
  }
  const row = Array.isArray(rows) ? rows[0] : undefined;
  if (!row) return null;
  if (prefs.push_enabled === true && !isWithinQuietHours(prefs, now)) {
    try {
      await sendPushToUser(userId, row, input.actionRoute ?? null);
    } catch {
      // Push delivery must never fail the core automation action.
    }
  }
  return row;
}
