/**
 * CampusKuyog Cloud Functions.
 *
 * Firestore security rules (firestore.rules) already enforce every
 * permission and business rule. These functions add what rules cannot do:
 *
 *  - sendPushForNotification: delivers each in-app notification as a phone /
 *    browser push to the recipient's registered devices.
 *  - notifyRunnersOfNewErrand: pushes "new errand nearby" to available,
 *    verified runners when an admin approves an errand (pending -> posted).
 *    Errands awaiting approval never reach runners.
 *  - dailyCleanup: auto-cancels errands nobody accepted before the deadline,
 *    expires ID photos that were never reviewed (data minimization) and
 *    prunes old read notifications.
 *
 * Requires the Blaze (pay-as-you-go) plan to deploy.
 */
const { initializeApp } = require('firebase-admin/app');
const { getFirestore } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const {
  onDocumentCreated,
  onDocumentWritten,
} = require('firebase-functions/v2/firestore');
const { onSchedule } = require('firebase-functions/v2/scheduler');
const { setGlobalOptions, logger } = require('firebase-functions/v2');

initializeApp();
const db = getFirestore();

// Philippines: closest region and local time for the schedule.
setGlobalOptions({ region: 'asia-southeast1', maxInstances: 10 });

const DAY = 24 * 60 * 60 * 1000;
const STALE_TOKEN_CODES = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
  'messaging/invalid-argument',
]);

/** Notification type -> student preference key (see NotificationSettings). */
function prefKey(type) {
  if (type === 'message') return 'message';
  if (type === 'new_errand') return 'new_errand';
  return 'errand';
}

function wants(student, key) {
  const prefs = (student && student.notifPrefs) || {};
  return prefs[key] !== false;
}

/** Device tokens for one student: [{ token, ref }]. */
async function tokensFor(uid) {
  const snap = await db.collection('students').doc(uid).collection('devices').get();
  return snap.docs.map((d) => ({ token: d.id, ref: d.ref }));
}

/**
 * Sends one push to many devices (500 per FCM call) and deletes tokens FCM
 * reports as dead, so they are not retried forever.
 */
async function pushTo(devices, { title, body, data }) {
  if (!devices.length) return 0;
  let sent = 0;
  for (let i = 0; i < devices.length; i += 500) {
    const chunk = devices.slice(i, i + 500);
    const res = await getMessaging().sendEachForMulticast({
      tokens: chunk.map((d) => d.token),
      notification: { title, body },
      data: Object.fromEntries(
        Object.entries(data || {}).map(([k, v]) => [k, String(v ?? '')]),
      ),
      android: { priority: 'high' },
      apns: { payload: { aps: { sound: 'default' } } },
      webpush: { fcmOptions: { link: '/' } },
    });
    sent += res.successCount;
    const cleanup = [];
    res.responses.forEach((r, j) => {
      if (!r.success && STALE_TOKEN_CODES.has(r.error && r.error.code)) {
        cleanup.push(chunk[j].ref.delete());
      }
    });
    await Promise.all(cleanup);
  }
  return sent;
}

// ------------------------------------------------------------------ pushes

exports.sendPushForNotification = onDocumentCreated(
  'notifications/{id}',
  async (event) => {
    const n = event.data && event.data.data();
    if (!n || !n.toUid) return;
    const student = (await db.collection('students').doc(n.toUid).get()).data();
    if (!student) return; // admins / deleted accounts have no devices
    if (!wants(student, prefKey(n.type))) return;
    const devices = await tokensFor(n.toUid);
    const sent = await pushTo(devices, {
      title: n.title || 'CampusKuyog',
      body: n.body || '',
      data: { errandId: n.errandId || '', type: n.type || 'system' },
    });
    logger.info('notification push', { id: event.params.id, sent });
  },
);

exports.notifyRunnersOfNewErrand = onDocumentWritten(
  'errands/{id}',
  async (event) => {
    // Only when the errand becomes open to runners (admin approval).
    const before = event.data && event.data.before && event.data.before.data();
    const e = event.data && event.data.after && event.data.after.data();
    if (!e || e.status !== 'posted') return;
    if (before && before.status === 'posted') return;

    const runners = await db
      .collection('students')
      .where('available', '==', true)
      .get();
    const eligible = runners.docs
      .map((d) => d.data())
      .filter(
        (s) =>
          s.uid !== e.requesterId &&
          (s.validationStatus || 'approved') === 'approved' &&
          s.suspended !== true &&
          wants(s, 'new_errand'),
      )
      .slice(0, 1000);

    const devices = (await Promise.all(eligible.map((s) => tokensFor(s.uid)))).flat();
    const route = [e.pickup, e.dropoff].filter(Boolean).join(' → ');
    const sent = await pushTo(devices, {
      title: `New errand · ₱${e.serviceFee || 0}`,
      body: [e.title || e.category, route].filter(Boolean).join(' · '),
      data: { errandId: event.params.id, type: 'new_errand' },
    });
    logger.info('new errand push', {
      id: event.params.id,
      runners: eligible.length,
      sent,
    });
  },
);

// ----------------------------------------------------------------- cleanup

async function commitInChunks(ops) {
  for (let i = 0; i < ops.length; i += 400) {
    const batch = db.batch();
    ops.slice(i, i + 400).forEach((op) => op(batch));
    await batch.commit();
  }
}

exports.dailyCleanup = onSchedule(
  { schedule: 'every day 03:00', timeZone: 'Asia/Manila' },
  async () => {
    const now = Date.now();
    const ops = [];

    // 1. Errands still pending an hour past their deadline -> cancelled.
    const posted = await db.collection('errands').where('status', '==', 'posted').get();
    let expired = 0;
    posted.docs.forEach((d) => {
      const e = d.data();
      const deadline = e.deadlineAt || (e.createdAt || 0) + (e.timeLimitMinutes || 15) * 60000;
      if (deadline + 60 * 60 * 1000 > now) return;
      expired++;
      ops.push((b) =>
        b.update(d.ref, {
          status: 'cancelled',
          cancelReason: 'Expired: no runner accepted before the deadline.',
        }),
      );
      const ref = db.collection('notifications').doc();
      ops.push((b) =>
        b.set(ref, {
          id: ref.id,
          toUid: e.requesterId,
          fromUid: 'system',
          type: 'system',
          title: `${e.number || 'Errand'} expired`,
          body: 'No runner accepted it in time. You can post it again anytime.',
          errandId: d.id,
          read: false,
          createdAt: now,
        }),
      );
    });

    // 2. ID photos waiting more than 30 days -> deleted (data minimization).
    const verifs = await db.collection('verifications').get();
    let staleIds = 0;
    for (const d of verifs.docs) {
      const v = d.data();
      if ((v.submittedAt || 0) > now - 30 * DAY) continue;
      staleIds++;
      ops.push((b) => b.delete(d.ref));
      const studentRef = db.collection('students').doc(d.id);
      const student = await studentRef.get();
      if (student.exists && student.data().validationStatus === 'pending') {
        ops.push((b) =>
          b.update(studentRef, {
            validationStatus: 'rejected',
            verificationNote:
              'Your submission expired before review. Please upload your ID again.',
          }),
        );
      }
    }

    // 3. Read notifications older than 60 days -> deleted.
    const oldRead = await db
      .collection('notifications')
      .where('read', '==', true)
      .get();
    let pruned = 0;
    oldRead.docs.forEach((d) => {
      if ((d.data().createdAt || 0) > now - 60 * DAY) return;
      pruned++;
      ops.push((b) => b.delete(d.ref));
    });

    await commitInChunks(ops);
    logger.info('daily cleanup', { expired, staleIds, pruned });
  },
);
