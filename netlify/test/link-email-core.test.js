// Unit tests for linking a login email to a Student ID-only account.
// Run: npm test   (from the netlify/ folder)
const test = require('node:test');
const assert = require('node:assert/strict');
const { handleLinkEmail } = require('../lib/link-email-core');

const NOW = 1_800_000_000_000;

function setup({ users = {}, docs = {} } = {}) {
  const store = new Map(Object.entries({
    'admins/adm': { fullName: 'Admin' },
    'students/old': { studentId: '2020000001', email: '' },
    'students/new': { studentId: '2024000002', email: 'new@school.edu.ph' },
    ...docs,
  }));
  const accounts = new Map(Object.entries({
    old: { uid: 'old', email: '2020000001@campuskuyog.app' },
    new: { uid: 'new', email: 'new@school.edu.ph' },
    adm: { uid: 'adm', email: 'admin@school.edu.ph' },
    ...users,
  }));
  const logs = [];
  const updates = [];
  const db = {
    doc: (path) => ({
      async get() {
        return { exists: store.has(path), data: () => store.get(path) };
      },
      async update(d) {
        store.set(path, { ...store.get(path), ...d });
      },
    }),
    collection: (name) => ({
      async add(d) {
        logs.push({ name, ...d });
      },
    }),
  };
  const notFound = () => Object.assign(new Error('nope'), { code: 'auth/user-not-found' });
  const auth = {
    async verifyIdToken(t) {
      if (!t.startsWith('token-')) throw new Error('bad token');
      return { uid: t.slice(6) };
    },
    async getUser(uid) {
      if (!accounts.has(uid)) throw notFound();
      return accounts.get(uid);
    },
    async getUserByEmail(email) {
      const u = [...accounts.values()].find((a) => a.email === email);
      if (!u) throw notFound();
      return u;
    },
    async updateUser(uid, d) {
      updates.push({ uid, ...d });
      accounts.set(uid, { ...accounts.get(uid), ...d });
    },
  };
  return { deps: { auth, db, now: NOW }, store, accounts, logs, updates };
}

const call = (t, idToken, body) => handleLinkEmail({ idToken, body }, t.deps);

test('admin links an email to a Student ID-only account (same uid)', async () => {
  const t = setup();
  const r = await call(t, 'token-adm', { studentUid: 'old', email: ' Juan@School.edu.PH ' });
  assert.equal(r.status, 200);
  assert.deepEqual(t.updates, [{ uid: 'old', email: 'juan@school.edu.ph', emailVerified: false }]);
  assert.equal(t.accounts.get('old').uid, 'old');
  assert.equal(t.store.get('students/old').email, 'juan@school.edu.ph');
  assert.equal(t.store.get('students/old').studentId, '2020000001');
  assert.equal(t.logs.length, 1);
  assert.equal(t.logs[0].action, 'link_email');
  assert.equal(t.logs[0].adminId, 'adm');
});

test('no or forged sign-in is refused', async () => {
  const t = setup();
  assert.equal((await call(t, '', { studentUid: 'old', email: 'a@b.co' })).status, 401);
  assert.equal((await call(t, 'forged', { studentUid: 'old', email: 'a@b.co' })).status, 401);
  assert.equal(t.updates.length, 0);
});

test('students cannot use it, even on themselves', async () => {
  const t = setup();
  const r = await call(t, 'token-old', { studentUid: 'old', email: 'a@b.co' });
  assert.equal(r.status, 403);
  assert.equal(t.updates.length, 0);
});

test('accounts that already log in with an email are left alone', async () => {
  const t = setup();
  const r = await call(t, 'token-adm', { studentUid: 'new', email: 'other@b.co' });
  assert.equal(r.status, 409);
  assert.equal(t.updates.length, 0);
});

test('an email used by another account is refused', async () => {
  const t = setup();
  const r = await call(t, 'token-adm', { studentUid: 'old', email: 'new@school.edu.ph' });
  assert.equal(r.status, 409);
  assert.equal(t.updates.length, 0);
});

test('invalid input is refused', async () => {
  const t = setup();
  for (const body of [
    { studentUid: 'old', email: 'not-an-email' },
    { studentUid: 'old', email: '2020@campuskuyog.app' },
    { studentUid: '../admins/adm', email: 'a@b.co' },
    { studentUid: 'old' },
    {},
  ]) {
    assert.equal((await call(t, 'token-adm', body)).status, 400, JSON.stringify(body));
  }
  assert.equal(t.updates.length, 0);
});

test('unknown students and admin accounts are refused', async () => {
  const t = setup({
    docs: { 'students/adm2': { studentId: 'x' }, 'admins/adm2': {} },
    users: { adm2: { uid: 'adm2', email: '9@campuskuyog.app' } },
  });
  assert.equal((await call(t, 'token-adm', { studentUid: 'ghost', email: 'a@b.co' })).status, 404);
  assert.equal((await call(t, 'token-adm', { studentUid: 'adm2', email: 'a@b.co' })).status, 400);
  assert.equal(t.updates.length, 0);
});
