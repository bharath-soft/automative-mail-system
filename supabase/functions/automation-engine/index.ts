// automation-engine: authoritative server-side scheduler/worker invoked every
// minute by pg_cron -> pg_net. It runs independently of the Flutter client.
//
// Responsibilities:
//   1. Deliver due scheduled emails with retry/failure logging/notifications.
//   2. Emit due follow-up reminder notifications.
//   3. Poll connected Gmail mailboxes via the History API (deduplicated) to
//      apply automation rules (labels/categories/triage), send templated
//      auto-replies (one per thread) and create notifications.
//
// Security: only callable with the random engine secret stored in Supabase
// Vault; uses the service role key internally; never logs tokens.

import {
  ApiError,
  errorMessage,
  jsonResponse,
  preflight,
} from '../_shared/http.ts';
import { eqFilter, rest, rpc } from '../_shared/supabase.ts';
import {
  ALL_CATEGORY_LABEL_IDS,
  categoryLabelId,
  classifyDeliveryFailure,
  describeRuleActions,
  isAutoReplyEligible,
  isAutomatedMessage,
  matchesConditions,
  MAX_SCHEDULED_EMAIL_ATTEMPTS,
  nextRetryDelaySeconds,
  normalizeRuleActions,
  parseAddress,
  parseHeaders,
  renderAutoReply,
  truncateText,
  type AutoReplyTemplateLike,
  type IncomingMessage,
  type NotificationPrefsLike,
} from '../_shared/engine_logic.ts';
import {
  createLabel,
  decodeGmailBase64Url,
  getGmailProfile,
  getMessageFull,
  GmailServerError,
  listHistory,
  listLabels,
  modifyMessageLabels,
  refreshAccessToken,
  sendGmailMessage,
  type GmailHistoryEntry,
  type GmailLabel,
  type GmailPayloadPart,
} from '../_shared/gmail.ts';
import {
  createNotification,
  fetchPreferences,
} from '../_shared/notify.ts';

interface Credential {
  user_id: string;
  account_id: string;
  email: string;
  refresh_token: string;
}

interface ScheduledEmailRow {
  id: string;
  user_id: string;
  recipient_email: string;
  cc?: string | null;
  bcc?: string | null;
  subject: string;
  body: string;
  attachments?: unknown[];
  scheduled_at?: string;
  attempts?: number;
  claim_token?: string | null;
}

interface ReminderRow {
  id: string;
  user_id: string;
  title: string;
  due_at?: string | null;
}

interface AccountState {
  user_id: string;
  account_id?: string | null;
  last_history_id?: string | null;
  last_polled_at?: string | null;
  last_error?: string | null;
}

interface RuleRow {
  id: string;
  name: string;
  conditions?: unknown;
  actions?: unknown;
}

interface TemplateRow extends AutoReplyTemplateLike {
  id: string;
  user_id: string;
}

interface EngineStats {
  scheduledClaimed: number;
  scheduledSent: number;
  scheduledRetried: number;
  scheduledFailed: number;
  remindersNotified: number;
  accountsProcessed: number;
  accountErrors: number;
  messagesProcessed: number;
  rulesApplied: number;
  autoRepliesSent: number;
  autoRepliesFailed: number;
  notificationsCreated: number;
  errors: string[];
}

interface RunContext {
  stats: EngineStats;
  credentials: Map<string, Credential | null>;
  tokens: Map<string, { token: string; expiresAt: number }>;
  prefs: Map<string, NotificationPrefsLike>;
}

const MAX_MESSAGES_PER_ACCOUNT_RUN = 40;

function newStats(): EngineStats {
  return {
    scheduledClaimed: 0,
    scheduledSent: 0,
    scheduledRetried: 0,
    scheduledFailed: 0,
    remindersNotified: 0,
    accountsProcessed: 0,
    accountErrors: 0,
    messagesProcessed: 0,
    rulesApplied: 0,
    autoRepliesSent: 0,
    autoRepliesFailed: 0,
    notificationsCreated: 0,
    errors: [],
  };
}

function recordError(stats: EngineStats, message: string): void {
  const clean = truncateText(message, 220);
  if (clean && stats.errors.length < 25 && !stats.errors.includes(clean)) {
    stats.errors.push(clean);
  }
}

async function getCredential(
  ctx: RunContext,
  userId: string,
): Promise<Credential | null> {
  if (ctx.credentials.has(userId)) return ctx.credentials.get(userId) ?? null;
  const rows = await rpc<
    Array<{ account_id?: string; email?: string; refresh_token?: string }>
  >('get_gmail_refresh_token', { p_user_id: userId });
  const row = Array.isArray(rows) ? rows[0] : undefined;
  const credential: Credential | null = row?.refresh_token
    ? {
        user_id: userId,
        account_id: String(row.account_id ?? ''),
        email: String(row.email ?? ''),
        refresh_token: row.refresh_token,
      }
    : null;
  ctx.credentials.set(userId, credential);
  return credential;
}

async function getAccessTokenForCredential(
  ctx: RunContext,
  credential: Credential,
): Promise<string> {
  const cached = ctx.tokens.get(credential.user_id);
  if (cached && cached.expiresAt > Date.now() + 30000) return cached.token;
  const refreshed = await refreshAccessToken(credential.refresh_token);
  ctx.tokens.set(credential.user_id, {
    token: refreshed.accessToken,
    expiresAt: Date.now() + Math.max(60, refreshed.expiresIn - 120) * 1000,
  });
  return refreshed.accessToken;
}

async function getPrefs(
  ctx: RunContext,
  userId: string,
): Promise<NotificationPrefsLike> {
  const cached = ctx.prefs.get(userId);
  if (cached) return cached;
  const prefs = await fetchPreferences(userId);
  ctx.prefs.set(userId, prefs);
  return prefs;
}

async function notifyUser(
  ctx: RunContext,
  userId: string,
  input: Parameters<typeof createNotification>[2],
): Promise<void> {
  try {
    const prefs = await getPrefs(ctx, userId);
    const row = await createNotification(userId, prefs, input);
    if (row) ctx.stats.notificationsCreated++;
  } catch {
    // Notifications must never fail automation work.
  }
}

async function logActivity(
  userId: string,
  action: string,
  entityType: string,
  entityId: string,
  description: string,
  metadata: Record<string, unknown> = {},
): Promise<void> {
  try {
    await rest('email_activity_logs', {
      method: 'POST',
      body: {
        user_id: userId,
        action,
        entity_type: entityType,
        entity_id: entityId,
        description: truncateText(description, 300),
        metadata,
      },
      prefer: 'return=minimal',
    });
  } catch {
    // Activity logging is best effort.
  }
}

async function markAccountNeedsReconnect(userId: string): Promise<void> {
  try {
    await rest(`connected_accounts?user_id=${eqFilter(userId)}&provider=eq.gmail`, {
      method: 'PATCH',
      body: { status: 'error' },
      prefer: 'return=minimal',
    });
  } catch {
    // Best effort.
  }
}

// ---------------------------------------------------------------------------
// 1. Scheduled email delivery
// ---------------------------------------------------------------------------

async function processScheduledEmails(ctx: RunContext): Promise<void> {
  let claimed: ScheduledEmailRow[] = [];
  try {
    claimed = await rpc<ScheduledEmailRow[]>('claim_due_scheduled_emails', {
      p_limit: 10,
    });
  } catch (error) {
    recordError(ctx.stats, `claim scheduled: ${errorMessage(error, 'failed')}`);
    return;
  }
  if (!Array.isArray(claimed)) return;
  ctx.stats.scheduledClaimed += claimed.length;

  for (const row of claimed) {
    const attemptNumber = Number(row.attempts ?? 1) || 1;
    const claimFilter = row.claim_token
      ? `id=eq.${row.id}&claim_token=eq.${row.claim_token}`
      : `id=eq.${row.id}`;
    try {
      const credential = await getCredential(ctx, row.user_id);
      if (!credential) {
        throw new GmailServerError(
          409,
          'Gmail is not connected. Reconnect Gmail to send this scheduled email.',
          { code: 'not_connected' },
        );
      }
      const accessToken = await getAccessTokenForCredential(ctx, credential);
      const sent = await sendGmailMessage(accessToken, {
        from: credential.email,
        to: row.recipient_email,
        cc: row.cc ?? null,
        bcc: row.bcc ?? null,
        subject: row.subject,
        body: row.body,
        attachments: row.attachments ?? [],
      });
      await rest(`scheduled_emails?${claimFilter}`, {
        method: 'PATCH',
        body: {
          status: 'sent',
          sent_at: new Date().toISOString(),
          gmail_message_id: sent.id || null,
          error_message: null,
          next_attempt_at: null,
          locked_at: null,
          claim_token: null,
        },
        prefer: 'return=minimal',
      });
      ctx.stats.scheduledSent++;
      await logActivity(
        row.user_id,
        'scheduled_email_sent',
        'scheduled_email',
        row.id,
        `Scheduled email sent to ${row.recipient_email}`,
        { scheduledEmailId: row.id, gmailMessageId: sent.id || null },
      );
      await notifyUser(ctx, row.user_id, {
        type: 'scheduled_email',
        title: 'Scheduled email sent',
        body: `"${truncateText(row.subject, 80)}" was sent to ${row.recipient_email}.`,
        actionRoute: '/schedule',
        metadata: { scheduledEmailId: row.id, gmailMessageId: sent.id || null },
      });
    } catch (error) {
      const info = classifyDeliveryFailure(error);
      const attemptsMade = attemptNumber;
      const willRetry =
        info.retryable &&
        !info.auth &&
        attemptsMade < MAX_SCHEDULED_EMAIL_ATTEMPTS;
      const failureMessage = truncateText(info.message, 300);
      if (info.auth) {
        await markAccountNeedsReconnect(row.user_id);
      }
      try {
        if (willRetry) {
          const nextAttemptAt = new Date(
            Date.now() + nextRetryDelaySeconds(attemptsMade) * 1000,
          ).toISOString();
          await rest(`scheduled_emails?${claimFilter}`, {
            method: 'PATCH',
            body: {
              status: 'scheduled',
              error_message: failureMessage,
              next_attempt_at: nextAttemptAt,
              locked_at: null,
              claim_token: null,
            },
            prefer: 'return=minimal',
          });
          ctx.stats.scheduledRetried++;
        } else {
          await rest(`scheduled_emails?${claimFilter}`, {
            method: 'PATCH',
            body: {
              status: 'failed',
              error_message: failureMessage,
              next_attempt_at: null,
              locked_at: null,
              claim_token: null,
            },
            prefer: 'return=minimal',
          });
          ctx.stats.scheduledFailed++;
          await logActivity(
            row.user_id,
            'scheduled_email_failed',
            'scheduled_email',
            row.id,
            `Scheduled email to ${row.recipient_email} failed: ${failureMessage}`,
            { scheduledEmailId: row.id },
          );
          await notifyUser(ctx, row.user_id, {
            type: 'scheduled_email',
            title: 'Scheduled email failed',
            body: `"${truncateText(row.subject, 70)}" to ${row.recipient_email} could not be sent: ${failureMessage}`,
            actionRoute: '/schedule',
            metadata: { scheduledEmailId: row.id },
          });
        }
      } catch (updateError) {
        recordError(
          ctx.stats,
          `scheduled update: ${errorMessage(updateError, 'failed')}`,
        );
      }
      recordError(ctx.stats, `scheduled email: ${failureMessage}`);
    }
  }
}

// ---------------------------------------------------------------------------
// 2. Reminders
// ---------------------------------------------------------------------------

async function processReminders(ctx: RunContext): Promise<void> {
  const nowIso = new Date().toISOString();
  let due: ReminderRow[] = [];
  try {
    due = await rest<ReminderRow[]>(
      `reminders?is_completed=eq.false&notified_at=is.null&due_at=lte.${encodeURIComponent(
        nowIso,
      )}&select=id,user_id,title,due_at&order=due_at.asc&limit=20`,
    );
  } catch (error) {
    recordError(ctx.stats, `claim reminders: ${errorMessage(error, 'failed')}`);
    return;
  }
  for (const reminder of due ?? []) {
    try {
      await rest(`reminders?id=eq.${reminder.id}`, {
        method: 'PATCH',
        body: { notified_at: nowIso },
        prefer: 'return=minimal',
      });
      ctx.stats.remindersNotified++;
      await notifyUser(ctx, reminder.user_id, {
        type: 'reminder',
        title: `Reminder: ${truncateText(reminder.title, 80)}`,
        body: 'Your follow-up reminder is due now.',
        actionRoute: '/more/reminders',
        metadata: { reminderId: reminder.id },
      });
    } catch (error) {
      recordError(ctx.stats, `reminder: ${errorMessage(error, 'failed')}`);
    }
  }
}

// ---------------------------------------------------------------------------
// 3. Gmail polling: rules + auto-replies + new email notifications
// ---------------------------------------------------------------------------

function partHasAttachment(part: GmailPayloadPart | undefined, depth = 0): boolean {
  if (!part || depth > 8) return false;
  const filename = String(part.filename ?? '').trim();
  if (filename && (part.body?.attachmentId || (part.body?.size ?? 0) > 0)) {
    return true;
  }
  for (const child of part.parts ?? []) {
    if (partHasAttachment(child, depth + 1)) return true;
  }
  return false;
}

function stripHtml(value: string): string {
  return value
    .replace(/<(script|style)[^>]*>[\s\S]*?<\/\1>/gi, ' ')
    .replace(/<[^>]+>/g, ' ')
    .replace(/&nbsp;/gi, ' ')
    .replace(/&amp;/gi, '&')
    .replace(/\s+/g, ' ')
    .trim();
}

function extractBodyText(part: GmailPayloadPart | undefined, depth = 0): string {
  if (!part || depth > 8) return '';
  const mime = String(part.mimeType ?? '').toLowerCase();
  if (mime === 'text/plain' && part.body?.data) {
    return decodeGmailBase64Url(part.body.data);
  }
  if (mime === 'text/html' && part.body?.data) {
    return stripHtml(decodeGmailBase64Url(part.body.data));
  }
  for (const child of part.parts ?? []) {
    const text = extractBodyText(child, depth + 1);
    if (text.trim()) return text;
  }
  if (mime.startsWith('text/') && part.body?.data) {
    return decodeGmailBase64Url(part.body.data);
  }
  return '';
}

function collectHistoryMessageIds(history: GmailHistoryEntry[] | undefined): string[] {
  const ids: string[] = [];
  const seen = new Set<string>();
  for (const entry of history ?? []) {
    for (const added of entry?.messagesAdded ?? []) {
      const id = String(added?.message?.id ?? '').trim();
      if (!id || seen.has(id)) continue;
      seen.add(id);
      ids.push(id);
    }
  }
  return ids;
}

async function applyRulesForMessage(
  ctx: RunContext,
  params: {
    userId: string;
    accessToken: string;
    messageId: string;
    full: Awaited<ReturnType<typeof getMessageFull>>;
    incoming: IncomingMessage;
    getLabels: () => Promise<GmailLabel[]>;
  },
): Promise<number> {
  const { userId, accessToken, messageId, full, incoming, getLabels } = params;
  let rules: RuleRow[] = [];
  try {
    rules = await rest<RuleRow[]>(
      `email_automation_rules?user_id=${eqFilter(
        userId,
      )}&is_enabled=eq.true&select=id,name,conditions,actions&order=created_at.asc`,
    );
  } catch {
    return 0;
  }
  let appliedCount = 0;

  for (const rule of rules ?? []) {
    if (!matchesConditions(rule.conditions, incoming)) continue;
    const actions = normalizeRuleActions(rule.actions);
    const descriptions = describeRuleActions(actions);
    if (descriptions.length === 0) continue;
    appliedCount++;

    const applied: Array<Record<string, unknown>> = [];
    let runStatus: 'succeeded' | 'failed' = 'succeeded';
    let runError: string | null = null;
    try {
      const addLabelIds: string[] = [];
      const removeLabelIds: string[] = [];
      if (actions.addLabel) {
        const labels = await getLabels();
        let target = labels.find(
          (label) =>
            String(label.name ?? '').toLowerCase() === actions.addLabel.toLowerCase(),
        );
        if (!target) {
          target = await createLabel(accessToken, actions.addLabel);
          if (target?.id) {
            labels.push(target);
            const existingIndex = labels.findIndex((l) => l.id === target?.id);
            if (existingIndex < 0) labels.push(target);
          }
        }
        if (!target?.id) {
          throw new Error(`Could not create Gmail label "${actions.addLabel}".`);
        }
        addLabelIds.push(target.id);
        applied.push({
          action: 'add_label',
          label: actions.addLabel,
          label_id: target.id,
          status: 'applied',
        });
      }
      if (actions.category) {
        const categoryId = categoryLabelId(actions.category);
        if (!categoryId) {
          throw new Error(`Unsupported Gmail category "${actions.category}".`);
        }
        for (const id of ALL_CATEGORY_LABEL_IDS) {
          if (id !== categoryId) removeLabelIds.push(id);
        }
        addLabelIds.push(categoryId);
        applied.push({
          action: 'categorize',
          category: actions.category,
          label_id: categoryId,
          status: 'applied',
        });
      }
      if (actions.markRead) {
        removeLabelIds.push('UNREAD');
        applied.push({ action: 'mark_read', status: 'applied' });
      }
      if (actions.star) {
        addLabelIds.push('STARRED');
        applied.push({ action: 'star', status: 'applied' });
      }
      if (actions.archive) {
        removeLabelIds.push('INBOX');
        applied.push({ action: 'archive', status: 'applied' });
      }
      await modifyMessageLabels(
        accessToken,
        messageId,
        Array.from(new Set(addLabelIds)),
        Array.from(new Set(removeLabelIds)),
      );
    } catch (error) {
      runStatus = 'failed';
      runError =
        error instanceof GmailServerError || error instanceof Error
          ? truncateText(error.message, 300)
          : 'Could not apply this rule.';
      applied.push({ action: 'error', status: 'failed', message: runError });
    }

    let runId: string | null = null;
    try {
      const inserted = await rest<Array<{ id?: string }>>('automation_rule_runs', {
        method: 'POST',
        prefer: 'return=representation',
        body: {
          user_id: userId,
          rule_id: rule.id,
          rule_name: rule.name,
          gmail_message_id: messageId,
          thread_id: full.threadId ?? null,
          sender_email: incoming.senderEmail || null,
          subject: incoming.subject || null,
          actions_applied: applied,
          status: runStatus,
          error_message: runError,
        },
      });
      runId = inserted?.[0]?.id ?? null;
    } catch {
      // A duplicate ledger entry should never happen; ignore history errors.
    }

    try {
      await rpc('increment_rule_match', { p_rule_id: rule.id });
    } catch {
      // Match counters are best effort.
    }
    ctx.stats.rulesApplied++;

    await notifyUser(ctx, userId, {
      type: 'automation_activity',
      title:
        runStatus === 'succeeded'
          ? `Rule "${truncateText(rule.name, 60)}" applied`
          : `Rule "${truncateText(rule.name, 60)}" failed`,
      body: `${descriptions.join(' · ')} — ${truncateText(
        incoming.subject || '(No subject)',
        80,
      )}`,
      actionRoute: '/more/automation',
      metadata: {
        ruleId: rule.id,
        ruleRunId: runId,
        gmailMessageId: messageId,
        status: runStatus,
      },
    });
  }
  return appliedCount;
}

async function processAccount(
  ctx: RunContext,
  credential: Credential,
): Promise<void> {
  const userId = credential.user_id;
  let state: AccountState | null = null;
  try {
    const states = await rest<AccountState[]>(
      `automation_account_state?user_id=${eqFilter(userId)}&select=*&limit=1`,
    );
    state = states?.[0] ?? null;
  } catch {
    state = null;
  }

  let accessToken: string;
  try {
    accessToken = await getAccessTokenForCredential(ctx, credential);
  } catch (error) {
    const info = classifyDeliveryFailure(error);
    if (info.auth) {
      await markAccountNeedsReconnect(userId);
      try {
        await rest('automation_account_state?on_conflict=user_id', {
          method: 'POST',
          body: {
            user_id: userId,
            account_id: credential.account_id || null,
            last_error: 'Gmail authorization expired. Reconnect Gmail.',
            last_polled_at: new Date().toISOString(),
          },
          prefer: 'resolution=merge-duplicates,return=minimal',
        });
      } catch {
        // Ignore state update errors.
      }
      if (!state?.last_error) {
        await notifyUser(ctx, userId, {
          type: 'automation_failed',
          title: 'Gmail needs to be reconnected',
          body: 'AutoMail could not access Gmail. Reconnect Gmail to resume scheduled email and automation.',
          actionRoute: '/more/settings',
          metadata: { reason: 'gmail_auth' },
        });
      }
    }
    ctx.stats.accountErrors++;
    recordError(ctx.stats, `account token: ${info.message}`);
    return;
  }

  let cursor = String(state?.last_history_id ?? '').trim();
  try {
    if (!cursor) {
      const profile = await getGmailProfile(accessToken);
      cursor = profile.historyId;
      await rest('automation_account_state?on_conflict=user_id', {
        method: 'POST',
        body: {
          user_id: userId,
          account_id: credential.account_id || null,
          last_history_id: cursor,
          last_polled_at: new Date().toISOString(),
          last_error: null,
        },
        prefer: 'resolution=merge-duplicates,return=minimal',
      });
      return;
    }

    const messageIds: string[] = [];
    let latestHistoryId = '';
    let pageToken: string | undefined;
    let pages = 0;
    const seenIds = new Set<string>();
    do {
      const historyResponse = await listHistory(accessToken, cursor, pageToken);
      for (const id of collectHistoryMessageIds(historyResponse.history)) {
        if (!seenIds.has(id)) {
          seenIds.add(id);
          messageIds.push(id);
        }
      }
      if (historyResponse.historyId) {
        latestHistoryId = String(historyResponse.historyId);
      }
      pageToken = historyResponse.nextPageToken;
      pages++;
    } while (pageToken && pages < 5 && messageIds.length < MAX_MESSAGES_PER_ACCOUNT_RUN);

    const idsToProcess = messageIds.slice(0, MAX_MESSAGES_PER_ACCOUNT_RUN);
    const truncated = messageIds.length > MAX_MESSAGES_PER_ACCOUNT_RUN;

    let labelsCache: GmailLabel[] | null = null;
    const getLabels = async (): Promise<GmailLabel[]> => {
      if (!labelsCache) {
        labelsCache = await listLabels(accessToken);
      }
      return labelsCache;
    };

    for (const messageId of idsToProcess) {
      try {
        await processIncomingMessage(ctx, {
          credential,
          accessToken,
          messageId,
          getLabels,
        });
      } catch (error) {
        const info = classifyDeliveryFailure(error);
        if (info.auth) throw error;
        recordError(
          ctx.stats,
          `message ${messageId}: ${truncateText(info.message, 160)}`,
        );
      }
    }

    if (truncated) {
      // Keep the old cursor so remaining messages are picked up next minute;
      // the ledger prevents re-processing already handled messages.
      latestHistoryId = cursor;
    }
    if (!latestHistoryId) latestHistoryId = cursor;
    await rest(`automation_account_state?user_id=${eqFilter(userId)}`, {
      method: 'PATCH',
      body: {
        account_id: credential.account_id || null,
        last_history_id: latestHistoryId,
        last_polled_at: new Date().toISOString(),
        last_error: null,
        updated_at: new Date().toISOString(),
      },
      prefer: 'return=minimal',
    });
    try {
      await rest(
        `connected_accounts?user_id=${eqFilter(userId)}&provider=eq.gmail`,
        {
          method: 'PATCH',
          body: {
            status: 'connected',
            last_synced_at: new Date().toISOString(),
          },
          prefer: 'return=minimal',
        },
      );
    } catch {
      // Metadata is informational.
    }
    ctx.stats.accountsProcessed++;
  } catch (error) {
    if (error instanceof GmailServerError && error.status === 404) {
      // History cursor expired: reset to the current mailbox history id.
      try {
        const profile = await getGmailProfile(accessToken);
        await rest(`automation_account_state?user_id=${eqFilter(userId)}`, {
          method: 'PATCH',
          body: {
            last_history_id: profile.historyId,
            last_polled_at: new Date().toISOString(),
            last_error: 'History cursor expired and was reset',
            updated_at: new Date().toISOString(),
          },
          prefer: 'return=minimal',
        });
      } catch {
        // Handled as a normal account error below.
      }
      ctx.stats.accountErrors++;
      return;
    }
    const info = classifyDeliveryFailure(error);
    ctx.stats.accountErrors++;
    const safeMessage = truncateText(info.message, 300);
    recordError(ctx.stats, `account: ${safeMessage}`);
    if (info.auth) {
      await markAccountNeedsReconnect(userId);
      if (!state?.last_error) {
        await notifyUser(ctx, userId, {
          type: 'automation_failed',
          title: 'Gmail needs to be reconnected',
          body: 'AutoMail could not access Gmail. Reconnect Gmail to resume scheduled email and automation.',
          actionRoute: '/more/settings',
          metadata: { reason: 'gmail_auth' },
        });
      }
    }
    try {
      await rest(`automation_account_state?user_id=${eqFilter(userId)}`, {
        method: 'PATCH',
        body: {
          last_error: safeMessage,
          last_polled_at: new Date().toISOString(),
          updated_at: new Date().toISOString(),
        },
        prefer: 'return=minimal',
      });
    } catch {
      // Ignore state update errors.
    }
  }
}

async function processIncomingMessage(
  ctx: RunContext,
  params: {
    credential: Credential;
    accessToken: string;
    messageId: string;
    getLabels: () => Promise<GmailLabel[]>;
  },
): Promise<void> {
  const { credential, accessToken, messageId, getLabels } = params;
  const userId = credential.user_id;
  const full = await getMessageFull(accessToken, messageId);
  const headers = parseHeaders(full.payload?.headers);
  const fromHeader = headers['from'] ?? '';
  const parsedFrom = parseAddress(fromHeader);
  const senderEmail = parsedFrom.email;
  const senderName = parsedFrom.name;
  if (!senderEmail) return;
  const subject = String(headers['subject'] ?? '');
  const rfcMessageId = String(headers['message-id'] ?? '').trim();
  const references = String(headers['references'] ?? '').trim();
  const snippet = String(full.snippet ?? '');
  const labelIds = Array.isArray(full.labelIds) ? full.labelIds.map(String) : [];
  const bodyText = extractBodyText(full.payload).slice(0, 12000);

  // Claim the deduplication ledger before any side effects.
  let ledgerId: string | null = null;
  try {
    const inserted = await rest<Array<{ id?: string }>>(
      'automation_processed_messages',
      {
        method: 'POST',
        prefer: 'resolution=ignore-duplicates,return=representation',
        body: {
          user_id: userId,
          account_id: credential.account_id || null,
          gmail_message_id: messageId,
          thread_id: full.threadId ?? null,
          rfc_message_id: rfcMessageId || null,
          references_header: references || null,
          sender_email: senderEmail,
          sender_name: senderName || null,
          subject,
          snippet,
          label_ids: labelIds,
          status: 'processed',
        },
      },
    );
    ledgerId = inserted?.[0]?.id ?? null;
  } catch (error) {
    recordError(ctx.stats, `ledger: ${errorMessage(error, 'failed')}`);
    return;
  }
  if (!ledgerId) return; // Already processed.

  ctx.stats.messagesProcessed++;

  let labelNames: string[] = [];
  try {
    const labels = await getLabels();
    const labelMap = new Map<string, string>();
    for (const label of labels) {
      if (label.id && label.name) labelMap.set(label.id, label.name);
    }
    labelNames = labelIds
      .map((id) => labelMap.get(id) ?? '')
      .filter((name) => name.length > 0);
  } catch {
    labelNames = [];
  }

  const incoming: IncomingMessage = {
    senderEmail,
    senderName,
    fromHeader,
    subject,
    snippet,
    bodyText,
    labelIds,
    labelNames,
    headers,
    hasAttachment: partHasAttachment(full.payload),
  };

  const now = new Date();

  // New email notification for inbox arrivals.
  if (labelIds.includes('INBOX')) {
    await notifyUser(ctx, userId, {
      type: 'new_email',
      title: `New email from ${truncateText(senderName || senderEmail, 70)}`,
      body: `${truncateText(subject || '(No subject)', 90)} — ${truncateText(
        snippet,
        140,
      )}`,
      actionRoute: `/message/${encodeURIComponent(messageId)}`,
      metadata: {
        messageId,
        threadId: full.threadId ?? null,
        senderEmail,
      },
    });
  }

  // Rules (labels, categories, read/star/archive triage).
  let rulesMatched = 0;
  if (labelIds.includes('INBOX')) {
    try {
      rulesMatched = await applyRulesForMessage(ctx, {
        userId,
        accessToken,
        messageId,
        full,
        incoming,
        getLabels,
      });
    } catch (error) {
      recordError(ctx.stats, `rules: ${errorMessage(error, 'failed')}`);
    }
  }

  // Auto-replies: at most one active/sent reply per Gmail thread.
  let autoReplyStatus = 'none';
  let autoReplyHistoryId: string | null = null;
  if (labelIds.includes('INBOX')) {
    let templates: TemplateRow[] = [];
    try {
      templates = await rest<TemplateRow[]>(
        `auto_reply_templates?user_id=${eqFilter(
          userId,
        )}&is_active=eq.true&select=*&order=created_at.desc&limit=5`,
      );
    } catch {
      templates = [];
    }
    if (templates?.length) {
      const template = templates.find((candidate) =>
        isAutoReplyEligible(candidate, incoming, credential.email, now),
      );
      if (template) {
        const rendered = renderAutoReply(template, incoming, now);
        let replyClaimed = false;
        try {
          const insertedHistory = await rest<Array<{ id?: string }>>(
            'auto_reply_history',
            {
              method: 'POST',
              prefer: 'return=representation',
              body: {
                user_id: userId,
                template_id: template.id ?? null,
                thread_id: full.threadId ?? null,
                gmail_message_id: messageId,
                sender_email: senderEmail,
                subject: rendered.subject,
                status: 'sending',
                attempts: 1,
              },
            },
          );
          autoReplyHistoryId = insertedHistory?.[0]?.id ?? null;
          replyClaimed = Boolean(autoReplyHistoryId);
        } catch (error) {
          if (error instanceof ApiError && error.status === 409) {
            // Another reply already exists for this thread — never duplicate.
            autoReplyStatus = 'skipped';
            if (ledgerId) {
              try {
                await rest(`automation_processed_messages?id=eq.${ledgerId}`, {
                  method: 'PATCH',
                  body: {
                    auto_reply_status: 'skipped',
                    rules_matched: rulesMatched,
                  },
                  prefer: 'return=minimal',
                });
              } catch {
                // Ignore ledger update failures.
              }
            }
          } else {
            recordError(ctx.stats, `auto-reply claim: ${errorMessage(error, 'failed')}`);
          }
        }

        if (replyClaimed && autoReplyHistoryId) {
          try {
            const replyReferences = [references, rfcMessageId]
              .filter((part) => part.length > 0)
              .join(' ');
            const sent = await sendGmailMessage(accessToken, {
              from: credential.email,
              to: senderEmail,
              subject: rendered.subject,
              body: rendered.body,
              inReplyTo: rfcMessageId || null,
              references: replyReferences || null,
              threadId: full.threadId ?? null,
            });
            autoReplyStatus = 'sent';
            await rest(`auto_reply_history?id=eq.${autoReplyHistoryId}`, {
              method: 'PATCH',
              body: {
                status: 'sent',
                replied_at: new Date().toISOString(),
                reply_message_id: sent.id || null,
                error_message: null,
              },
              prefer: 'return=minimal',
            });
            ctx.stats.autoRepliesSent++;
            await logActivity(
              userId,
              'auto_reply_sent',
              'auto_reply',
              autoReplyHistoryId,
              `Auto-reply sent to ${senderEmail} for "${truncateText(subject, 80)}"`,
              { threadId: full.threadId ?? null, messageId, replyMessageId: sent.id },
            );
            await notifyUser(ctx, userId, {
              type: 'automation_activity',
              title: `Auto-reply sent to ${truncateText(senderName || senderEmail, 60)}`,
              body: `Re: ${truncateText(subject || '(No subject)', 100)}`,
              actionRoute: '/more/automation',
              metadata: {
                autoReplyHistoryId,
                threadId: full.threadId ?? null,
                gmailMessageId: messageId,
              },
            });
          } catch (error) {
            const info = classifyDeliveryFailure(error);
            const failureMessage = truncateText(info.message, 300);
            autoReplyStatus = 'failed';
            ctx.stats.autoRepliesFailed++;
            if (info.auth) await markAccountNeedsReconnect(userId);
            try {
              await rest(`auto_reply_history?id=eq.${autoReplyHistoryId}`, {
                method: 'PATCH',
                body: { status: 'failed', error_message: failureMessage },
                prefer: 'return=minimal',
              });
            } catch {
              // Ignore history update errors.
            }
            await notifyUser(ctx, userId, {
              type: 'automation_failed',
              title: 'Auto-reply failed',
              body: `Could not reply to ${truncateText(senderName || senderEmail, 60)}: ${failureMessage}`,
              actionRoute: '/more/automation',
              metadata: { gmailMessageId: messageId, threadId: full.threadId ?? null },
            });
          }
        }
      } else if (isAutomatedMessage(incoming) || senderEmail === credential.email.toLowerCase()) {
        autoReplyStatus = 'skipped';
      }
    }
  }

  if (ledgerId) {
    try {
      await rest(`automation_processed_messages?id=eq.${ledgerId}`, {
        method: 'PATCH',
        body: {
          status: 'processed',
          rules_matched: rulesMatched,
          auto_reply_status: autoReplyStatus,
          auto_reply_history_id: autoReplyHistoryId,
        },
        prefer: 'return=minimal',
      });
    } catch {
      // The ledger claim already prevents duplicates.
    }
  }
}

// ---------------------------------------------------------------------------
// Entrypoint
// ---------------------------------------------------------------------------

Deno.serve(async (req: Request) => {
  const preflightResponse = preflight(req);
  if (preflightResponse) return preflightResponse;
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed.' }, 405);
  }

  const secret = (req.headers.get('x-cron-secret') ?? '').trim();
  if (!secret) {
    return jsonResponse({ error: 'Unauthorized.' }, 401);
  }
  try {
    const valid = await rpc<boolean>('verify_automation_engine_secret', {
      p_secret: secret,
    });
    if (valid !== true) {
      return jsonResponse({ error: 'Unauthorized.' }, 401);
    }
  } catch {
    return jsonResponse({ error: 'Authorization check failed.' }, 500);
  }

  let runId: string | null = null;
  try {
    runId = await rpc<string | null>('claim_automation_engine_run');
  } catch (error) {
    return jsonResponse(
      { error: errorMessage(error, 'Could not claim engine run.') },
      500,
    );
  }
  if (!runId) {
    return jsonResponse({ skipped: true, reason: 'engine_busy' }, 200);
  }

  const stats = newStats();
  const ctx: RunContext = {
    stats,
    credentials: new Map(),
    tokens: new Map(),
    prefs: new Map(),
  };

  let runError: string | null = null;
  try {
    await processScheduledEmails(ctx);
    await processReminders(ctx);

    let credentials: Credential[] = [];
    try {
      credentials = await rpc<Credential[]>('list_gmail_credentials');
    } catch (error) {
      recordError(ctx.stats, `credentials: ${errorMessage(error, 'failed')}`);
    }
    for (const credential of credentials ?? []) {
      if (!credential?.user_id || !credential?.refresh_token) continue;
      // Reuse the credential already returned by list_gmail_credentials.
      ctx.credentials.set(credential.user_id, {
        user_id: credential.user_id,
        account_id: String(credential.account_id ?? ''),
        email: String(credential.email ?? ''),
        refresh_token: credential.refresh_token,
      });
      try {
        await processAccount(ctx, ctx.credentials.get(credential.user_id)!);
      } catch (error) {
        ctx.stats.accountErrors++;
        recordError(ctx.stats, `account: ${errorMessage(error, 'failed')}`);
      }
    }
  } catch (error) {
    runError = truncateText(errorMessage(error, 'Engine run failed.'), 300);
    recordError(ctx.stats, runError);
  }

  try {
    await rest(`automation_engine_runs?id=eq.${runId}`, {
      method: 'PATCH',
      body: {
        finished_at: new Date().toISOString(),
        status: runError ? 'failed' : 'succeeded',
        stats,
        error_message: runError,
      },
      prefer: 'return=minimal',
    });
  } catch {
    // The stale-run reaper will clear the lock if this fails.
  }

  return jsonResponse({
    runId,
    status: runError ? 'failed' : 'succeeded',
    stats,
  });
});
