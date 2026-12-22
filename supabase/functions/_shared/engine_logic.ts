// Pure automation-engine logic shared by the Edge Functions and Node tests.
// Keep this module free of Deno/Node-specific APIs so it can run in both.

export const MAX_SCHEDULED_EMAIL_ATTEMPTS = 3;
export const MAX_AUTO_REPLY_ATTEMPTS = 3;

export const ALL_CATEGORY_LABEL_IDS: string[] = [
  'CATEGORY_PERSONAL',
  'CATEGORY_SOCIAL',
  'CATEGORY_PROMOTIONS',
  'CATEGORY_FORUMS',
  'CATEGORY_UPDATES',
];

export interface ParsedAddress {
  name: string;
  email: string;
}

export interface RuleConditions {
  from_contains: string;
  subject_contains: string;
  senders: string[];
  subject_keywords: string[];
  message_keywords: string[];
  labels: string[];
  exclude_labels: string[];
  has_attachment: boolean | null;
}

export interface IncomingMessage {
  senderEmail: string;
  senderName: string;
  fromHeader: string;
  subject: string;
  snippet: string;
  bodyText?: string;
  labelIds: string[];
  labelNames?: string[];
  headers: Record<string, string>;
  hasAttachment?: boolean;
}

export interface NormalizedRuleActions {
  addLabel: string;
  category: string;
  markRead: boolean;
  archive: boolean;
  star: boolean;
}

export interface OutgoingAttachment {
  filename: string;
  mimeType: string;
  base64: string;
}

export interface OutgoingEmailInput {
  from: string;
  to: string;
  cc?: string | null;
  bcc?: string | null;
  subject: string;
  body: string;
  attachments?: unknown[];
  inReplyTo?: string | null;
  references?: string | null;
  messageId?: string | null;
  threadId?: string | null;
  date?: Date;
}

export interface AutoReplyTemplateLike {
  id?: string;
  name?: string;
  subject?: string | null;
  body?: string | null;
  is_active?: boolean | null;
  start_at?: string | null;
  end_at?: string | null;
  conditions?: unknown;
}

export interface NotificationPrefsLike {
  new_email?: boolean | null;
  scheduled_email?: boolean | null;
  automation_activity?: boolean | null;
  push_enabled?: boolean | null;
  quiet_hours_start?: string | null;
  quiet_hours_end?: string | null;
  utc_offset_minutes?: number | null;
}

// ---------------------------------------------------------------------------
// Text / colour-free helpers
// ---------------------------------------------------------------------------

export function truncateText(value: unknown, maxLength: number): string {
  const text = String(value ?? '').replace(/\s+/g, ' ').trim();
  if (text.length <= maxLength) return text;
  return `${text.slice(0, Math.max(0, maxLength - 1)).trimEnd()}…`;
}

export function sanitizeHeader(value: unknown): string {
  return String(value ?? '').replace(/[\r\n]+/g, ' ').trim();
}

export function toStringList(value: unknown): string[] {
  if (Array.isArray(value)) {
    return value
      .map((entry) => String(entry ?? '').trim())
      .filter((entry) => entry.length > 0);
  }
  if (typeof value === 'string') {
    return value
      .split(/[\n,]+/)
      .map((entry) => entry.trim())
      .filter((entry) => entry.length > 0);
  }
  return [];
}

export function normalizeConditions(raw: unknown): RuleConditions {
  const source =
    raw && typeof raw === 'object' && !Array.isArray(raw)
      ? (raw as Record<string, unknown>)
      : {};
  return {
    from_contains: String(source['from_contains'] ?? '').trim().toLowerCase(),
    subject_contains: String(source['subject_contains'] ?? '')
      .trim()
      .toLowerCase(),
    senders: toStringList(source['senders']).map((v) => v.toLowerCase()),
    subject_keywords: toStringList(source['subject_keywords']).map((v) =>
      v.toLowerCase(),
    ),
    message_keywords: toStringList(source['message_keywords']).map((v) =>
      v.toLowerCase(),
    ),
    labels: toStringList(source['labels']).map((v) => v.toUpperCase()),
    exclude_labels: toStringList(source['exclude_labels']).map((v) =>
      v.toUpperCase(),
    ),
    has_attachment:
      typeof source['has_attachment'] === 'boolean'
        ? (source['has_attachment'] as boolean)
        : null,
  };
}

export function normalizeRuleActions(raw: unknown): NormalizedRuleActions {
  const source =
    raw && typeof raw === 'object' && !Array.isArray(raw)
      ? (raw as Record<string, unknown>)
      : {};
  const label = String(
    source['add_label'] ?? source['label'] ?? '',
  ).trim();
  const categoryRaw = String(source['category'] ?? '').trim().toLowerCase();
  return {
    addLabel: label,
    category: categoryRaw,
    markRead: source['mark_read'] === true,
    archive: source['archive'] === true,
    star: source['star'] === true,
  };
}

export function categoryLabelId(category: string): string | null {
  switch (String(category ?? '').trim().toLowerCase()) {
    case 'primary':
    case 'personal':
      return 'CATEGORY_PERSONAL';
    case 'social':
      return 'CATEGORY_SOCIAL';
    case 'promotions':
    case 'promotion':
      return 'CATEGORY_PROMOTIONS';
    case 'forums':
    case 'forum':
      return 'CATEGORY_FORUMS';
    case 'updates':
    case 'update':
      return 'CATEGORY_UPDATES';
    default:
      return null;
  }
}

export function describeRuleActions(actions: NormalizedRuleActions): string[] {
  const descriptions: string[] = [];
  if (actions.addLabel) descriptions.push(`Label: ${actions.addLabel}`);
  if (actions.category) descriptions.push(`Category: ${actions.category}`);
  if (actions.markRead) descriptions.push('Mark as read');
  if (actions.star) descriptions.push('Star');
  if (actions.archive) descriptions.push('Archive from inbox');
  return descriptions;
}

export function describeConditions(raw: unknown): string[] {
  const c = normalizeConditions(raw);
  const parts: string[] = [];
  if (c.from_contains) parts.push(`From contains "${c.from_contains}"`);
  if (c.senders.length) parts.push(`Senders: ${c.senders.join(', ')}`);
  if (c.subject_contains)
    parts.push(`Subject contains "${c.subject_contains}"`);
  if (c.subject_keywords.length)
    parts.push(`Subject keywords: ${c.subject_keywords.join(', ')}`);
  if (c.message_keywords.length)
    parts.push(`Message keywords: ${c.message_keywords.join(', ')}`);
  if (c.labels.length) parts.push(`Labels: ${c.labels.join(', ')}`);
  if (c.exclude_labels.length)
    parts.push(`Exclude labels: ${c.exclude_labels.join(', ')}`);
  if (c.has_attachment !== null)
    parts.push(c.has_attachment ? 'Has attachment' : 'No attachment');
  return parts;
}

// ---------------------------------------------------------------------------
// Address + header parsing
// ---------------------------------------------------------------------------

export function parseAddress(value: unknown): ParsedAddress {
  const header = sanitizeHeader(value);
  if (!header) return { name: '', email: '' };

  const angle = header.match(/^(.*?)<([^<>]+)>$/);
  if (angle) {
    const name = angle[1]
      .trim()
      .replace(/^"(.*)"$/, '$1')
      .replace(/\\(["\\])/g, '$1')
      .trim();
    const email = angle[2].trim().replace(/^mailto:/i, '');
    return { name, email };
  }
  const plain = header.replace(/^mailto:/i, '').trim();
  return { name: '', email: plain };
}

export function parseHeaders(
  headers: Array<{ name?: string; value?: string }> | undefined,
): Record<string, string> {
  const result: Record<string, string> = {};
  for (const header of headers ?? []) {
    const key = String(header?.name ?? '').trim().toLowerCase();
    if (!key || result[key] !== undefined) continue;
    result[key] = String(header?.value ?? '');
  }
  return result;
}

export function isAutomatedMessage(message: IncomingMessage): boolean {
  const headers = message.headers ?? {};
  const autoSubmitted = (headers['auto-submitted'] ?? '').trim().toLowerCase();
  if (autoSubmitted && autoSubmitted !== 'no') return true;
  const precedence = (headers['precedence'] ?? '').trim().toLowerCase();
  if (
    precedence === 'bulk' ||
    precedence === 'list' ||
    precedence === 'junk' ||
    precedence === 'auto_reply'
  ) {
    return true;
  }
  if ((headers['list-id'] ?? '').trim().length > 0) return true;
  if ((headers['list-unsubscribe'] ?? '').trim().length > 0) return true;
  if ((headers['x-autoreply'] ?? '').trim().length > 0) return true;
  if ((headers['x-auto-response-suppress'] ?? '').trim().length > 0) {
    return true;
  }

  const localPart = (message.senderEmail.split('@')[0] ?? '')
    .trim()
    .toLowerCase();
  if (
    /^(no-?reply|do-?not-?reply|mailer-daemon|postmaster|bounces?)([+._-].*)?$/.test(
      localPart,
    )
  ) {
    return true;
  }
  if (/^notifications?([+._-].*)?$/.test(localPart)) return true;
  return false;
}

export function isSelfSender(
  message: IncomingMessage,
  accountEmail: string,
): boolean {
  const normalizedAccount = String(accountEmail ?? '').trim().toLowerCase();
  const sender = String(message.senderEmail ?? '').trim().toLowerCase();
  return normalizedAccount.length > 0 && sender === normalizedAccount;
}

// ---------------------------------------------------------------------------
// Conditions / auto-reply templates
// ---------------------------------------------------------------------------

function containsAny(haystack: string, needles: string[]): boolean {
  if (needles.length === 0) return true;
  return needles.some((needle) => needle.length > 0 && haystack.includes(needle));
}

export function matchesConditions(
  rawConditions: unknown,
  message: IncomingMessage,
): boolean {
  const c = normalizeConditions(rawConditions);
  const fromHeader = `${message.fromHeader ?? ''} ${message.senderName ?? ''} ${message.senderEmail ?? ''}`.toLowerCase();
  const subject = String(message.subject ?? '').toLowerCase();
  const searchableMessage =
    `${subject}\n${String(message.snippet ?? '').toLowerCase()}\n${String(message.bodyText ?? '').toLowerCase()}`;
  const labelSet = new Set<string>();
  for (const id of message.labelIds ?? []) labelSet.add(String(id).toUpperCase());
  for (const name of message.labelNames ?? []) {
    labelSet.add(String(name).toUpperCase());
  }

  if (c.from_contains && !fromHeader.includes(c.from_contains)) return false;
  if (c.senders.length && !containsAny(fromHeader, c.senders)) return false;
  if (
    c.subject_contains &&
    !subject.includes(c.subject_contains)
  ) {
    return false;
  }
  if (
    c.subject_keywords.length &&
    !containsAny(subject, c.subject_keywords)
  ) {
    return false;
  }
  if (
    c.message_keywords.length &&
    !containsAny(searchableMessage, c.message_keywords)
  ) {
    return false;
  }
  if (
    c.labels.length &&
    !c.labels.every((label) => labelSet.has(label.toUpperCase()))
  ) {
    return false;
  }
  if (
    c.exclude_labels.length &&
    c.exclude_labels.some((label) => labelSet.has(label.toUpperCase()))
  ) {
    return false;
  }
  if (c.has_attachment !== null && Boolean(message.hasAttachment) !== c.has_attachment) {
    return false;
  }
  return true;
}

export function isTemplateActiveAt(
  template: AutoReplyTemplateLike,
  now: Date = new Date(),
): boolean {
  if (template.is_active !== true) return false;
  const nowMs = now.getTime();
  if (template.start_at) {
    const start = Date.parse(String(template.start_at));
    if (!Number.isNaN(start) && nowMs < start) return false;
  }
  if (template.end_at) {
    const end = Date.parse(String(template.end_at));
    if (!Number.isNaN(end) && nowMs >= end) return false;
  }
  return true;
}

export function renderAutoReply(
  template: AutoReplyTemplateLike,
  message: IncomingMessage,
  now: Date = new Date(),
): { subject: string; body: string } {
  const originalSubject = String(message.subject ?? '').trim();
  const fallbackSubject = originalSubject.toLowerCase().startsWith('re:')
    ? originalSubject
    : `Re: ${originalSubject || '(No subject)'}`;
  const templateSubject = String(template.subject ?? '').trim();
  const templateBody = String(template.body ?? '').trim();
  const senderName = String(message.senderName ?? '').trim();
  const values: Record<string, string> = {
    sender: message.senderEmail || '',
    sender_name: senderName || message.senderEmail || '',
    subject: originalSubject || '(No subject)',
    date: now.toISOString().slice(0, 10),
  };
  const render = (value: string): string =>
    value.replace(/\{\{\s*(sender|sender_name|subject|date)\s*\}\}/gi, (_m, key: string) => {
      return values[key.toLowerCase()] ?? '';
    });
  const subject = sanitizeHeader(render(templateSubject || fallbackSubject));
  return {
    subject: subject || fallbackSubject,
    body: render(templateBody).trim(),
  };
}

export function isAutoReplyEligible(
  template: AutoReplyTemplateLike,
  message: IncomingMessage,
  accountEmail: string,
  now: Date = new Date(),
): boolean {
  if (!isTemplateActiveAt(template, now)) return false;
  if (isSelfSender(message, accountEmail)) return false;
  if (isAutomatedMessage(message)) return false;
  if (!matchesConditions(template.conditions, message)) return false;
  const rendered = renderAutoReply(template, message, now);
  return rendered.body.length > 0;
}

// ---------------------------------------------------------------------------
// Quiet hours / preferences / retries
// ---------------------------------------------------------------------------

function parseTimeToMinutes(value: unknown): number | null {
  const text = String(value ?? '').trim();
  if (!text) return null;
  const match = text.match(/^(\d{1,2}):(\d{2})(?::\d{2})?/);
  if (!match) return null;
  const hours = Number(match[1]);
  const minutes = Number(match[2]);
  if (hours < 0 || hours > 23 || minutes < 0 || minutes > 59) return null;
  return hours * 60 + minutes;
}

export function isWithinQuietHours(
  prefs: NotificationPrefsLike,
  now: Date = new Date(),
): boolean {
  const start = parseTimeToMinutes(prefs.quiet_hours_start);
  const end = parseTimeToMinutes(prefs.quiet_hours_end);
  if (start === null || end === null || start === end) return false;

  const offset = Math.max(
    -840,
    Math.min(840, Number(prefs.utc_offset_minutes ?? 0) || 0),
  );
  const utcMinutes = now.getUTCHours() * 60 + now.getUTCMinutes();
  const localMinutes = ((utcMinutes + offset) % 1440 + 1440) % 1440;

  if (start < end) return localMinutes >= start && localMinutes < end;
  return localMinutes >= start || localMinutes < end;
}

export function isNotificationCategoryEnabled(
  prefs: NotificationPrefsLike,
  category: string,
): boolean {
  switch (category) {
    case 'new_email':
      return prefs.new_email !== false;
    case 'scheduled_email':
      return prefs.scheduled_email !== false;
    case 'automation_activity':
    case 'automation_failed':
      return prefs.automation_activity !== false;
    case 'reminder':
    case 'system':
      return true;
    default:
      return true;
  }
}

export function nextRetryDelaySeconds(attemptsMade: number): number {
  // attemptsMade is the number of attempts already performed.
  if (attemptsMade <= 1) return 60;
  if (attemptsMade === 2) return 300;
  return 900;
}

export interface DeliveryErrorInfo {
  retryable: boolean;
  auth: boolean;
  message: string;
}

export function classifyDeliveryFailure(error: unknown): DeliveryErrorInfo {
  const anyError = error as {
    name?: string;
    status?: number;
    code?: string;
    reason?: string;
  } | null;
  const name = String(anyError?.name ?? '');
  const status = Number(anyError?.status ?? 0);
  const code = String(anyError?.code ?? '').toLowerCase();
  const reason = String(anyError?.reason ?? '').toLowerCase();

  let message =
    error instanceof Error && error.message
      ? error.message
      : 'Delivery failed. Please try again.';
  message = message.replace(/[\r\n]+/g, ' ').trim().slice(0, 500);

  if (
    code === 'invalid_grant' ||
    code === 'unauthorized_client' ||
    code === 'invalid_client' ||
    status === 401
  ) {
    return { retryable: false, auth: true, message };
  }
  if (status === 429) {
    return { retryable: true, auth: false, message };
  }
  if (status >= 500) {
    return { retryable: true, auth: false, message };
  }
  if (status >= 400 && status < 500) {
    return { retryable: false, auth: false, message };
  }
  if (
    name === 'TypeError' ||
    name === 'AbortError' ||
    name === 'TimeoutError' ||
    code === 'network_error' ||
    code === 'rate_limit' ||
    reason === 'ratelimitexceeded' ||
    reason === 'userratelimitexceeded' ||
    code === 'missing_credential'
  ) {
    return { retryable: true, auth: false, message };
  }
  return { retryable: true, auth: false, message };
}

// ---------------------------------------------------------------------------
// MIME builder
// ---------------------------------------------------------------------------

export function utf8Bytes(value: string): Uint8Array {
  return new TextEncoder().encode(value);
}

export function base64EncodeBytes(bytes: Uint8Array): string {
  let binary = '';
  const chunk = 0x8000;
  for (let i = 0; i < bytes.length; i += chunk) {
    binary += String.fromCharCode(
      ...bytes.subarray(i, Math.min(i + chunk, bytes.length)),
    );
  }
  return btoa(binary);
}

export function base64EncodeUtf8(value: string): string {
  return base64EncodeBytes(utf8Bytes(value));
}

export function base64UrlEncodeBytes(bytes: Uint8Array): string {
  return base64EncodeBytes(bytes)
    .replace(/\+/g, '-')
    .replace(/\//g, '_')
    .replace(/=+$/g, '');
}

export function base64UrlEncodeUtf8(value: string): string {
  return base64UrlEncodeBytes(utf8Bytes(value));
}

export function decodeBase64ToBytes(value: string): Uint8Array {
  const cleaned = String(value ?? '')
    .replace(/^data:[^,]*,/, '')
    .replace(/\s+/g, '');
  if (!cleaned) return new Uint8Array();
  const binary = atob(cleaned);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  return bytes;
}

export function wrapBase64(value: string, width = 76): string {
  const lines: string[] = [];
  for (let i = 0; i < value.length; i += width) {
    lines.push(value.slice(i, i + width));
  }
  return lines.join('\r\n');
}

function encodeSubjectHeader(subject: string): string {
  const clean = sanitizeHeader(subject);
  if (!clean) return '';
  if (/^[\x20-\x7E]*$/.test(clean)) return clean;
  return `=?UTF-8?B?${base64EncodeUtf8(clean)}?=`;
}

function sanitizeFilename(name: unknown): string {
  const clean = String(name ?? '')
    .replace(/[\r\n"\\/]+/g, '_')
    .trim();
  return clean.length > 0 ? clean : 'attachment';
}

function asciiFallbackFilename(name: string): string {
  const fallback = name.replace(/[^\x20-\x7E]/g, '_').replace(/["\\]/g, '_');
  return fallback.length > 0 ? fallback : 'attachment';
}

export function normalizeOutgoingAttachments(raw: unknown): OutgoingAttachment[] {
  if (!Array.isArray(raw)) return [];
  const result: OutgoingAttachment[] = [];
  for (const entry of raw) {
    if (!entry || typeof entry !== 'object') continue;
    const map = entry as Record<string, unknown>;
    const filename = sanitizeFilename(
      map['filename'] ?? map['name'] ?? 'attachment',
    );
    const mimeType = sanitizeHeader(
      map['mimeType'] ?? map['mime_type'] ?? map['contentType'] ?? 'application/octet-stream',
    ) || 'application/octet-stream';
    const base64 = String(
      map['bytes'] ??
        map['data'] ??
        map['base64'] ??
        map['contentBase64'] ??
        map['content_base64'] ??
        map['content'] ??
        '',
    );
    if (!base64.trim()) continue;
    result.push({ filename, mimeType, base64 });
  }
  return result;
}

export function buildRawMime(input: OutgoingEmailInput): string {
  const from = sanitizeHeader(input.from);
  const to = sanitizeHeader(input.to);
  const cc = sanitizeHeader(input.cc ?? '');
  const bcc = sanitizeHeader(input.bcc ?? '');
  if (!from || !to) throw new Error('Sender and recipient are required');
  const subject = sanitizeHeader(input.subject);
  const body = String(input.body ?? '');
  const attachments = normalizeOutgoingAttachments(input.attachments);
  const boundary = `automail_${base64UrlEncodeUtf8(`${Date.now()}_${Math.random()}`).slice(0, 18)}`;
  const lines: string[] = [];
  lines.push(`From: ${from}`);
  lines.push(`To: ${to}`);
  if (cc) lines.push(`Cc: ${cc}`);
  if (bcc) lines.push(`Bcc: ${bcc}`);
  lines.push(`Subject: ${encodeSubjectHeader(subject)}`);
  lines.push(`Date: ${(input.date ?? new Date()).toUTCString()}`);
  if (input.messageId) {
    lines.push(`Message-ID: ${sanitizeHeader(input.messageId)}`);
  }
  if (input.inReplyTo) {
    lines.push(`In-Reply-To: ${sanitizeHeader(input.inReplyTo)}`);
  }
  if (input.references) {
    lines.push(`References: ${sanitizeHeader(input.references)}`);
  }
  lines.push('MIME-Version: 1.0');

  if (attachments.length === 0) {
    lines.push('Content-Type: text/plain; charset="UTF-8"');
    lines.push('Content-Transfer-Encoding: base64');
    lines.push('');
    lines.push(wrapBase64(base64EncodeUtf8(body)));
    return lines.join('\r\n');
  }

  lines.push(`Content-Type: multipart/mixed; boundary="${boundary}"`);
  lines.push('');
  lines.push(`--${boundary}`);
  lines.push('Content-Type: text/plain; charset="UTF-8"');
  lines.push('Content-Transfer-Encoding: base64');
  lines.push('');
  lines.push(wrapBase64(base64EncodeUtf8(body)));
  for (const attachment of attachments) {
    const bytes = decodeBase64ToBytes(attachment.base64);
    const fallback = asciiFallbackFilename(attachment.filename);
    lines.push('');
    lines.push(`--${boundary}`);
    lines.push(
      `Content-Type: ${attachment.mimeType || 'application/octet-stream'}; name="${fallback}"`,
    );
    lines.push(
      `Content-Disposition: attachment; filename="${fallback}"; filename*=UTF-8''${encodeURIComponent(attachment.filename)}`,
    );
    lines.push('Content-Transfer-Encoding: base64');
    lines.push('');
    lines.push(wrapBase64(base64EncodeBytes(bytes)));
  }
  lines.push('');
  lines.push(`--${boundary}--`);
  return lines.join('\r\n');
}

export function buildGmailSendBody(input: OutgoingEmailInput): {
  raw: string;
  threadId?: string;
} {
  const body: { raw: string; threadId?: string } = {
    raw: base64UrlEncodeUtf8(buildRawMime(input)),
  };
  if (input.threadId) body.threadId = input.threadId;
  return body;
}
