import test from 'node:test';
import assert from 'node:assert/strict';

import {
  ALL_CATEGORY_LABEL_IDS,
  MAX_AUTO_REPLY_ATTEMPTS,
  MAX_SCHEDULED_EMAIL_ATTEMPTS,
  base64EncodeUtf8,
  base64UrlEncodeUtf8,
  buildGmailSendBody,
  buildRawMime,
  categoryLabelId,
  classifyDeliveryFailure,
  decodeBase64ToBytes,
  describeConditions,
  describeRuleActions,
  isAutoReplyEligible,
  isAutomatedMessage,
  isNotificationCategoryEnabled,
  isSelfSender,
  isTemplateActiveAt,
  isWithinQuietHours,
  matchesConditions,
  nextRetryDelaySeconds,
  normalizeConditions,
  normalizeOutgoingAttachments,
  normalizeRuleActions,
  parseAddress,
  parseHeaders,
  renderAutoReply,
  sanitizeHeader,
  toStringList,
  truncateText,
  wrapBase64,
} from './engine_logic.ts';

function message(overrides: Record<string, unknown> = {}) {
  return {
    senderEmail: 'alerts@news.example',
    senderName: 'News Desk',
    fromHeader: '"News Desk" <alerts@news.example>',
    subject: 'Weekly Digest: Sale',
    snippet: 'Top stories for you',
    bodyText: 'Click here for the full details of the sale.',
    labelIds: ['INBOX', 'Label_1'],
    labelNames: ['Newsletters'],
    headers: {} as Record<string, string>,
    hasAttachment: true,
    ...overrides,
  };
}

test('engine constants and category mapping', () => {
  assert.equal(MAX_SCHEDULED_EMAIL_ATTEMPTS, 3);
  assert.equal(MAX_AUTO_REPLY_ATTEMPTS, 3);
  assert.equal(ALL_CATEGORY_LABEL_IDS.length, 5);
  assert.equal(categoryLabelId('primary'), 'CATEGORY_PERSONAL');
  assert.equal(categoryLabelId('Personal'), 'CATEGORY_PERSONAL');
  assert.equal(categoryLabelId('social'), 'CATEGORY_SOCIAL');
  assert.equal(categoryLabelId('promotion'), 'CATEGORY_PROMOTIONS');
  assert.equal(categoryLabelId('Promotions'), 'CATEGORY_PROMOTIONS');
  assert.equal(categoryLabelId('forum'), 'CATEGORY_FORUMS');
  assert.equal(categoryLabelId('updates'), 'CATEGORY_UPDATES');
  assert.equal(categoryLabelId(''), null);
  assert.equal(categoryLabelId('unknown'), null);
});

test('normalizeConditions applies defaults and lowercases values', () => {
  const empty = normalizeConditions(null);
  assert.deepEqual(empty, {
    from_contains: '',
    subject_contains: '',
    senders: [],
    subject_keywords: [],
    message_keywords: [],
    labels: [],
    exclude_labels: [],
    has_attachment: null,
  });

  const normalized = normalizeConditions({
    from_contains: '  Alerts@ ',
    subject_contains: ' Weekly ',
    senders: ['Billing@', '  ', 'Alerts@'],
    subject_keywords: 'Sale, Digest\nUrgent',
    message_keywords: ['Click Here'],
    labels: ['inbox', 'category_updates'],
    exclude_labels: ['spam', 'trash'],
    has_attachment: true,
  });
  assert.equal(normalized.from_contains, 'alerts@');
  assert.equal(normalized.subject_contains, 'weekly');
  assert.deepEqual(normalized.senders, ['billing@', 'alerts@']);
  assert.deepEqual(normalized.subject_keywords, ['sale', 'digest', 'urgent']);
  assert.deepEqual(normalized.message_keywords, ['click here']);
  assert.deepEqual(normalized.labels, ['INBOX', 'CATEGORY_UPDATES']);
  assert.deepEqual(normalized.exclude_labels, ['SPAM', 'TRASH']);
  assert.equal(normalized.has_attachment, true);
});

test('matchesConditions evaluates every supported condition key', () => {
  const msg = message();
  assert.equal(matchesConditions({}, msg), true);
  assert.equal(matchesConditions(null, msg), true);

  assert.equal(matchesConditions({ from_contains: 'news.example' }, msg), true);
  assert.equal(matchesConditions({ from_contains: 'billing' }, msg), false);

  assert.equal(matchesConditions({ senders: ['billing@', 'news.example'] }, msg), true);
  assert.equal(matchesConditions({ senders: ['billing@'] }, msg), false);

  assert.equal(matchesConditions({ subject_contains: 'digest' }, msg), true);
  assert.equal(matchesConditions({ subject_contains: 'invoice' }, msg), false);

  assert.equal(matchesConditions({ subject_keywords: ['sale', 'missing'] }, msg), true);
  assert.equal(matchesConditions({ subject_keywords: ['invoice'] }, msg), false);

  assert.equal(matchesConditions({ message_keywords: ['full details'] }, msg), true);
  assert.equal(matchesConditions({ message_keywords: ['unrelated'] }, msg), false);

  assert.equal(matchesConditions({ labels: ['inbox'] }, msg), true);
  assert.equal(matchesConditions({ labels: ['newsletters'] }, msg), true);
  assert.equal(matchesConditions({ labels: ['INBOX', 'NEWSLETTERS'] }, msg), true);
  assert.equal(matchesConditions({ labels: ['INBOX', 'MISSING'] }, msg), false);

  assert.equal(matchesConditions({ exclude_labels: ['INBOX'] }, msg), false);
  assert.equal(matchesConditions({ exclude_labels: ['SPAM'] }, msg), true);

  assert.equal(matchesConditions({ has_attachment: true }, msg), true);
  assert.equal(matchesConditions({ has_attachment: false }, msg), false);
  assert.equal(
    matchesConditions({ has_attachment: false }, message({ hasAttachment: false })),
    true,
  );
  assert.equal(
    matchesConditions({ from_contains: 'news.example', has_attachment: false }, msg),
    false,
  );
});

test('normalizeRuleActions and describeRuleActions summarize actions', () => {
  assert.deepEqual(normalizeRuleActions({}), {
    addLabel: '',
    category: '',
    markRead: false,
    archive: false,
    star: false,
  });
  const actions = normalizeRuleActions({
    label: 'News',
    category: 'Promotions',
    mark_read: true,
    star: true,
    archive: true,
  });
  assert.deepEqual(actions, {
    addLabel: 'News',
    category: 'promotions',
    markRead: true,
    archive: true,
    star: true,
  });
  assert.deepEqual(describeRuleActions(actions), [
    'Label: News',
    'Category: promotions',
    'Mark as read',
    'Star',
    'Archive from inbox',
  ]);
  assert.deepEqual(describeRuleActions(normalizeRuleActions({})), []);

  const preferred = normalizeRuleActions({ add_label: 'Primary', label: 'Legacy' });
  assert.equal(preferred.addLabel, 'Primary');
});

test('describeConditions explains configured conditions', () => {
  assert.deepEqual(describeConditions({}), []);
  const parts = describeConditions({
    from_contains: 'news',
    senders: ['a@b.c'],
    subject_contains: 'digest',
    subject_keywords: ['sale'],
    message_keywords: ['click'],
    labels: ['INBOX'],
    exclude_labels: ['SPAM'],
    has_attachment: false,
  });
  assert.deepEqual(parts, [
    'From contains "news"',
    'Senders: a@b.c',
    'Subject contains "digest"',
    'Subject keywords: sale',
    'Message keywords: click',
    'Labels: INBOX',
    'Exclude labels: SPAM',
    'No attachment',
  ]);
  assert.deepEqual(describeConditions({ has_attachment: true }), ['Has attachment']);
});

test('parseAddress and parseHeaders handle real-world headers', () => {
  assert.deepEqual(parseAddress('"Anita Sharma" <anita.sharma@example.com>'), {
    name: 'Anita Sharma',
    email: 'anita.sharma@example.com',
  });
  assert.deepEqual(parseAddress('mailto:test@example.com'), {
    name: '',
    email: 'test@example.com',
  });
  assert.deepEqual(parseAddress('plain@example.com'), {
    name: '',
    email: 'plain@example.com',
  });
  assert.deepEqual(parseAddress(''), { name: '', email: '' });

  const headers = parseHeaders([
    { name: 'Message-ID', value: '<one@example.com>' },
    { name: 'message-id', value: '<duplicate@example.com>' },
    { name: ' Subject ', value: 'Hello' },
    { name: '', value: 'ignored' },
  ]);
  assert.deepEqual(headers, {
    'message-id': '<one@example.com>',
    subject: 'Hello',
  });
});

test('isAutomatedMessage detects bulk, list and no-reply mail', () => {
  assert.equal(isAutomatedMessage(message()), false);
  assert.equal(
    isAutomatedMessage(message({ headers: { 'auto-submitted': 'auto-replied' } })),
    true,
  );
  assert.equal(
    isAutomatedMessage(message({ headers: { 'auto-submitted': 'no' } })),
    false,
  );
  assert.equal(
    isAutomatedMessage(message({ headers: { precedence: 'bulk' } })),
    true,
  );
  assert.equal(
    isAutomatedMessage(message({ headers: { 'list-unsubscribe': '<mailto:x@y>' } })),
    true,
  );
  assert.equal(
    isAutomatedMessage(message({ headers: { 'x-autoreply': 'yes' } })),
    true,
  );
  assert.equal(
    isAutomatedMessage(message({ senderEmail: 'no-reply@shop.example' })),
    true,
  );
  assert.equal(
    isAutomatedMessage(message({ senderEmail: 'do-not-reply+promo@shop.example' })),
    true,
  );
  assert.equal(
    isAutomatedMessage(message({ senderEmail: 'notifications@example.org' })),
    true,
  );
  assert.equal(
    isAutomatedMessage(message({ senderEmail: 'anita@example.com' })),
    false,
  );
});

test('isSelfSender compares case-insensitively', () => {
  const msg = message({ senderEmail: 'Anita@Example.com' });
  assert.equal(isSelfSender(msg, 'anita@example.com'), true);
  assert.equal(isSelfSender(msg, 'other@example.com'), false);
  assert.equal(isSelfSender(msg, ''), false);
});

test('isTemplateActiveAt respects active flag and schedule boundaries', () => {
  const now = new Date('2026-12-19T12:00:00Z');
  assert.equal(isTemplateActiveAt({ is_active: false }, now), false);
  assert.equal(isTemplateActiveAt({ is_active: true }, now), true);
  assert.equal(
    isTemplateActiveAt(
      { is_active: true, start_at: '2026-12-19T13:00:00Z' },
      now,
    ),
    false,
  );
  assert.equal(
    isTemplateActiveAt(
      { is_active: true, start_at: '2026-12-19T11:00:00Z' },
      now,
    ),
    true,
  );
  assert.equal(
    isTemplateActiveAt(
      { is_active: true, end_at: '2026-12-19T12:00:00Z' },
      now,
    ),
    false,
  );
  assert.equal(
    isTemplateActiveAt(
      { is_active: true, start_at: '2026-12-19T11:00:00Z', end_at: '2026-12-19T13:00:00Z' },
      now,
    ),
    true,
  );
});

test('renderAutoReply replaces placeholders and sanitizes headers', () => {
  const now = new Date('2026-12-19T12:00:00Z');
  const rendered = renderAutoReply(
    {
      subject: 'Away: {{subject}}\r\nInjected: yes',
      body: 'Hi {{sender_name}} ({{sender}}), I will reply after {{date}}. Re: {{subject}}',
    },
    message({ senderEmail: 'client@example.com', senderName: 'Priya', subject: 'Invoice 42' }),
    now,
  );
  assert.equal(rendered.subject, 'Away: Invoice 42 Injected: yes');
  assert.equal(
    rendered.body,
    'Hi Priya (client@example.com), I will reply after 2026-12-19. Re: Invoice 42',
  );

  const fallback = renderAutoReply({ subject: '', body: 'Thanks' }, message(), now);
  assert.equal(fallback.subject, 'Re: Weekly Digest: Sale');

  const alreadyRe = renderAutoReply(
    { subject: '', body: 'Thanks' },
    message({ subject: 'Re: Existing' }),
    now,
  );
  assert.equal(alreadyRe.subject, 'Re: Existing');

  const emptySubject = renderAutoReply(
    { subject: '', body: 'Thanks' },
    message({ subject: '' }),
    now,
  );
  assert.equal(emptySubject.subject, 'Re: (No subject)');
});

test('isAutoReplyEligible blocks self, automated, inactive and mismatched mail', () => {
  const now = new Date('2026-12-19T12:00:00Z');
  const template = {
    subject: 'Re: {{subject}}',
    body: 'Thanks for your message, {{sender_name}}.',
    is_active: true,
    conditions: { subject_keywords: ['digest'] },
  };
  const incoming = message();
  assert.equal(
    isAutoReplyEligible(template, incoming, 'owner@other.example', now),
    true,
  );
  assert.equal(
    isAutoReplyEligible(template, message({ senderEmail: 'owner@other.example' }), 'owner@other.example', now),
    false,
  );
  assert.equal(
    isAutoReplyEligible(template, message({ headers: { precedence: 'bulk' } }), 'owner@other.example', now),
    false,
  );
  assert.equal(
    isAutoReplyEligible({ ...template, is_active: false }, incoming, 'owner@other.example', now),
    false,
  );
  assert.equal(
    isAutoReplyEligible(
      { ...template, conditions: { subject_keywords: ['invoice'] } },
      incoming,
      'owner@other.example',
      now,
    ),
    false,
  );
  assert.equal(
    isAutoReplyEligible({ ...template, body: '   ' }, incoming, 'owner@other.example', now),
    false,
  );
  assert.equal(
    isAutoReplyEligible(
      { ...template, start_at: '2026-12-20T00:00:00Z' },
      incoming,
      'owner@other.example',
      now,
    ),
    false,
  );
});

test('isWithinQuietHours handles overnight windows and UTC offsets', () => {
  const at = (iso: string) => new Date(iso);
  assert.equal(
    isWithinQuietHours(
      { quiet_hours_start: '22:00:00', quiet_hours_end: '07:00:00', utc_offset_minutes: 0 },
      at('2026-12-19T23:00:00Z'),
    ),
    true,
  );
  assert.equal(
    isWithinQuietHours(
      { quiet_hours_start: '22:00:00', quiet_hours_end: '07:00:00', utc_offset_minutes: 0 },
      at('2026-12-19T06:59:00Z'),
    ),
    true,
  );
  assert.equal(
    isWithinQuietHours(
      { quiet_hours_start: '22:00:00', quiet_hours_end: '07:00:00', utc_offset_minutes: 0 },
      at('2026-12-19T07:00:00Z'),
    ),
    false,
  );
  assert.equal(
    isWithinQuietHours(
      { quiet_hours_start: '09:00', quiet_hours_end: '17:00', utc_offset_minutes: 0 },
      at('2026-12-19T10:00:00Z'),
    ),
    true,
  );
  assert.equal(
    isWithinQuietHours(
      { quiet_hours_start: '09:00', quiet_hours_end: '17:00', utc_offset_minutes: 0 },
      at('2026-12-19T17:00:00Z'),
    ),
    false,
  );
  // 23:00 UTC at UTC+05:30 is 04:30 local, inside 22:00-07:00.
  assert.equal(
    isWithinQuietHours(
      { quiet_hours_start: '22:00', quiet_hours_end: '07:00', utc_offset_minutes: 330 },
      at('2026-12-19T23:00:00Z'),
    ),
    true,
  );
  // 20:00 UTC at UTC+05:30 is 01:30 local, outside 09:00-17:00.
  assert.equal(
    isWithinQuietHours(
      { quiet_hours_start: '09:00', quiet_hours_end: '17:00', utc_offset_minutes: 330 },
      at('2026-12-19T20:00:00Z'),
    ),
    false,
  );
  assert.equal(
    isWithinQuietHours(
      { quiet_hours_start: '08:00', quiet_hours_end: '08:00', utc_offset_minutes: 0 },
      at('2026-12-19T08:00:00Z'),
    ),
    false,
  );
  assert.equal(isWithinQuietHours({}, at('2026-12-19T08:00:00Z')), false);
});

test('isNotificationCategoryEnabled respects defaults and toggles', () => {
  assert.equal(isNotificationCategoryEnabled({}, 'new_email'), true);
  assert.equal(isNotificationCategoryEnabled({}, 'scheduled_email'), true);
  assert.equal(isNotificationCategoryEnabled({}, 'automation_activity'), true);
  assert.equal(isNotificationCategoryEnabled({ new_email: false }, 'new_email'), false);
  assert.equal(
    isNotificationCategoryEnabled({ scheduled_email: false }, 'scheduled_email'),
    false,
  );
  assert.equal(
    isNotificationCategoryEnabled({ automation_activity: false }, 'automation_activity'),
    false,
  );
  assert.equal(
    isNotificationCategoryEnabled({ automation_activity: false }, 'automation_failed'),
    false,
  );
  assert.equal(
    isNotificationCategoryEnabled({ automation_activity: false }, 'reminder'),
    true,
  );
  assert.equal(
    isNotificationCategoryEnabled({ automation_activity: false }, 'system'),
    true,
  );
});

test('nextRetryDelaySeconds backs off then caps', () => {
  assert.equal(nextRetryDelaySeconds(0), 60);
  assert.equal(nextRetryDelaySeconds(1), 60);
  assert.equal(nextRetryDelaySeconds(2), 300);
  assert.equal(nextRetryDelaySeconds(3), 900);
  assert.equal(nextRetryDelaySeconds(10), 900);
});

test('classifyDeliveryFailure identifies auth and retryable failures', () => {
  const withFields = (message: string, fields: Record<string, unknown>) =>
    Object.assign(new Error(message), fields);

  const auth = classifyDeliveryFailure(withFields('Token expired', { code: 'invalid_grant' }));
  assert.equal(auth.auth, true);
  assert.equal(auth.retryable, false);

  const unauthorized = classifyDeliveryFailure(withFields('Unauthorized', { status: 401 }));
  assert.equal(unauthorized.auth, true);
  assert.equal(unauthorized.retryable, false);

  const rateLimited = classifyDeliveryFailure(withFields('Too many', { status: 429 }));
  assert.equal(rateLimited.retryable, true);
  assert.equal(rateLimited.auth, false);

  const server = classifyDeliveryFailure(withFields('Backend down', { status: 503 }));
  assert.equal(server.retryable, true);
  assert.equal(server.auth, false);

  const badRequest = classifyDeliveryFailure(withFields('Invalid recipient', { status: 400 }));
  assert.equal(badRequest.retryable, false);
  assert.equal(badRequest.auth, false);

  const network = classifyDeliveryFailure(new TypeError('fetch failed'));
  assert.equal(network.retryable, true);
  assert.equal(network.auth, false);

  const fallback = classifyDeliveryFailure('not an error');
  assert.equal(fallback.retryable, true);
  assert.equal(fallback.message, 'Delivery failed. Please try again.');

  const multiline = classifyDeliveryFailure(new Error('line one\nline two'));
  assert.equal(multiline.message, 'line one line two');
});

test('truncateText, sanitizeHeader and toStringList normalize input', () => {
  assert.equal(truncateText('  hello   world  ', 50), 'hello world');
  assert.equal(truncateText('abcdefghij', 5), 'abcd…');
  assert.equal(truncateText(null, 5), '');
  assert.equal(sanitizeHeader('Hello\r\nBcc: evil@example.com'), 'Hello Bcc: evil@example.com');
  assert.deepEqual(toStringList(' a, b\nc ; d '), ['a', 'b', 'c ; d']);
  assert.deepEqual(toStringList([' a ', '', 'b']), ['a', 'b']);
  assert.deepEqual(toStringList(42), []);
});

test('normalizeOutgoingAttachments sanitizes metadata and skips blanks', () => {
  const list = normalizeOutgoingAttachments([
    {
      filename: 'report"\n.pdf',
      mimeType: 'application/pdf',
      data: 'QUJD',
    },
    { name: 'photo.png', content_base64: 'REVG' },
    { filename: 'empty.txt', data: '   ' },
    'not-an-object',
  ]);
  assert.equal(list.length, 2);
  assert.equal(list[0].filename, 'report_.pdf');
  assert.equal(list[0].mimeType, 'application/pdf');
  assert.equal(list[0].base64, 'QUJD');
  assert.equal(list[1].filename, 'photo.png');
  assert.equal(list[1].mimeType, 'application/octet-stream');
  assert.equal(list[1].base64, 'REVG');
});

test('MIME builder creates plain, reply and multipart messages', () => {
  const plain = buildRawMime({
    from: 'owner@example.com',
    to: 'client@example.com',
    cc: 'copy@example.com',
    bcc: 'hidden@example.com',
    subject: 'Héllo wörld',
    body: 'Line one\nLine two',
    messageId: '<abc@example.com>',
    inReplyTo: '<parent@example.com>',
    references: '<root@example.com> <parent@example.com>',
    date: new Date('2026-12-19T12:00:00Z'),
  });
  assert.match(plain, /^From: owner@example\.com\r\nTo: client@example\.com/);
  assert.match(plain, /\r\nCc: copy@example\.com\r\n/);
  assert.match(plain, /\r\nBcc: hidden@example\.com\r\n/);
  assert.match(plain, /\r\nSubject: =\?UTF-8\?B\?/);
  assert.match(plain, /\r\nMessage-ID: <abc@example\.com>\r\n/);
  assert.match(plain, /\r\nIn-Reply-To: <parent@example\.com>\r\n/);
  assert.match(plain, /\r\nReferences: <root@example\.com> <parent@example\.com>\r\n/);
  assert.match(plain, /Content-Type: text\/plain; charset="UTF-8"/);

  const bodyStart = plain.indexOf('\r\n\r\n') + 4;
  const encodedBody = plain.slice(bodyStart).replace(/\r\n/g, '');
  assert.equal(
    Buffer.from(encodedBody, 'base64').toString('utf8'),
    'Line one\nLine two',
  );

  const multipart = buildRawMime({
    from: 'owner@example.com',
    to: 'client@example.com',
    subject: 'Attached',
    body: 'See attached',
    attachments: [
      { filename: 'résumé.pdf', mimeType: 'application/pdf', base64: 'QUJD' },
    ],
  });
  assert.match(multipart, /Content-Type: multipart\/mixed; boundary="automail_/);
  assert.match(multipart, /filename="r_sum_.pdf"; filename\*=UTF-8''r%C3%A9sum%C3%A9\.pdf/);
  assert.match(multipart, /--automail_[A-Za-z0-9_-]+--$/);

  assert.throws(() => buildRawMime({ from: '', to: 'a@b.c', subject: 'x', body: 'y' }));

  const sendBody = buildGmailSendBody({
    from: 'owner@example.com',
    to: 'client@example.com',
    subject: 'Hi',
    body: 'Body',
    threadId: 'thread-1',
  });
  assert.equal(sendBody.threadId, 'thread-1');
  const decoded = Buffer.from(sendBody.raw, 'base64url').toString('utf8');
  assert.match(decoded, /^From: owner@example\.com\r\nTo: client@example\.com/);
  const withoutThread = buildGmailSendBody({
    from: 'owner@example.com',
    to: 'client@example.com',
    subject: 'Hi',
    body: 'Body',
  });
  assert.equal(withoutThread.threadId, undefined);
});

test('base64 helpers round-trip UTF-8 content', () => {
  const text = 'Hello, résumé — 你好';
  const encoded = base64UrlEncodeUtf8(text);
  assert.doesNotMatch(encoded, /[+/=]/);
  assert.equal(Buffer.from(encoded, 'base64url').toString('utf8'), text);
  assert.equal(Buffer.from(base64EncodeUtf8(text), 'base64').toString('utf8'), text);

  const bytes = decodeBase64ToBytes(`data:text/plain;base64,${base64EncodeUtf8(text)}`);
  assert.equal(new TextDecoder().decode(bytes), text);
  assert.equal(decodeBase64ToBytes('').length, 0);

  assert.equal(wrapBase64('abcdefghij', 4), 'abcd\r\nefgh\r\nij');
});
