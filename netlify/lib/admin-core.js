/**
 * Administrator accounts: Super Admin setup, invitations with single-use
 * access codes, registration by code, and admin management.
 *
 * Everything that grants or removes admin access happens here, on the
 * server, with the Firebase Admin SDK. The app never decides roles: the
 * Firestore rules refuse every client write to `admins`, `adminInvitations`
 * and `adminCodes`.
 *
 * Roles (Firestore `admins/{uid}.role` and the matching custom claim):
 *   super_admin  creates and manages administrators
 *   admin        uses the admin console, cannot create administrators
 * A missing role means `admin` (accounts made before roles existed).
 * Deactivating moves the record to `inactiveAdmins/{uid}` (and disables
 * the login), so the rules' "has an admins record" check stops a
 * deactivated admin on the very next request; reactivating moves it back.
 *
 * Access codes look like CK-XXXX-XXXX-XXXX (60 random bits from
 * crypto.randomBytes). Only a SHA-256 hash is stored. Codes expire after 24
 * hours, belong to one invited email, and can be redeemed once (a
 * transaction claims the invitation before the account is created).
 *
 * Nothing here logs passwords, codes or tokens.
 */
const crypto = require('crypto');

const DAY = 24 * 60 * 60 * 1000;
const LOCK_MS = 2 * 60 * 1000; // a redemption in progress holds the code
const ROLES = ['admin', 'super_admin'];
const OFFICES = ['USG', 'OSA'];
// No 0/O or 1/I, so codes are easy to read out and type. 32 symbols, so a
// random byte & 31 picks one without bias.
const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
const CODE_RE = /^CK-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}-[A-HJ-NP-Z2-9]{4}$/;
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;

class HttpError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}
const fail = (status, message) => {
  throw new HttpError(status, message);
};

/** A new readable code, e.g. CK-7KQM-X3PD-9WTR. */
function newCode(randomBytes = crypto.randomBytes) {
  const b = randomBytes(12);
  let s = '';
  for (let i = 0; i < 12; i++) s += ALPHABET[b[i] & 31];
  return `CK-${s.slice(0, 4)}-${s.slice(4, 8)}-${s.slice(8)}`;
}

/** The code as typed (any case, spaces, with or without dashes) -> canonical. */
function normalizeCode(input) {
  const raw = String(input || '').toUpperCase().replace(/[^A-Z0-9]/g, '');
  const body = raw.startsWith('CK') ? raw.slice(2) : raw;
  if (body.length !== 12) return null;
  const code = `CK-${body.slice(0, 4)}-${body.slice(4, 8)}-${body.slice(8)}`;
  return CODE_RE.test(code) ? code : null;
}

const hashCode = (code) =>
  crypto.createHash('sha256').update(`campuskuyog-admin-code:${code}`).digest('hex');

const normEmail = (e) => String(e || '').trim().toLowerCase();

function sameSecret(a, b) {
  const x = crypto.createHash('sha256').update(String(a)).digest();
  const y = crypto.createHash('sha256').update(String(b)).digest();
  return crypto.timingSafeEqual(x, y);
}

function strongPassword(p) {
  return typeof p === 'string' && p.length >= 8 && p.length <= 128 &&
    /[A-Za-z]/.test(p) && /\d/.test(p);
}

/** What an invitation is now, from its stored status and expiry. */
function invitationState(inv, now) {
  if (inv.status === 'used') return 'used';
  if (inv.status === 'revoked') return 'revoked';
  if (inv.expiresAt <= now) return 'expired';
  return 'pending';
}

// ----------------------------------------------------------------- helpers

async function signedIn(req, deps) {
  if (!req.idToken) fail(401, 'Please log in again.');
  try {
    return await deps.auth.verifyIdToken(req.idToken, true);
  } catch (_) {
    fail(401, 'Please log in again.');
  }
}

const adminRef = (db, uid) => db.collection('admins').doc(uid);
const inactiveRef = (db, uid) => db.collection('inactiveAdmins').doc(uid);

/** The caller must be an active Super Admin: claim AND Firestore record. */
async function superAdmin(req, deps) {
  const token = await signedIn(req, deps);
  if (deps.limit && !(await deps.limit('admin', token.uid))) {
    fail(429, 'Too many requests. Wait a minute and try again.');
  }
  const snap = await adminRef(deps.db, token.uid).get();
  const a = snap.exists ? snap.data() : null;
  if (!a || a.role !== 'super_admin' || token.role !== 'super_admin') {
    fail(403, 'Only the Super Admin can manage administrators.');
  }
  return { uid: token.uid, name: a.fullName || a.email || 'Super Admin' };
}

function auditLog(deps, adminId, action, targetType, targetId, reason = '') {
  // Same shape the app writes (FirestoreService.adminLog).
  return deps.db.collection('adminLogs').doc().set({
    adminId, action, targetType, targetId, reason, reportId: null, at: deps.now,
  });
}

// ----------------------------------------------------------------- actions

/**
 * One-time Super Admin setup. Needs the server secret
 * (ADMIN_BOOTSTRAP_SECRET) and only works while no active Super Admin
 * exists. The caller must be signed in and must not be a student.
 */
async function bootstrap(req, deps) {
  const token = await signedIn(req, deps);
  if (deps.limit && !(await deps.limit('admin-bootstrap', token.uid))) {
    fail(429, 'Too many attempts. Wait a minute and try again.');
  }
  const secret = deps.bootstrapSecret || '';
  if (secret.length < 24) fail(503, 'Super Admin setup is not configured on the server.');
  if (!sameSecret(req.body.secret || '', secret)) fail(403, 'Wrong setup secret.');
  const { db } = deps;
  const student = await db.collection('students').doc(token.uid).get();
  if (student.exists) fail(403, 'A student account cannot become an administrator.');
  if ((await inactiveRef(db, token.uid).get()).exists) {
    fail(403, 'This administrator account is deactivated.');
  }

  const fullName = String(req.body.fullName || '').trim();
  const office = OFFICES.includes(req.body.office) ? req.body.office : 'OSA';
  const ref = adminRef(db, token.uid);
  await db.runTransaction(async (tx) => {
    const supers = await tx.get(db.collection('admins').where('role', '==', 'super_admin'));
    if (!supers.empty) fail(409, 'A Super Admin already exists. Ask them to invite you.');
    const mine = await tx.get(ref);
    if (mine.exists) {
      tx.update(ref, { role: 'super_admin', status: 'active', roleChangedAt: deps.now });
    } else {
      if (fullName.length < 3) fail(400, 'Enter your full name.');
      tx.set(ref, {
        fullName, office, email: normEmail(token.email), role: 'super_admin',
        status: 'active', createdAt: deps.now, createdBy: 'bootstrap',
      });
    }
  });
  await deps.auth.setCustomUserClaims(token.uid, { role: 'super_admin' });
  await auditLog(deps, token.uid, 'bootstrap_super_admin', 'admin', token.uid);
  return { status: 200, json: { ok: true, role: 'super_admin' } };
}

/** Super Admin: invite one person (email) as admin or super_admin. */
async function invite(req, deps) {
  const me = await superAdmin(req, deps);
  const email = normEmail(req.body.email);
  const role = req.body.role || 'admin';
  const office = req.body.office;
  if (!EMAIL_RE.test(email) || email.length > 254) fail(400, 'Enter a valid email address.');
  if (!ROLES.includes(role)) fail(400, 'Choose Admin or Super Admin.');
  if (!OFFICES.includes(office)) fail(400, 'Choose USG or OSA.');
  const { db, now } = deps;

  let existing = null;
  try {
    existing = await deps.auth.getUserByEmail(email);
  } catch (e) {
    if (e.code !== 'auth/user-not-found') throw e;
  }
  if (existing) {
    fail(409, 'This email already has a CampusKuyog account. Invite a different email.');
  }

  const random = deps.randomBytes || crypto.randomBytes;
  const invitations = db.collection('adminInvitations');
  const ref = invitations.doc();
  let code;
  await db.runTransaction(async (tx) => {
    const same = await tx.get(invitations.where('email', '==', email));
    if (same.docs.some((d) => invitationState(d.data(), now) === 'pending')) {
      fail(409, 'This email already has a pending invitation. Revoke it first to send a new code.');
    }
    // 60 random bits make a repeat practically impossible; still make sure.
    for (let i = 0; i < 5 && !code; i++) {
      const c = newCode(random);
      const clash = await tx.get(invitations.where('codeHash', '==', hashCode(c)));
      if (clash.empty) code = c;
    }
    if (!code) fail(500, 'Could not create a unique code. Try again.');
    tx.create(ref, {
      email, role, office, codeHash: hashCode(code), status: 'pending',
      createdBy: me.uid, createdByName: me.name, createdAt: now,
      expiresAt: now + DAY, usedAt: null, usedBy: null,
    });
  });
  await auditLog(deps, me.uid, 'invite_admin', 'invitation', ref.id, `${email} (${role})`);
  // The only time the code leaves the server.
  return {
    status: 200,
    json: { invitationId: ref.id, code, email, role, office, expiresAt: now + DAY },
  };
}

/** Super Admin: administrators and invitations (never codes or hashes). */
async function list(req, deps) {
  await superAdmin(req, deps);
  const { db, now } = deps;
  const row = (status) => (d) => {
    const a = d.data();
    return {
      uid: d.id, fullName: a.fullName || '', email: a.email || '',
      office: a.office || '', role: a.role === 'super_admin' ? 'super_admin' : 'admin',
      status, createdAt: a.createdAt || 0,
    };
  };
  const admins = [
    ...(await db.collection('admins').get()).docs.map(row('active')),
    ...(await db.collection('inactiveAdmins').get()).docs.map(row('inactive')),
  ];
  const invitations = (await db.collection('adminInvitations').get()).docs
    .map((d) => {
      const i = d.data();
      return {
        invitationId: d.id, email: i.email, role: i.role, office: i.office,
        state: invitationState(i, now), createdAt: i.createdAt,
        createdByName: i.createdByName || '', expiresAt: i.expiresAt,
        usedAt: i.usedAt || null,
      };
    })
    .sort((a, b) => b.createdAt - a.createdAt)
    .slice(0, 200);
  admins.sort((a, b) => b.createdAt - a.createdAt);
  return { status: 200, json: { admins, invitations } };
}

/** Super Admin: cancel an invitation that was not used. */
async function revoke(req, deps) {
  const me = await superAdmin(req, deps);
  const id = String(req.body.invitationId || '');
  if (!/^[A-Za-z0-9]{10,40}$/.test(id)) fail(400, 'Bad request');
  const { db, now } = deps;
  const ref = db.collection('adminInvitations').doc(id);
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) fail(404, 'Invitation not found.');
    const inv = snap.data();
    if (inv.status === 'used') fail(409, 'This invitation was already used.');
    if (inv.status === 'revoked') fail(409, 'This invitation was already revoked.');
    if (inv.status === 'redeeming' && inv.lockedAt > now - LOCK_MS) {
      fail(409, 'This code is being used right now. Try again in a minute.');
    }
    tx.update(ref, { status: 'revoked', revokedAt: now, revokedBy: me.uid, lockedAt: null });
  });
  await auditLog(deps, me.uid, 'revoke_invitation', 'invitation', id);
  return { status: 200, json: { ok: true } };
}

/** Super Admin: activate or deactivate another administrator. */
async function setStatus(req, deps) {
  const me = await superAdmin(req, deps);
  const uid = String(req.body.uid || '');
  const status = req.body.status;
  if (!/^[A-Za-z0-9]{10,128}$/.test(uid) || !['active', 'inactive'].includes(status)) {
    fail(400, 'Bad request');
  }
  if (uid === me.uid) fail(409, 'You cannot change your own access.');
  const { db, now } = deps;
  const [from, to] = status === 'inactive'
    ? [adminRef(db, uid), inactiveRef(db, uid)]
    : [inactiveRef(db, uid), adminRef(db, uid)];
  await db.runTransaction(async (tx) => {
    const snap = await tx.get(from);
    if (!snap.exists) {
      const there = await tx.get(to);
      fail(there.exists ? 409 : 404, there.exists
        ? `This administrator is already ${status}.` : 'Administrator not found.');
    }
    const a = snap.data();
    if (status === 'inactive' && a.role === 'super_admin') {
      const supers = await tx.get(db.collection('admins').where('role', '==', 'super_admin'));
      if (supers.docs.length <= 1) fail(409, 'At least one active Super Admin must remain.');
    }
    tx.create(to, { ...a, status, statusChangedAt: now, statusChangedBy: me.uid });
    tx.delete(from);
  });
  // Also stop the login itself, and end sessions that are already open.
  await deps.auth.updateUser(uid, { disabled: status === 'inactive' });
  if (status === 'inactive') await deps.auth.revokeRefreshTokens(uid);
  await auditLog(deps, me.uid, status === 'inactive' ? 'deactivate_admin' : 'activate_admin',
    'admin', uid);
  return { status: 200, json: { ok: true } };
}

/**
 * Registration with an access code (not signed in). Claims the invitation
 * in a transaction first, so two people can never redeem the same code.
 * If anything fails afterwards the new login is deleted and the
 * invitation is released, so no half-made admin and no burnt code remain.
 */
async function redeem(req, deps) {
  if (deps.limit && !(await deps.limit('admin-redeem', `ip:${req.ip || 'unknown'}`))) {
    fail(429, 'Too many attempts. Wait a minute and try again.');
  }
  const b = req.body;
  const fullName = String(b.fullName || '').trim();
  const email = normEmail(b.email);
  const code = normalizeCode(b.code);
  if (fullName.length < 3 || fullName.length > 80) fail(400, 'Enter your full name.');
  if (!EMAIL_RE.test(email) || email.length > 254) fail(400, 'Enter a valid email address.');
  if (!strongPassword(b.password)) {
    fail(400, 'Password needs at least 8 characters with letters and numbers.');
  }
  if (!code) fail(400, 'Invalid access code.');
  const { db, now } = deps;
  const invitations = db.collection('adminInvitations');
  const h = hashCode(code);

  let ref;
  let inv;
  await db.runTransaction(async (tx) => {
    const q = await tx.get(invitations.where('codeHash', '==', h).limit(1));
    if (q.empty) fail(400, 'Invalid access code.');
    ref = q.docs[0].ref;
    inv = q.docs[0].data();
    if (inv.status === 'used') fail(409, 'This access code was already used.');
    if (inv.status === 'revoked') fail(409, 'This access code was revoked by the Super Admin.');
    if (inv.expiresAt <= now) fail(410, 'This access code has expired. Ask the Super Admin for a new invitation.');
    if (inv.status === 'redeeming' && inv.lockedAt > now - LOCK_MS) {
      fail(409, 'This access code is being used right now. Try again in a minute.');
    }
    if (inv.email !== email) fail(403, 'This access code was issued for a different email address.');
    tx.update(ref, { status: 'redeeming', lockedAt: now });
  });

  const release = () =>
    db.runTransaction(async (tx) => {
      const s = await tx.get(ref);
      if (s.exists && s.data().status === 'redeeming' && s.data().lockedAt === now) {
        tx.update(ref, { status: 'pending', lockedAt: null });
      }
    }).catch(() => {});

  let uid;
  try {
    const user = await deps.auth.createUser({ email, password: b.password, displayName: fullName });
    uid = user.uid;
  } catch (e) {
    await release();
    if (e.code === 'auth/email-already-exists') {
      fail(409, 'An account with this email already exists.');
    }
    if (e.code === 'auth/invalid-password' || e.code === 'auth/password-does-not-meet-requirements') {
      fail(400, 'Password needs at least 8 characters with letters and numbers.');
    }
    throw e;
  }

  try {
    await deps.auth.setCustomUserClaims(uid, { role: inv.role });
    await db.runTransaction(async (tx) => {
      const s = await tx.get(ref);
      const cur = s.data();
      if (cur.status !== 'redeeming' || cur.lockedAt !== now) {
        fail(409, 'This access code is no longer valid.');
      }
      tx.update(ref, { status: 'used', usedAt: now, usedBy: uid, lockedAt: null });
      tx.create(adminRef(db, uid), {
        fullName, email, office: inv.office, role: inv.role, status: 'active',
        invitationId: ref.id, createdBy: inv.createdBy, createdAt: now,
      });
    });
  } catch (e) {
    await deps.auth.deleteUser(uid).catch(() => {});
    await release();
    throw e;
  }
  await auditLog(deps, uid, 'admin_registered', 'invitation', ref.id, inv.role);
  return { status: 200, json: { ok: true, role: inv.role } };
}

const FAIL_REASONS = ['wrong_password', 'disabled', 'too_many'];

/** "jo***@gmail.com": enough for USG/OSA to recognise, not the full address. */
function maskEmail(email) {
  const [user, domain] = email.split('@');
  return `${user.slice(0, 2)}***@${domain}`;
}

/**
 * A failed login, reported by the app (not signed in) so USG/OSA can spot
 * password guessing (security items 11-12). Saved in `activity` with type
 * `sign_in_failed`: the account owner sees it in Security & privacy, admins
 * in the Activity Log. Never receives or stores the password. The reply is
 * the same whether or not the email has an account, so it cannot be used
 * to find out who is registered. The app cannot prove a login really
 * failed, so reports are limited per IP address and per account and only
 * shown as "attempts", never acted on automatically.
 */
async function signInFailed(req, deps) {
  if (deps.limit && !(await deps.limit('sign-in-failed', `ip:${req.ip || 'unknown'}`))) {
    fail(429, 'Too many requests. Wait a minute and try again.');
  }
  const b = req.body;
  const email = normEmail(b.email);
  if (!EMAIL_RE.test(email) || email.length > 254) fail(400, 'Bad request');
  const reason = FAIL_REASONS.includes(b.reason) ? b.reason : 'wrong_password';
  const role = b.role === 'admin' ? 'admin' : 'student';
  const platform = String(b.platform || '').replace(/[^a-zA-Z0-9 _-]/g, '').slice(0, 20);

  let uid = null;
  try {
    uid = (await deps.auth.getUserByEmail(email)).uid;
  } catch (e) {
    if (e.code !== 'auth/user-not-found') throw e;
  }
  // One account can collect at most this many reports, however many
  // addresses send them.
  if (uid && deps.limit && !(await deps.limit('sign-in-failed-account', uid))) {
    return { status: 200, json: { ok: true } };
  }
  await deps.db.collection('activity').doc().set({
    uid, type: 'sign_in_failed', role, platform, reason,
    // No account with this email: keep a masked hint, not the address.
    emailHint: uid ? null : maskEmail(email),
    source: req.ip || 'unknown', at: deps.now,
  });
  return { status: 200, json: { ok: true } };
}

const ACTIONS = { bootstrap, invite, list, revoke, setStatus, redeem, signInFailed };

async function handleAdmin(req, deps) {
  try {
    const action = ACTIONS[req.body && req.body.action];
    if (!action) fail(400, 'Bad request');
    return await action(req, deps);
  } catch (e) {
    if (e instanceof HttpError) return { status: e.status, json: { error: e.message } };
    if (deps.log) deps.log({ event: 'admin_error', action: req.body && req.body.action, error: e.message });
    return { status: 500, json: { error: 'Something went wrong. Try again.' } };
  }
}

module.exports = {
  handleAdmin, newCode, normalizeCode, hashCode, invitationState, CODE_RE, DAY, LOCK_MS,
};
