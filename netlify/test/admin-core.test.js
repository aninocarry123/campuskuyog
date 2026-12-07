const test = require('node:test');
const assert = require('node:assert');
const crypto = require('crypto');
const core = require('../lib/admin-core');

const NOW = 1_800_000_000_000;
const SECRET = 'a-long-test-bootstrap-secret-1234';

// ------------------------------------------------------------- fakes
/** Firestore stand-in: docs, ==-queries, limit, create, serial transactions. */
function fakeDb() {
  const data = new Map(); // "col/id" -> object
  let auto = 0;
  let chain = Promise.resolve();
  const clone = (o) => (o === undefined ? undefined : JSON.parse(JSON.stringify(o)));
  function docRef(col, id) {
    const key = `${col}/${id}`;
    const ref = {
      id, key,
      async get() { return snap(ref); },
      async set(v) { data.set(key, clone(v)); },
      async update(v) {
        if (!data.has(key)) throw new Error('not found');
        data.set(key, { ...data.get(key), ...clone(v) });
      },
      async create(v) {
        if (data.has(key)) throw Object.assign(new Error('exists'), { code: 6 });
        data.set(key, clone(v));
      },
      async delete() { data.delete(key); },
    };
    return ref;
  }
  function snap(ref) {
    const v = data.get(ref.key);
    return { id: ref.id, ref, exists: v !== undefined, data: () => clone(v) };
  }
  function query(col, filters = [], lim = Infinity) {
    return {
      where(f, op, v) { assert.equal(op, '=='); return query(col, [...filters, [f, v]], lim); },
      limit(n) { return query(col, filters, n); },
      async get() {
        const docs = [];
        for (const [k] of data) {
          if (!k.startsWith(`${col}/`) || k.slice(col.length + 1).includes('/')) continue;
          const ref = docRef(col, k.slice(col.length + 1));
          const v = data.get(k);
          if (filters.every(([f, x]) => v[f] === x)) docs.push(snap(ref));
        }
        const d = docs.slice(0, lim);
        return { empty: d.length === 0, docs: d };
      },
    };
  }
  const db = {
    data,
    collection(col) {
      return {
        doc(id) { return docRef(col, id || `auto${String(++auto).padStart(8, '0')}`); },
        where(f, op, v) { return query(col).where(f, op, v); },
        get() { return query(col).get(); },
      };
    },
    runTransaction(fn) {
      // One at a time, writes applied only if fn succeeds.
      const run = chain.then(async () => {
        const writes = [];
        const tx = {
          get: (x) => x.get(),
          set: (r, v) => writes.push(() => r.set(v)),
          update: (r, v) => writes.push(() => r.update(v)),
          create: (r, v) => writes.push(() => r.create(v)),
          delete: (r) => writes.push(() => r.delete()),
        };
        const out = await fn(tx);
        for (const w of writes) await w();
        return out;
      });
      chain = run.catch(() => {});
      return run;
    },
  };
  return db;
}

function fakeAuth() {
  const users = new Map(); // uid -> { email, password, disabled, claims }
  let n = 0;
  return {
    users,
    calls: [],
    async verifyIdToken(token) {
      const m = /^tok:(.+)$/.exec(token || '');
      if (!m || !users.has(m[1])) throw new Error('bad token');
      const u = users.get(m[1]);
      return { uid: m[1], email: u.email, ...(u.claims || {}) };
    },
    async getUserByEmail(email) {
      for (const [uid, u] of users) if (u.email === email) return { uid, ...u };
      throw Object.assign(new Error('nf'), { code: 'auth/user-not-found' });
    },
    async createUser({ email, password }) {
      for (const u of users.values()) {
        if (u.email === email) throw Object.assign(new Error('x'), { code: 'auth/email-already-exists' });
      }
      const uid = `newadmin${String(++n).padStart(6, '0')}`;
      users.set(uid, { email, password, disabled: false, claims: {} });
      return { uid };
    },
    async setCustomUserClaims(uid, claims) { users.get(uid).claims = claims; },
    async updateUser(uid, v) { Object.assign(users.get(uid), v); },
    async revokeRefreshTokens(uid) { this.calls.push(['revoke', uid]); },
    async deleteUser(uid) { users.delete(uid); },
  };
}

/** Project with one Super Admin, one admin and one student. */
function world() {
  const db = fakeDb();
  const auth = fakeAuth();
  auth.users.set('superadmin01', { email: 'boss@gmail.com', claims: { role: 'super_admin' } });
  auth.users.set('plainadmin01', { email: 'staff@gmail.com', claims: {} });
  auth.users.set('student00001', { email: 'stud@gmail.com', claims: {} });
  db.data.set('admins/superadmin01', { fullName: 'Boss', email: 'boss@gmail.com', office: 'OSA', role: 'super_admin', status: 'active', createdAt: 1 });
  db.data.set('admins/plainadmin01', { fullName: 'Staff', email: 'staff@gmail.com', office: 'USG', createdAt: 2 });
  db.data.set('students/student00001', { fullName: 'Stud' });
  const deps = { db, auth, now: NOW, bootstrapSecret: SECRET, log: () => {} };
  const call = (action, body = {}, uid = null, extra = {}) =>
    core.handleAdmin({ idToken: uid ? `tok:${uid}` : '', body: { action, ...body }, ip: 'iphash', ...extra }, { ...deps, ...extra.deps });
  return { db, auth, deps, call };
}

const invite = (w, email = 'new.admin@gmail.com', role = 'admin') =>
  w.call('invite', { email, role, office: 'USG' }, 'superadmin01');
const reg = (w, code, over = {}) =>
  w.call('redeem', { fullName: 'New Admin', email: 'new.admin@gmail.com', password: 'Admin2026x', code, ...over });

// ------------------------------------------------------------- codes
test('codes: readable CK-XXXX-XXXX-XXXX, random, normalized when typed', () => {
  const seen = new Set();
  for (let i = 0; i < 2000; i++) {
    const c = core.newCode();
    assert.match(c, core.CODE_RE);
    seen.add(c);
  }
  assert.equal(seen.size, 2000);
  assert.equal(core.normalizeCode(' ck7kqm x3pd-9wtr '), 'CK-7KQM-X3PD-9WTR');
  assert.equal(core.normalizeCode('CK-7KQM-X3PD-9WT'), null);
  assert.equal(core.normalizeCode('CK-0OQM-X3PD-9WTR'), null); // 0 and O never used
  assert.notEqual(core.hashCode('CK-AAAA-AAAA-AAAA'), 'CK-AAAA-AAAA-AAAA');
});

// ------------------------------------------------------------- bootstrap
test('bootstrap: refused without the secret, with a wrong one, or when not configured', async () => {
  const w = world();
  w.db.data.delete('admins/superadmin01');
  assert.equal((await w.call('bootstrap', { secret: 'nope' }, 'plainadmin01')).status, 403);
  assert.equal((await w.call('bootstrap', { secret: SECRET }, null)).status, 401);
  const off = await w.call('bootstrap', { secret: SECRET }, 'plainadmin01', { deps: { bootstrapSecret: '' } });
  assert.equal(off.status, 503);
  assert.equal(w.db.data.get('admins/plainadmin01').role, undefined);
});

test('bootstrap: an existing admin becomes the one Super Admin, once', async () => {
  const w = world();
  w.db.data.delete('admins/superadmin01');
  const r = await w.call('bootstrap', { secret: SECRET }, 'plainadmin01');
  assert.equal(r.status, 200);
  assert.equal(w.db.data.get('admins/plainadmin01').role, 'super_admin');
  assert.deepEqual(w.auth.users.get('plainadmin01').claims, { role: 'super_admin' });
  // A second bootstrap (even with the secret) is refused.
  w.auth.users.set('another00001', { email: 'x@gmail.com', claims: {} });
  const again = await w.call('bootstrap', { secret: SECRET, fullName: 'Someone Else' }, 'another00001');
  assert.equal(again.status, 409);
  assert.equal(w.db.data.has('admins/another00001'), false);
});

test('bootstrap: a deactivated admin cannot use it', async () => {
  const w = world();
  w.db.data.delete('admins/superadmin01');
  w.db.data.set('inactiveAdmins/plainadmin01', { ...w.db.data.get('admins/plainadmin01'), status: 'inactive' });
  w.db.data.delete('admins/plainadmin01');
  const r = await w.call('bootstrap', { secret: SECRET }, 'plainadmin01');
  assert.equal(r.status, 403);
  assert.equal(w.db.data.has('admins/plainadmin01'), false);
});

test('bootstrap: students cannot become administrators', async () => {
  const w = world();
  w.db.data.delete('admins/superadmin01');
  const r = await w.call('bootstrap', { secret: SECRET, fullName: 'Stud' }, 'student00001');
  assert.equal(r.status, 403);
  assert.equal(w.db.data.has('admins/student00001'), false);
});

// ------------------------------------------------------------- invite
test('invite: Super Admin gets a code once; only its hash is stored', async () => {
  const w = world();
  const r = await invite(w);
  assert.equal(r.status, 200);
  assert.match(r.json.code, core.CODE_RE);
  assert.equal(r.json.expiresAt, NOW + core.DAY);
  const stored = w.db.data.get(`adminInvitations/${r.json.invitationId}`);
  assert.equal(stored.codeHash, core.hashCode(r.json.code));
  assert.equal(stored.status, 'pending');
  assert.equal(stored.email, 'new.admin@gmail.com');
  assert.ok(!JSON.stringify([...w.db.data.values()]).includes(r.json.code), 'no plaintext code anywhere');
  const log = [...w.db.data.entries()].find(([k, v]) => k.startsWith('adminLogs/') && v.action === 'invite_admin');
  assert.ok(log && !JSON.stringify(log).includes(r.json.code));
});

test('invite: refused for a regular admin, a student, and signed-out callers', async () => {
  const w = world();
  for (const uid of ['plainadmin01', 'student00001']) {
    const r = await w.call('invite', { email: 'a@gmail.com', role: 'admin', office: 'USG' }, uid);
    assert.equal(r.status, 403, uid);
  }
  assert.equal((await w.call('invite', { email: 'a@gmail.com', role: 'admin', office: 'USG' })).status, 401);
  assert.equal([...w.db.data.keys()].filter((k) => k.startsWith('adminInvitations/')).length, 0);
});

test('invite: the claim alone or the record alone is not enough', async () => {
  const w = world();
  // Record says super_admin but no claim.
  w.auth.users.get('superadmin01').claims = {};
  assert.equal((await invite(w)).status, 403);
  // Claim says super_admin but the record was deactivated (moved).
  w.auth.users.get('superadmin01').claims = { role: 'super_admin' };
  w.db.data.set('inactiveAdmins/superadmin01', { ...w.db.data.get('admins/superadmin01'), status: 'inactive' });
  w.db.data.delete('admins/superadmin01');
  assert.equal((await invite(w)).status, 403);
});

test('invite: rejects bad input, existing accounts and a second pending invite', async () => {
  const w = world();
  assert.equal((await w.call('invite', { email: 'bad', role: 'admin', office: 'USG' }, 'superadmin01')).status, 400);
  assert.equal((await w.call('invite', { email: 'a@gmail.com', role: 'owner', office: 'USG' }, 'superadmin01')).status, 400);
  assert.equal((await w.call('invite', { email: 'a@gmail.com', role: 'admin', office: 'X' }, 'superadmin01')).status, 400);
  assert.equal((await invite(w, 'stud@gmail.com')).status, 409);
  assert.equal((await invite(w)).status, 200);
  assert.equal((await invite(w)).status, 409);
});

// ------------------------------------------------------------- redeem
test('redeem: valid code creates the account, role claim, admin record; code is used', async () => {
  const w = world();
  const { code, invitationId } = (await invite(w)).json;
  const r = await reg(w, code.toLowerCase().replace(/-/g, ' '));
  assert.equal(r.status, 200);
  const [uid, user] = [...w.auth.users.entries()].find(([, u]) => u.email === 'new.admin@gmail.com');
  assert.deepEqual(user.claims, { role: 'admin' });
  const a = w.db.data.get(`admins/${uid}`);
  assert.equal(a.role, 'admin');
  assert.equal(a.status, 'active');
  assert.equal(a.office, 'USG');
  assert.equal(a.invitationId, invitationId);
  assert.ok(!JSON.stringify(a).includes('Admin2026x'), 'password never stored');
  const inv = w.db.data.get(`adminInvitations/${invitationId}`);
  assert.equal(inv.status, 'used');
  assert.equal(inv.usedBy, uid);
});

test('redeem: a used code cannot be used again', async () => {
  const w = world();
  const { code } = (await invite(w)).json;
  assert.equal((await reg(w, code)).status, 200);
  const again = await reg(w, code, { email: 'new.admin@gmail.com' });
  assert.equal(again.status, 409);
  assert.match(again.json.error, /already used/);
});

test('redeem: two people at the same moment, only one account', async () => {
  const w = world();
  const { code } = (await invite(w)).json;
  const rs = await Promise.all([reg(w, code), reg(w, code), reg(w, code)]);
  assert.equal(rs.filter((r) => r.status === 200).length, 1);
  assert.equal([...w.auth.users.values()].filter((u) => u.email === 'new.admin@gmail.com').length, 1);
});

test('redeem: expired, invalid, revoked and wrong-email codes are rejected', async () => {
  const w = world();
  const { code, invitationId } = (await invite(w)).json;
  // Invalid
  assert.equal((await reg(w, 'CK-AAAA-BBBB-CCCC')).status, 400);
  assert.equal((await reg(w, 'not a code')).status, 400);
  // Wrong email
  const wrong = await reg(w, code, { email: 'other@gmail.com' });
  assert.equal(wrong.status, 403);
  // Expired (24 h later)
  const late = await w.call('redeem', { fullName: 'New Admin', email: 'new.admin@gmail.com', password: 'Admin2026x', code }, null, { deps: { now: NOW + core.DAY } });
  assert.equal(late.status, 410);
  // Revoked
  assert.equal((await w.call('revoke', { invitationId }, 'superadmin01')).status, 200);
  const rev = await reg(w, code);
  assert.equal(rev.status, 409);
  assert.match(rev.json.error, /revoked/);
  assert.equal([...w.auth.users.values()].some((u) => u.email === 'new.admin@gmail.com'), false);
});

test('redeem: weak password or missing name refused before the code is touched', async () => {
  const w = world();
  const { code, invitationId } = (await invite(w)).json;
  assert.equal((await reg(w, code, { password: 'abcdefgh' })).status, 400);
  assert.equal((await reg(w, code, { password: 'short1' })).status, 400);
  assert.equal((await reg(w, code, { fullName: 'A' })).status, 400);
  assert.equal(w.db.data.get(`adminInvitations/${invitationId}`).status, 'pending');
});

test('redeem: if saving fails, the login is removed and the code works again', async () => {
  const w = world();
  const { code, invitationId } = (await invite(w)).json;
  const broken = { ...w.deps.auth, setCustomUserClaims: async () => { throw new Error('down'); } };
  Object.setPrototypeOf(broken, Object.getPrototypeOf(w.deps.auth));
  const r = await w.call('redeem', { fullName: 'New Admin', email: 'new.admin@gmail.com', password: 'Admin2026x', code }, null, { deps: { auth: broken } });
  assert.equal(r.status, 500);
  assert.equal([...w.auth.users.values()].some((u) => u.email === 'new.admin@gmail.com'), false);
  assert.equal(w.db.data.get(`adminInvitations/${invitationId}`).status, 'pending');
  assert.equal((await reg(w, code)).status, 200);
});

test('redeem: email already registered -> refused and the code is released', async () => {
  const w = world();
  const { code, invitationId } = (await invite(w)).json;
  w.auth.users.set('lateuser0001', { email: 'new.admin@gmail.com', claims: {} });
  const r = await reg(w, code);
  assert.equal(r.status, 409);
  assert.equal(w.db.data.get(`adminInvitations/${invitationId}`).status, 'pending');
});

test('redeem: rate limited per IP before anything is checked', async () => {
  const w = world();
  const keys = [];
  const r = await w.call('redeem', { code: 'x' }, null, { deps: { limit: async (name, key) => { keys.push([name, key]); return false; } } });
  assert.equal(r.status, 429);
  assert.deepEqual(keys, [['admin-redeem', 'ip:iphash']]);
});

// ------------------------------------------------------------- manage
test('list: Super Admin sees admins and invitations by state, never codes or hashes', async () => {
  const w = world();
  const a = (await invite(w, 'one@gmail.com')).json;
  const b = (await invite(w, 'two@gmail.com')).json;
  await w.call('revoke', { invitationId: b.invitationId }, 'superadmin01');
  const c = (await invite(w, 'three@gmail.com')).json;
  await w.call('redeem', { fullName: 'Three', email: 'three@gmail.com', password: 'Admin2026x', code: c.code });
  const later = await w.call('list', {}, 'superadmin01', { deps: { now: NOW + core.DAY + 1 } });
  assert.equal(later.status, 200);
  const st = Object.fromEntries(later.json.invitations.map((i) => [i.email, i.state]));
  assert.deepEqual(st, { 'one@gmail.com': 'expired', 'two@gmail.com': 'revoked', 'three@gmail.com': 'used' });
  const now = await w.call('list', {}, 'superadmin01');
  assert.equal(now.json.invitations.find((i) => i.invitationId === a.invitationId).state, 'pending');
  const txt = JSON.stringify(now.json);
  for (const x of [a, b, c]) assert.ok(!txt.includes(x.code));
  assert.ok(!txt.includes('codeHash'));
  const roles = Object.fromEntries(now.json.admins.map((x) => [x.email, [x.role, x.status]]));
  assert.deepEqual(roles['staff@gmail.com'], ['admin', 'active']); // no role field = admin
  assert.deepEqual(roles['three@gmail.com'], ['admin', 'active']);
  assert.equal((await w.call('list', {}, 'plainadmin01')).status, 403);
});

test('revoke: only unused invitations; regular admins cannot revoke', async () => {
  const w = world();
  const { code, invitationId } = (await invite(w)).json;
  assert.equal((await w.call('revoke', { invitationId }, 'plainadmin01')).status, 403);
  await reg(w, code);
  assert.equal((await w.call('revoke', { invitationId }, 'superadmin01')).status, 409);
});

test('setStatus: deactivate disables login and ends sessions; reactivate restores', async () => {
  const w = world();
  const off = await w.call('setStatus', { uid: 'plainadmin01', status: 'inactive' }, 'superadmin01');
  assert.equal(off.status, 200);
  assert.equal(w.db.data.has('admins/plainadmin01'), false, 'no longer counts as an admin');
  assert.equal(w.db.data.get('inactiveAdmins/plainadmin01').status, 'inactive');
  assert.equal(w.db.data.get('inactiveAdmins/plainadmin01').fullName, 'Staff');
  const listed = (await w.call('list', {}, 'superadmin01')).json.admins.find((a) => a.uid === 'plainadmin01');
  assert.equal(listed.status, 'inactive');
  assert.equal((await w.call('setStatus', { uid: 'plainadmin01', status: 'inactive' }, 'superadmin01')).status, 409);
  assert.equal(w.auth.users.get('plainadmin01').disabled, true);
  assert.deepEqual(w.auth.calls, [['revoke', 'plainadmin01']]);
  const on = await w.call('setStatus', { uid: 'plainadmin01', status: 'active' }, 'superadmin01');
  assert.equal(on.status, 200);
  assert.equal(w.auth.users.get('plainadmin01').disabled, false);
  assert.equal(w.db.data.get('admins/plainadmin01').fullName, 'Staff');
  assert.equal(w.db.data.has('inactiveAdmins/plainadmin01'), false);
});

test('setStatus: not yourself, not the last Super Admin, not by a regular admin', async () => {
  const w = world();
  assert.equal((await w.call('setStatus', { uid: 'superadmin01', status: 'inactive' }, 'superadmin01')).status, 409);
  assert.equal((await w.call('setStatus', { uid: 'superadmin01', status: 'inactive' }, 'plainadmin01')).status, 403);
  // A second Super Admin may deactivate the first only while another remains.
  w.auth.users.set('superadmin02', { email: 'b2@gmail.com', claims: { role: 'super_admin' } });
  w.db.data.set('admins/superadmin02', { fullName: 'B2', email: 'b2@gmail.com', role: 'super_admin', status: 'active', createdAt: 3 });
  assert.equal((await w.call('setStatus', { uid: 'superadmin01', status: 'inactive' }, 'superadmin02')).status, 200);
});

test('unknown action and missing body are refused', async () => {
  const w = world();
  assert.equal((await w.call('dropTables', {}, 'superadmin01')).status, 400);
  assert.equal((await core.handleAdmin({ body: null }, w.deps)).status, 400);
});

test('errors never echo the code or password', async () => {
  const w = world();
  const { code } = (await invite(w)).json;
  const logs = [];
  const broken = { ...w.deps.auth, createUser: async () => { throw new Error('backend down'); } };
  const r = await w.call('redeem', { fullName: 'New Admin', email: 'new.admin@gmail.com', password: 'Admin2026x', code }, null, { deps: { auth: broken, log: (e) => logs.push(e) } });
  assert.equal(r.status, 500);
  const all = JSON.stringify([r.json, logs]);
  assert.ok(!all.includes(code) && !all.includes('Admin2026x'));
});

test('hash is SHA-256 hex', () => {
  assert.equal(core.hashCode('CK-AAAA-AAAA-AAAA'),
    crypto.createHash('sha256').update('campuskuyog-admin-code:CK-AAAA-AAAA-AAAA').digest('hex'));
});

// ------------------------------------------------------------- failed logins
const activityDocs = (w) => [...w.db.data.entries()].filter(([k]) => k.startsWith('activity/')).map(([, v]) => v);

test('signInFailed: saves an attempt on a real account, no password, same reply as unknown', async () => {
  const w = world();
  const r = await w.call('signInFailed', { email: ' Stud@Gmail.com ', reason: 'wrong_password', role: 'student', platform: 'web', password: 'Guess1234' });
  assert.equal(r.status, 200);
  const [a] = activityDocs(w);
  assert.deepEqual(a, { uid: 'student00001', type: 'sign_in_failed', role: 'student', platform: 'web', reason: 'wrong_password', emailHint: null, source: 'iphash', at: NOW });
  const unknown = await w.call('signInFailed', { email: 'nobody.here@gmail.com' });
  assert.deepEqual(unknown, r, 'reply does not reveal whether the account exists');
  const b = activityDocs(w)[1];
  assert.equal(b.uid, null);
  assert.equal(b.emailHint, 'no***@gmail.com');
  assert.ok(!JSON.stringify(activityDocs(w)).includes('Guess1234'), 'password never stored');
});

test('signInFailed: bad input is refused or cleaned', async () => {
  const w = world();
  assert.equal((await w.call('signInFailed', { email: 'not-an-email' })).status, 400);
  assert.equal((await w.call('signInFailed', {})).status, 400);
  await w.call('signInFailed', { email: 'staff@gmail.com', reason: 'hacked', role: 'super_admin', platform: '<script>alert(1)</script>xxxxxxxxxxxxxxxx' });
  const [a] = activityDocs(w);
  assert.equal(a.reason, 'wrong_password');
  assert.equal(a.role, 'student');
  assert.ok(a.platform.length <= 20 && !/[<>()]/.test(a.platform));
});

test('signInFailed: limited per address, and per account without an error', async () => {
  const w = world();
  const ipLimited = await w.call('signInFailed', { email: 'stud@gmail.com' }, null, { deps: { limit: async (name) => name !== 'sign-in-failed' } });
  assert.equal(ipLimited.status, 429);
  const acctLimited = await w.call('signInFailed', { email: 'stud@gmail.com' }, null, { deps: { limit: async (name) => name !== 'sign-in-failed-account' } });
  assert.equal(acctLimited.status, 200);
  assert.equal(activityDocs(w).length, 0, 'nothing saved when limited');
});
