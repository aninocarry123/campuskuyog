// Unit tests for the scheduled expiry job with an in-memory Firestore.
const test = require('node:test');
const assert = require('node:assert/strict');
const { expireDue } = require('../lib/expire-core');

const NOW = 1_800_000_000_000;
const MIN = 60_000;

/** Firestore stand-in with where('status','==',x), update preconditions. */
function fakeDb(seed) {
  const docs = new Map(Object.entries(seed).map(([k, v]) => [k, { data: v, v: 1 }]));
  let auto = 0;
  const ref = (path) => ({
    path,
    id: path.split('/').pop(),
    async get() {
      const d = docs.get(path);
      return { exists: !!d, data: () => d && { ...d.data } };
    },
    async set(data) {
      docs.set(path, { data, v: 1 });
    },
    async update(patch, pre) {
      const d = docs.get(path);
      if (pre && pre.lastUpdateTime !== d.v) throw new Error('FAILED_PRECONDITION');
      docs.set(path, { data: { ...d.data, ...patch }, v: d.v + 1 });
    },
  });
  return {
    docs,
    data: (path) => docs.get(path) && docs.get(path).data,
    bump(path, patch) {
      const d = docs.get(path);
      docs.set(path, { data: { ...d.data, ...patch }, v: d.v + 1 });
    },
    doc: ref,
    collection(name) {
      const children = () =>
        [...docs.keys()].filter(
          (k) => k.startsWith(`${name}/`) && !k.slice(name.length + 1).includes('/'),
        );
      return {
        doc: () => ref(`${name}/auto${++auto}`),
        async get() {
          return { docs: children().map((k) => snap(k)) };
        },
        where(field, op, value) {
          return {
            async get() {
              return {
                docs: children()
                  .filter((k) => docs.get(k).data[field] === value)
                  .map((k) => snap(k)),
              };
            },
          };
        },
      };
    },
  };
  function snap(k) {
    const d = docs.get(k);
    return { id: k.split('/').pop(), ref: ref(k), updateTime: d.v, data: () => ({ ...d.data }) };
  }
}

function fakeMessaging() {
  const sent = [];
  return {
    sent,
    async sendEachForMulticast(m) {
      sent.push(m);
      return { successCount: m.tokens.length, responses: m.tokens.map(() => ({ success: true })) };
    },
  };
}

const errand = (extra) => ({
  number: 'E1012', requesterId: 'req', runnerId: null, status: 'posted',
  createdAt: NOW - 60 * MIN, timeLimitMinutes: 30, ...extra,
});

function world(extra = {}) {
  return fakeDb({
    'students/req': { fullName: 'Maya Santos', notifPrefs: {} },
    'students/req/devices/tokReq': { token: 'tokReq' },
    'errands/late': errand({ deadlineAt: NOW - MIN }),
    'errands/fresh': errand({ number: 'E1013', deadlineAt: NOW + 10 * MIN }),
    'errands/legacyLate': errand({ number: 'E1001' }), // createdAt + 30 min < now
    'errands/taken': errand({ status: 'accepted', runnerId: 'run', deadlineAt: NOW - MIN }),
    'errands/doneLate': errand({ status: 'fulfilled', runnerId: 'run', deadlineAt: NOW - MIN }),
    ...extra,
  });
}

test('only open errands past their deadline expire', async () => {
  const db = world();
  const res = await expireDue({ db, messaging: fakeMessaging(), now: NOW });
  assert.equal(res.expired, 2);
  assert.equal(db.data('errands/late').status, 'expired');
  assert.equal(db.data('errands/late').expiredAt, NOW);
  assert.equal(db.data('errands/legacyLate').status, 'expired');
  assert.equal(db.data('errands/fresh').status, 'posted');
  // Accepted / finished errands never expire.
  assert.equal(db.data('errands/taken').status, 'accepted');
  assert.equal(db.data('errands/doneLate').status, 'fulfilled');
});

test('the original errand details are kept', async () => {
  const db = world();
  await expireDue({ db, messaging: fakeMessaging(), now: NOW });
  const e = db.data('errands/late');
  assert.equal(e.number, 'E1012');
  assert.equal(e.requesterId, 'req');
  assert.equal(e.deadlineAt, NOW - MIN);
});

test('the requester gets an in-app notice and a phone push', async () => {
  const db = world({ 'errands/legacyLate': errand({ status: 'cancelled' }) });
  const messaging = fakeMessaging();
  const res = await expireDue({ db, messaging, now: NOW });
  assert.equal(res.notified, 1);
  const notes = [...db.docs.keys()].filter((k) => k.startsWith('notifications/'));
  assert.equal(notes.length, 1);
  const n = db.data(notes[0]);
  assert.equal(n.toUid, 'req');
  assert.equal(n.type, 'expired');
  assert.equal(n.errandId, 'late');
  assert.match(n.body, /renew, repost or cancel/);
  assert.deepEqual(messaging.sent[0].tokens, ['tokReq']);
  assert.equal(messaging.sent[0].data.errandId, 'late');
  assert.equal(messaging.sent[0].android.notification.channelId, 'errands');
});

test('errand updates turned off: in-app notice only, no push', async () => {
  const db = world({ 'students/req': { notifPrefs: { errand: false } } });
  const messaging = fakeMessaging();
  await expireDue({ db, messaging, now: NOW });
  assert.equal(messaging.sent.length, 0);
  assert.ok([...db.docs.keys()].some((k) => k.startsWith('notifications/')));
});

test('a change between read and write wins (no double handling)', async () => {
  const db = world();
  const realWhere = db.collection('errands').where;
  // A runner accepts right after the job read the list.
  const orig = db.collection;
  db.collection = (name) => {
    const c = orig(name);
    if (name !== 'errands') return c;
    return {
      ...c,
      where: (...args) => ({
        async get() {
          const s = await c.where(...args).get();
          db.bump('errands/late', { status: 'accepted', runnerId: 'run' });
          return s;
        },
      }),
    };
  };
  void realWhere;
  const res = await expireDue({ db, messaging: fakeMessaging(), now: NOW });
  assert.equal(db.data('errands/late').status, 'accepted');
  assert.equal(res.expired, 1); // only legacyLate
});

test('running it again does nothing more', async () => {
  const db = world();
  await expireDue({ db, messaging: fakeMessaging(), now: NOW });
  const messaging = fakeMessaging();
  const again = await expireDue({ db, messaging, now: NOW + MIN });
  assert.equal(again.expired, 0);
  assert.equal(messaging.sent.length, 0);
});
