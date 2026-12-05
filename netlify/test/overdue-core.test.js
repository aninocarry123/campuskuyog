// Unit tests for the overdue / unanswered-cancellation watcher with an
// in-memory Firestore (same schedule as the expiry job).
const test = require('node:test');
const assert = require('node:assert/strict');
const { watchRunning, responseMinutes } = require('../lib/overdue-core');
const { fakeDb, fakeMessaging } = require('./fakes');

const NOW = 1_800_000_000_000;
const MIN = 60_000;

const errand = (extra) => ({
  number: 'E1021', requesterId: 'req', runnerId: 'run',
  status: 'awaiting_delivery', hasReceipt: true, actualCost: 12,
  createdAt: NOW - 120 * MIN, timeLimitMinutes: 30, deadlineAt: NOW + 30 * MIN,
  ...extra,
});

function world(extra = {}) {
  return fakeDb({
    'students/req': { notifPrefs: {} },
    'students/run': { notifPrefs: {} },
    'students/req/devices/tokReq': { token: 'tokReq' },
    'students/run/devices/tokRun': { token: 'tokRun' },
    ...extra,
  });
}

const notes = (db) =>
  [...db.docs.keys()].filter((k) => k.startsWith('notifications/')).map((k) => db.data(k));

test('an unanswered request is sent to USG/OSA after 30 minutes', async () => {
  const db = world({
    'errands/stuck': errand({
      cancelRequestedBy: 'run', cancelRequestReason: 'ass',
      cancelRequestedAt: NOW - 31 * MIN,
    }),
  });
  const messaging = fakeMessaging();
  const res = await watchRunning({ db, messaging, now: NOW });
  assert.equal(res.escalated, 1);
  const e = db.data('errands/stuck');
  assert.equal(e.cancelEscalatedAt, NOW);
  assert.equal(e.cancelEscalation, 'no_response');
  assert.equal(e.cancelEscalatedBy, 'system');
  // Never cancelled by the job; records untouched.
  assert.equal(e.status, 'awaiting_delivery');
  assert.equal(e.actualCost, 12);
  assert.equal(e.cancelRequestedBy, 'run');
  // Both students are told, in the app and on the phone.
  assert.deepEqual(notes(db).map((n) => n.toUid).sort(), ['req', 'run']);
  assert.match(notes(db)[0].title, /USG\/OSA/);
  assert.deepEqual(messaging.sent.map((m) => m.tokens[0]).sort(), ['tokReq', 'tokRun']);
});

test('not before the 30 minutes are up', async () => {
  const db = world({
    'errands/e': errand({ cancelRequestedBy: 'run', cancelRequestedAt: NOW - 29 * MIN }),
  });
  const res = await watchRunning({ db, messaging: fakeMessaging(), now: NOW });
  assert.equal(res.escalated, 0);
  assert.equal(db.data('errands/e').cancelEscalatedAt, undefined);
});

test('the reply window is configurable', async () => {
  assert.equal(responseMinutes({}), 30);
  assert.equal(responseMinutes({ CANCEL_RESPONSE_MINUTES: '45' }), 45);
  assert.equal(responseMinutes({ CANCEL_RESPONSE_MINUTES: 'x' }), 30);
  assert.equal(responseMinutes({ CANCEL_RESPONSE_MINUTES: '1' }), 30); // too short
  const db = world({
    'errands/e': errand({ cancelRequestedBy: 'req', cancelRequestedAt: NOW - 31 * MIN }),
  });
  const res = await watchRunning({ db, messaging: fakeMessaging(), now: NOW, minutes: 45 });
  assert.equal(res.escalated, 0);
});

test('already escalated, answered or finished errands are left alone', async () => {
  const db = world({
    'errands/esc': errand({
      cancelRequestedBy: 'run', cancelRequestedAt: NOW - 90 * MIN, cancelEscalatedAt: NOW - 50 * MIN,
      overdueNotifiedAt: NOW - 60 * MIN,
    }),
    'errands/cancelled': errand({ status: 'cancelled', cancelRequestedBy: 'run', cancelRequestedAt: NOW - 90 * MIN }),
    'errands/done': errand({ status: 'handed_off', deadlineAt: NOW - 90 * MIN }),
    'errands/ok': errand({}),
  });
  const res = await watchRunning({ db, messaging: fakeMessaging(), now: NOW });
  assert.deepEqual([res.escalated, res.overdue], [0, 0]);
  assert.equal(notes(db).length, 0);
  assert.equal(db.data('errands/esc').cancelEscalatedAt, NOW - 50 * MIN);
});

test('overdue: both sides are told once, nothing is cancelled', async () => {
  const db = world({ 'errands/late': errand({ status: 'accepted', deadlineAt: NOW - MIN }) });
  const res = await watchRunning({ db, messaging: fakeMessaging(), now: NOW });
  assert.equal(res.overdue, 1);
  const e = db.data('errands/late');
  assert.equal(e.status, 'accepted');
  assert.equal(e.overdueNotifiedAt, NOW);
  const n = notes(db);
  assert.deepEqual(n.map((x) => x.toUid).sort(), ['req', 'run']);
  assert.ok(n.every((x) => /overdue/i.test(x.title)));
  // Running again does not notify again.
  const again = await watchRunning({ db, messaging: fakeMessaging(), now: NOW + 10 * MIN });
  assert.equal(again.overdue, 0);
  assert.equal(notes(db).length, 2);
});

test('a change between read and write wins (answer at the same moment)', async () => {
  const db = world({
    'errands/race': errand({ cancelRequestedBy: 'run', cancelRequestedAt: NOW - 40 * MIN }),
  });
  const orig = db.collection;
  db.collection = (name) => {
    const c = orig(name);
    if (name !== 'errands') return c;
    return {
      ...c,
      where: (...args) => ({
        async get() {
          const s = await c.where(...args).get();
          // The requester approves right after the job read the list.
          db.bump('errands/race', { status: 'cancelled' });
          return s;
        },
      }),
    };
  };
  const res = await watchRunning({ db, messaging: fakeMessaging(), now: NOW });
  assert.equal(res.escalated, 0);
  assert.equal(db.data('errands/race').status, 'cancelled');
  assert.equal(db.data('errands/race').cancelEscalatedAt, undefined);
});

test('push turned off: in-app notice only', async () => {
  const db = world({
    'students/req': { notifPrefs: { errand: false } },
    'students/run': { notifPrefs: { errand: false } },
    'errands/e': errand({ cancelRequestedBy: 'run', cancelRequestedAt: NOW - 31 * MIN }),
  });
  const messaging = fakeMessaging();
  await watchRunning({ db, messaging, now: NOW });
  assert.equal(messaging.sent.length, 0);
  assert.equal(notes(db).length, 2);
});
