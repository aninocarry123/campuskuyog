// Unit tests for the push logic with an in-memory Firestore and FCM.
// Run: npm test   (from the netlify/ folder)
const test = require('node:test');
const assert = require('node:assert/strict');
const { handlePush, MAX_AGE_MS } = require('../lib/push-core');

const NOW = 1_800_000_000_000;

/** Minimal Firestore stand-in: doc(path), collection(path), transactions. */
function fakeDb(seed) {
  const docs = new Map(Object.entries(seed));
  const ref = (path) => ({
    path,
    async get() {
      return snap(path);
    },
    async delete() {
      docs.delete(path);
    },
  });
  const snap = (path) => ({
    id: path.split('/').pop(),
    exists: docs.has(path),
    data: () => (docs.has(path) ? { ...docs.get(path) } : undefined),
    ref: ref(path),
  });
  return {
    docs,
    doc: ref,
    collection(path) {
      return {
        async get() {
          const prefix = `${path}/`;
          const hits = [...docs.keys()].filter(
            (k) => k.startsWith(prefix) && !k.slice(prefix.length).includes('/'),
          );
          return { docs: hits.map(snap) };
        },
      };
    },
    async runTransaction(fn) {
      return fn({
        get: async (r) => snap(r.path),
        update: (r, patch) => docs.set(r.path, { ...docs.get(r.path), ...patch }),
      });
    },
  };
}

function fakeMessaging({ dead = [] } = {}) {
  const sent = [];
  return {
    sent,
    async sendEachForMulticast(msg) {
      sent.push(msg);
      const responses = msg.tokens.map((t) =>
        dead.includes(t)
          ? { success: false, error: { code: 'messaging/registration-token-not-registered' } }
          : { success: true },
      );
      return { successCount: responses.filter((r) => r.success).length, responses };
    },
  };
}

const auth = {
  async verifyIdToken(token) {
    if (!token.startsWith('valid:')) throw new Error('bad token');
    return { uid: token.slice(6) };
  },
};

function world(extra = {}) {
  return fakeDb({
    'students/req': { fullName: 'Maya Santos', notifPrefs: {} },
    'students/run': { fullName: 'Jose Rizal Cruz', notifPrefs: {} },
    'students/req/devices/tokReq': { token: 'tokReq' },
    'students/run/devices/tokRun1': { token: 'tokRun1' },
    'students/run/devices/tokRun2': { token: 'tokRun2' },
    'chats/e1': { participants: ['req', 'run'], errandNumber: 'E1009' },
    'chats/e1/messages/m1': { senderId: 'req', text: 'I am at the gate now', createdAt: NOW - 1000 },
    'chats/e1/messages/m2': { senderId: 'run', text: 'On my way', createdAt: NOW - 1000 },
    'errands/e1': { requesterId: 'req', runnerId: 'run' },
    'errands/e2': { requesterId: 'req', runnerId: 'other' },
    'notifications/n1': {
      fromUid: 'run', toUid: 'req', type: 'started', title: 'Errand started',
      body: 'E1009: your runner started.', errandId: 'e1', createdAt: NOW - 1000,
    },
    'admins/admin1': { email: 'osa@school.edu' },
    ...extra,
  });
}

const msg = (chatId, messageId) => ({ kind: 'message', chatId, messageId });

async function call(db, uid, body, messaging = fakeMessaging()) {
  const res = await handlePush(
    { idToken: uid ? `valid:${uid}` : '', body },
    { auth, db, messaging, now: NOW },
  );
  return { ...res, messaging };
}

test('requester -> runner: every runner device gets name, preview, chat link', async () => {
  const db = world();
  const { status, json, messaging } = await call(db, 'req', msg('e1', 'm1'));
  assert.equal(status, 200);
  assert.equal(json.sent, 2);
  const m = messaging.sent[0];
  assert.deepEqual(m.tokens, ['tokRun1', 'tokRun2']);
  assert.equal(m.notification.title, 'Maya · E1009');
  assert.equal(m.notification.body, 'I am at the gate now');
  assert.deepEqual(m.data, { type: 'message', chatId: 'e1', errandId: 'e1' });
  assert.equal(m.android.notification.channelId, 'messages');
  assert.equal(m.android.notification.tag, 'chat_e1');
});

test('runner -> requester goes only to the requester', async () => {
  const { status, messaging } = await call(world(), 'run', msg('e1', 'm2'));
  assert.equal(status, 200);
  assert.deepEqual(messaging.sent[0].tokens, ['tokReq']);
  assert.equal(messaging.sent[0].notification.title, 'Jose · E1009');
});

test('no sign-in or a forged token is refused', async () => {
  assert.equal((await call(world(), '', msg('e1', 'm1'))).status, 401);
  const res = await handlePush(
    { idToken: 'forged', body: msg('e1', 'm1') },
    { auth, db: world(), messaging: fakeMessaging(), now: NOW },
  );
  assert.equal(res.status, 401);
});

test('someone outside the chat cannot trigger a push', async () => {
  const { status, messaging } = await call(world(), 'stranger', msg('e1', 'm1'));
  assert.equal(status, 403);
  assert.equal(messaging.sent.length, 0);
});

test("a participant cannot push the other person's message", async () => {
  const { status, messaging } = await call(world(), 'run', msg('e1', 'm1'));
  assert.equal(status, 403);
  assert.equal(messaging.sent.length, 0);
});

test('each message is pushed only once', async () => {
  const db = world();
  assert.equal((await call(db, 'req', msg('e1', 'm1'))).status, 200);
  const again = await call(db, 'req', msg('e1', 'm1'));
  assert.equal(again.status, 409);
  assert.equal(again.messaging.sent.length, 0);
});

test('a message that was never saved is not pushed', async () => {
  const { status, messaging } = await call(world(), 'req', msg('e1', 'nope'));
  assert.equal(status, 404);
  assert.equal(messaging.sent.length, 0);
});

test('old messages are not pushed', async () => {
  const db = world({
    'chats/e1/messages/old': { senderId: 'req', text: 'hi', createdAt: NOW - MAX_AGE_MS - 1 },
  });
  assert.equal((await call(db, 'req', msg('e1', 'old'))).status, 410);
});

test('New messages OFF: nothing is sent', async () => {
  const db = world({ 'students/run': { fullName: 'Jose', notifPrefs: { message: false } } });
  const { status, json, messaging } = await call(db, 'req', msg('e1', 'm1'));
  assert.equal(status, 200);
  assert.equal(json.sent, 0);
  assert.equal(messaging.sent.length, 0);
});

test('dead device tokens are deleted', async () => {
  const db = world();
  const messaging = fakeMessaging({ dead: ['tokRun2'] });
  const { json } = await call(db, 'req', msg('e1', 'm1'), messaging);
  assert.equal(json.sent, 1);
  assert.ok(db.docs.has('students/run/devices/tokRun1'));
  assert.ok(!db.docs.has('students/run/devices/tokRun2'));
});

test('long previews are shortened', async () => {
  const db = world({
    'chats/e1/messages/long': { senderId: 'req', text: 'x'.repeat(500), createdAt: NOW },
  });
  const { messaging } = await call(db, 'req', msg('e1', 'long'));
  assert.ok(messaging.sent[0].notification.body.length <= 100);
});

test('malformed ids are rejected before any lookup', async () => {
  assert.equal((await call(world(), 'req', msg('../admins', 'm1'))).status, 400);
  assert.equal((await call(world(), 'req', { kind: 'other' })).status, 400);
});

test('errand update notification reaches the other party once', async () => {
  const db = world();
  const first = await call(db, 'run', { kind: 'notification', id: 'n1' });
  assert.equal(first.status, 200);
  const m = first.messaging.sent[0];
  assert.deepEqual(m.tokens, ['tokReq']);
  assert.equal(m.android.notification.channelId, 'errands');
  assert.equal(m.data.errandId, 'e1');
  assert.equal((await call(db, 'run', { kind: 'notification', id: 'n1' })).status, 409);
});

test("a student cannot push someone else's notification", async () => {
  assert.equal(
    (await call(world(), 'req', { kind: 'notification', id: 'n1' })).status,
    403,
  );
});

test('a student cannot notify someone outside their errand', async () => {
  const db = world({
    'notifications/n2': {
      fromUid: 'req', toUid: 'run', type: 'accepted', title: 't', body: 'b',
      errandId: 'e2', createdAt: NOW,
    },
  });
  assert.equal((await call(db, 'req', { kind: 'notification', id: 'n2' })).status, 403);
});

test('admins can push their notifications to any student', async () => {
  const db = world({
    'notifications/n3': {
      fromUid: 'admin1', toUid: 'run', type: 'verification', title: 'Verified',
      body: 'Your ID was approved.', errandId: null, createdAt: NOW,
    },
  });
  const { status, messaging } = await call(db, 'admin1', { kind: 'notification', id: 'n3' });
  assert.equal(status, 200);
  assert.deepEqual(messaging.sent[0].tokens, ['tokRun1', 'tokRun2']);
});

test('message-type notifications are skipped (messages push themselves)', async () => {
  const db = world({
    'notifications/n4': {
      fromUid: 'req', toUid: 'run', type: 'message', title: 'New message',
      body: 'hi', errandId: 'e1', createdAt: NOW,
    },
  });
  const { json, messaging } = await call(db, 'req', { kind: 'notification', id: 'n4' });
  assert.equal(json.sent, 0);
  assert.equal(messaging.sent.length, 0);
});

test('errors never leak details', async () => {
  const db = world();
  const messaging = {
    async sendEachForMulticast() {
      throw new Error('PRIVATE KEY internal failure');
    },
  };
  const { status, json } = await call(db, 'req', msg('e1', 'm1'), messaging);
  assert.equal(status, 500);
  assert.deepEqual(json, { error: 'Push failed' });
});
