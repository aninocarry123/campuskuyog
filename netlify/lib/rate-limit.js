'use strict';
/**
 * Per-user request limits for the Netlify functions, counted in Netlify
 * Blobs (included in the free plan). Each limit is a fixed time window with
 * one small counter per user, function and window. A refused request does
 * not count. Functions must open the store with strong consistency, or
 * counts read back stale and the limit never trips. If the counter store
 * itself fails, the request is allowed and the failure is logged, so a
 * storage hiccup never locks students out.
 */

const MINUTE = 60 * 1000;
const HOUR = 60 * MINUTE;

const RULES = {
  // Uploads go in 2 MB parts: 5 files of 10 MB is about 30 requests, so a
  // real user stays far below these.
  attachments: [
    { windowMs: MINUTE, max: 120 },
    { windowMs: HOUR, max: 1200 },
  ],
  push: [
    { windowMs: MINUTE, max: 30 },
    { windowMs: HOUR, max: 300 },
  ],
  // Admin management (per Super Admin).
  admin: [
    { windowMs: MINUTE, max: 30 },
    { windowMs: HOUR, max: 300 },
  ],
  // Super Admin setup secret guesses (per account).
  'admin-bootstrap': [
    { windowMs: MINUTE, max: 3 },
    { windowMs: HOUR, max: 10 },
  ],
  // Access code guesses while not signed in (per IP address).
  'admin-redeem': [
    { windowMs: MINUTE, max: 5 },
    { windowMs: HOUR, max: 30 },
  ],
  // Failed-login reports (per IP address, then per account).
  'sign-in-failed': [
    { windowMs: MINUTE, max: 10 },
    { windowMs: HOUR, max: 60 },
  ],
  'sign-in-failed-account': [
    { windowMs: HOUR, max: 20 },
  ],
};

const MESSAGE = 'Too many requests. Wait a minute and try again.';
const PREFIX = 'rl/';
const KEEP_MS = 2 * HOUR;

const keyFor = (name, uid, windowMs, n) => `${PREFIX}${name}/${uid}/${windowMs}/${n}`;

const read = async (store, key) => {
  const r = await store.getWithMetadata(key, { type: 'json' });
  return { c: r && r.data && Number.isInteger(r.data.c) ? r.data.c : 0, etag: r ? r.etag : null };
};

/**
 * Adds one to a counter and returns the new count, or null if it could not
 * be saved. The write only succeeds if nobody changed the counter since it
 * was read (ETag check), otherwise it reads again, so every request that
 * arrives at the same moment gets its own exact number.
 */
async function bump(store, key, first) {
  let cur = first;
  for (let i = 0; i < 20; i++) {
    const opts = cur.etag ? { onlyIfMatch: cur.etag } : { onlyIfNew: true };
    const res = await store.setJSON(key, { c: cur.c + 1 }, opts);
    if (!res || res.modified !== false) return cur.c + 1;
    cur = await read(store, key);
  }
  return null;
}

/**
 * Counts one request by [uid] to function [name]. Returns false when any of
 * that function's limits is used up. Requests already over the limit are
 * refused without writing anything.
 */
async function allow(store, name, uid, now, log = () => {}) {
  const rules = RULES[name];
  if (!rules) throw new Error(`No rate limit rules for ${name}`);
  const refuse = () => {
    log({ event: 'rate_limited', fn: name, uid });
    return false;
  };
  try {
    const keys = rules.map((r) => keyFor(name, uid, r.windowMs, Math.floor(now / r.windowMs)));
    const current = await Promise.all(keys.map((k) => read(store, k)));
    if (current.some((cur, i) => cur.c >= rules[i].max)) return refuse();
    const counts = await Promise.all(keys.map((k, i) => bump(store, k, current[i])));
    // A counter nobody could update after 20 tries means a flood of
    // requests from this one user at the same moment.
    if (counts.some((c, i) => c === null || c > rules[i].max)) return refuse();
    return true;
  } catch (e) {
    log({ event: 'rate_limit_store_error', fn: name, error: String(e && e.message) });
    return true;
  }
}

/** Builds the deps.limit hook the function cores call after sign-in. */
function limiter(store, name, now, log) {
  return (uid) => allow(store, name, uid, now, log);
}

/** Scheduled: deletes counters of windows that ended over 2 hours ago. */
async function sweepCounters(store, now) {
  const { blobs } = await store.list({ prefix: PREFIX });
  let removed = 0;
  for (const { key } of blobs) {
    const parts = key.split('/');
    const windowMs = Number(parts[parts.length - 2]);
    const n = Number(parts[parts.length - 1]);
    if (!Number.isFinite(windowMs) || !Number.isFinite(n)) continue;
    if ((n + 1) * windowMs < now - KEEP_MS) {
      await store.delete(key);
      removed++;
    }
  }
  return { removedCounters: removed };
}

module.exports = { allow, limiter, sweepCounters, RULES, MESSAGE };
