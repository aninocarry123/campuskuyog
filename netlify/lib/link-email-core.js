/**
 * Gives an older Student ID-only account a real login email, for students
 * who cannot do it themselves (they forgot their password). Run by a
 * USG / OSA admin after checking the student's school ID in person.
 *
 * Only the login email of the SAME Firebase account changes (same uid), so
 * errands, transactions, messages, points, hours and history stay attached.
 * The email starts unverified; the student then uses "Forgot password?",
 * and opening that reset email is what proves they own the address.
 *
 * Checks (all server-side): the caller's ID token, that the caller is an
 * admin, that the target is a student whose login is still the old
 * `<id>@campuskuyog.app` placeholder, and that the email is valid and not
 * used by any other account. Every change is written to adminLogs.
 */
const LEGACY_DOMAIN = '@campuskuyog.app';
const EMAIL_RE = /^[^@\s]+@[^@\s]+\.[^@\s]+$/;

class LinkError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

async function handleLinkEmail(req, deps) {
  const log = deps.log || (() => {});
  try {
    if (!req.idToken) throw new LinkError(401, 'Sign in required');
    let adminId;
    try {
      adminId = (await deps.auth.verifyIdToken(req.idToken, true)).uid;
    } catch (_) {
      throw new LinkError(401, 'Sign in required');
    }
    if (deps.limit && !(await deps.limit(adminId))) {
      throw new LinkError(429, 'Too many requests. Wait a minute and try again.');
    }
    if (!(await deps.db.doc(`admins/${adminId}`).get()).exists) {
      throw new LinkError(403, 'Only USG / OSA admins can do this');
    }

    const studentUid = typeof req.body.studentUid === 'string' ? req.body.studentUid : '';
    const email =
      typeof req.body.email === 'string' ? req.body.email.trim().toLowerCase() : '';
    if (!/^[A-Za-z0-9]{1,128}$/.test(studentUid)) {
      throw new LinkError(400, 'Bad request');
    }
    if (!EMAIL_RE.test(email) || email.length > 120 || email.endsWith(LEGACY_DOMAIN)) {
      throw new LinkError(400, 'Enter a valid email address');
    }
    if (studentUid === adminId) throw new LinkError(400, 'Bad request');

    const student = await deps.db.doc(`students/${studentUid}`).get();
    if (!student.exists) throw new LinkError(404, 'Student not found');
    if ((await deps.db.doc(`admins/${studentUid}`).get()).exists) {
      throw new LinkError(400, 'That is an admin account');
    }

    let user;
    try {
      user = await deps.auth.getUser(studentUid);
    } catch (_) {
      throw new LinkError(404, 'Student not found');
    }
    if (!(user.email || '').toLowerCase().endsWith(LEGACY_DOMAIN)) {
      throw new LinkError(
        409,
        'This student already logs in with an email. They can use Forgot password.',
      );
    }
    try {
      await deps.auth.getUserByEmail(email);
      throw new LinkError(409, 'That email is already used by another account');
    } catch (e) {
      if (e instanceof LinkError) throw e;
      if (e.code !== 'auth/user-not-found') throw e;
    }

    await deps.auth.updateUser(studentUid, { email, emailVerified: false });
    await deps.db.doc(`students/${studentUid}`).update({ email });
    await deps.db.collection('adminLogs').add({
      adminId,
      action: 'link_email',
      targetType: 'student',
      targetId: studentUid,
      reason: 'Linked a login email to a Student ID-only account (ID checked in person)',
      at: deps.now,
    });
    log({ event: 'link_email', adminId, studentUid });
    return { status: 200, json: { ok: true } };
  } catch (e) {
    if (e instanceof LinkError) return { status: e.status, json: { error: e.message } };
    log({ event: 'link_email_error', error: e.message });
    return { status: 500, json: { error: 'Could not link the email. Try again.' } };
  }
}

module.exports = { handleLinkEmail, LEGACY_DOMAIN };
