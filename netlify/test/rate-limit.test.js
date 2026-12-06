// Per-user request limits: counting, windows, failing open, sweeping old
// counters, and the 429 answer from every function that uses them.
const test = require('node:test');
const assert = require('node:assert');
const { allow, limiter, sweepCounters, RULES } = require('../lib/rate-limit');
const { handlePush } = require('../lib/push-core');
const { handleLinkEmail } = require('../lib/link-email-core');
const { handleAttachments } = require('../lib/attachments-core');

const NOW = 1_800_000_000_000;
const MINUTE = 60 * 1000;

/** Netlify Blobs stand-in with ETags and conditional writes. */
function store() {
  const m = new Map();
  const tags = new Map();
  let n = 0;
  return {
    m,
    async getWithMetadata(k) {
      return m.has(k) ? { data: JSON.parse(m.get(k)), etag: tags.get(k), metadata: {} } : null;
    },
    async setJSON(k, v, opts = {}) {
      if (opts.onlyIfNew && m.has(k)) return { modified: false };
      if (opts.onlyIfMatch && tags.get(k) !== opts.onlyIfMatch) return { modified: false };
      m.set(k, JSON.stringify(v));
      tags.set(k, `e${++n}`);
      return { modified: true, etag: tags.get(k) };
    },
    async list({ prefix }) { return { blobs: [...m.keys()].filter((k) => k.startsWith(prefix)).map((key) => ({ key })) }; },
    async delete(k) { m.delete(k); },
  };
}

test('allows up to the per-minute limit, then refuses', async () => {
  const s = store();
  const max = RULES.push[0].max;
  for (let i = 0; i < max; i++) assert.equal(await allow(s, 'push', 'u1', NOW), true, `request ${i + 1}`);
  assert.equal(await allow(s, 'push', 'u1', NOW), false);
  assert.equal(await allow(s, 'push', 'u1', NOW), false);
});

test('a refused request does not count', async () => {
  const s = store();
  const max = RULES['link-email'][0].max;
  for (let i = 0; i < max + 5; i++) await allow(s, 'link-email', 'adm', NOW);
  const key = [...s.m.keys()][0];
  assert.equal(JSON.parse(s.m.get(key)).c, max);
});

test('each user and each function has its own counter', async () => {
  const s = store();
  const max = RULES.push[0].max;
  for (let i = 0; i < max; i++) await allow(s, 'push', 'u1', NOW);
  assert.equal(await allow(s, 'push', 'u1', NOW), false);
  assert.equal(await allow(s, 'push', 'u2', NOW), true);
  assert.equal(await allow(s, 'attachments', 'u1', NOW), true);
});

test('a new minute starts fresh, but the hourly cap still applies', async () => {
  const s = store();
  const [perMin, perHour] = RULES.push;
  const start = Math.floor(NOW / perHour.windowMs) * perHour.windowMs;
  let allowed = 0;
  for (let minute = 0; minute < 60; minute++) {
    for (let i = 0; i < perMin.max; i++) {
      if (await allow(s, 'push', 'u1', start + minute * MINUTE)) allowed++;
    }
  }
  assert.equal(allowed, perHour.max);
  // Next hour: allowed again.
  assert.equal(await allow(s, 'push', 'u1', start + 60 * MINUTE), true);
});

test('if the counter store fails, the request is allowed and logged', async () => {
  const logs = [];
  const broken = { async getWithMetadata() { throw new Error('blobs down'); }, async setJSON() {} };
  assert.equal(await allow(broken, 'push', 'u1', NOW, (e) => logs.push(e)), true);
  assert.equal(logs[0].event, 'rate_limit_store_error');
});

test('requests arriving at the same moment are all counted', async () => {
  const s = store();
  const max = RULES.push[0].max;
  const results = await Promise.all(Array.from({ length: 10 }, () => allow(s, 'push', 'u1', NOW)));
  assert.ok(results.every(Boolean));
  const minuteKey = [...s.m.keys()].find((k) => k.includes('/60000/'));
  assert.equal(JSON.parse(s.m.get(minuteKey)).c, 10);
  for (let i = 10; i < max; i++) await allow(s, 'push', 'u1', NOW);
  assert.equal(await allow(s, 'push', 'u1', NOW), false);
});

test('a flood at the same moment never gets more than the limit through', async () => {
  const s = store();
  const max = RULES.push[0].max;
  const results = await Promise.all(Array.from({ length: max + 10 }, () => allow(s, 'push', 'u1', NOW)));
  const allowed = results.filter(Boolean).length;
  assert.ok(allowed > 0 && allowed <= max, `allowed ${allowed}`);
});

test('unknown function name is a programming error', async () => {
  await assert.rejects(allow(store(), 'nope', 'u1', NOW));
});

test('sweep deletes counters of windows that ended over 2 hours ago only', async () => {
  const s = store();
  await allow(s, 'push', 'u1', NOW - 4 * 60 * MINUTE);
  await allow(s, 'push', 'u1', NOW);
  await s.setJSON('attachments-unrelated', { x: 1 });
  const before = s.m.size;
  const r = await sweepCounters(s, NOW);
  assert.equal(r.removedCounters, 2);
  assert.equal(s.m.size, before - 2);
  assert.ok(s.m.has('attachments-unrelated'));
  assert.equal(await allow(s, 'push', 'u1', NOW), true);
});

const refuse = async () => false;

test('send-push answers 429 when the user is over the limit', async () => {
  const r = await handlePush(
    { idToken: 'valid:u1', body: { kind: 'message', chatId: 'c', messageId: 'm' } },
    { auth: { async verifyIdToken() { return { uid: 'u1' }; } }, now: NOW, limit: refuse },
  );
  assert.equal(r.status, 429);
  assert.match(r.json.error, /Too many requests/);
});

test('link-email answers 429 before doing anything else', async () => {
  const r = await handleLinkEmail(
    { idToken: 'token-adm', body: {} },
    { auth: { async verifyIdToken() { return { uid: 'adm' }; } }, db: null, now: NOW, limit: refuse },
  );
  assert.equal(r.status, 429);
});

test('attachments answers 429 when the user is over the limit', async () => {
  const r = await handleAttachments(
    { idToken: 'tok-u1', body: { action: 'download', errandId: 'e1', attachmentId: 'a1' } },
    { auth: { async verifyIdToken() { return { uid: 'u1' }; } }, now: NOW, limit: refuse, log: () => {} },
  );
  assert.equal(r.status, 429);
});

test('signed-out requests are refused with 401 and never counted', async () => {
  const s = store();
  const limit = limiter(s, 'push', NOW);
  const r = await handlePush(
    { idToken: 'bad', body: { kind: 'message' } },
    { auth: { async verifyIdToken() { throw new Error('bad'); } }, now: NOW, limit },
  );
  assert.equal(r.status, 401);
  assert.equal(s.m.size, 0);
});
