/**
 * Watches accepted / running errands (same schedule as the expiry job):
 *
 * 1. Overdue: once an errand passes its deadline, tells the requester and
 *    the runner (in-app + phone push) once. It is never cancelled
 *    automatically; the errand page offers the ways out.
 * 2. Unanswered cancellation request: when the other side has not answered
 *    within CANCEL_RESPONSE_MINUTES (default 30), the case is sent to
 *    USG/OSA (`cancelEscalatedAt`), and both students are told. Nothing is
 *    cancelled here: an admin decides, after checking any money spent.
 *
 * Uses the server clock only. Every write is conditional on the document
 * not having changed since it was read, so a hand-off, an answer or a
 * withdrawal at the same moment always wins over this job.
 */
const { wants, sendToUser, androidPart } = require('./push-core');
const { deadlineOf } = require('./expire-core');

const RUNNING = ['accepted', 'in_progress', 'awaiting_delivery'];

function responseMinutes(env = process.env) {
  const n = Number(env.CANCEL_RESPONSE_MINUTES);
  return Number.isInteger(n) && n >= 5 && n <= 24 * 60 ? n : 30;
}

async function tell(db, messaging, uid, errandId, title, body, now) {
  if (!uid) return 0;
  const ref = db.collection('notifications').doc();
  await ref.set({
    id: ref.id,
    toUid: uid,
    fromUid: 'system',
    type: 'system',
    title,
    body,
    errandId,
    read: false,
    createdAt: now,
    pushedAt: now,
  });
  const student = await db.doc(`students/${uid}`).get();
  if (!student.exists || !wants(student.data(), 'errand')) return 0;
  return sendToUser(db, messaging, uid, {
    notification: { title, body },
    data: { type: 'system', errandId },
    android: androidPart({ channelId: 'errands', tag: `errand_${errandId}` }),
    apns: { payload: { aps: { sound: 'default' } } },
  });
}

/**
 * @param {{ db, messaging, now: number, minutes?: number, log?: Function }} deps
 * @returns {Promise<{ checked: number, overdue: number, escalated: number, notified: number }>}
 */
async function watchRunning(deps) {
  const { db, messaging, now } = deps;
  const minutes = deps.minutes || responseMinutes();
  const log = deps.log || (() => {});
  let checked = 0;
  let overdue = 0;
  let escalated = 0;
  let notified = 0;
  for (const status of RUNNING) {
    const snap = await db.collection('errands').where('status', '==', status).get();
    for (const doc of snap.docs) {
      checked++;
      const e = doc.data();
      if (e.archived || !e.runnerId) continue;
      const number = e.number || 'Your errand';
      const parties = [e.requesterId, e.runnerId];

      const askedAt = typeof e.cancelRequestedAt === 'number' ? e.cancelRequestedAt : null;
      if (e.cancelRequestedBy && askedAt !== null && !e.cancelEscalatedAt
          && now >= askedAt + minutes * 60000) {
        try {
          await doc.ref.update(
            { cancelEscalatedAt: now, cancelEscalation: 'no_response',
              cancelEscalatedBy: 'system' },
            { lastUpdateTime: doc.updateTime },
          );
        } catch (_) {
          continue; // changed meanwhile; next run looks again
        }
        escalated++;
        const title = `Cancellation sent to USG/OSA · ${number}`;
        const body =
          `The cancellation request was not answered within ${minutes} ` +
          'minutes, so USG/OSA will review it and decide. Nothing is ' +
          'cancelled until they do.';
        for (const uid of parties) {
          notified += await tell(db, messaging, uid, doc.id, title, body, now);
        }
        continue; // one change per run; the overdue notice can follow next time
      }

      if (!e.overdueNotifiedAt && deadlineOf(e) < now) {
        try {
          await doc.ref.update(
            { overdueNotifiedAt: now },
            { lastUpdateTime: doc.updateTime },
          );
        } catch (_) {
          continue;
        }
        overdue++;
        const title = `Errand overdue · ${number}`;
        await tell(db, messaging, e.requesterId, doc.id, title,
          'The deadline passed. Check with your runner in the chat, or open ' +
          'the errand to see your options.', now).then((n) => { notified += n; });
        await tell(db, messaging, e.runnerId, doc.id, title,
          'The deadline passed. Deliver as soon as you can, or open the ' +
          'errand to release it or ask to cancel.', now).then((n) => { notified += n; });
      }
    }
  }
  log({ event: 'watch_running', checked, overdue, escalated, notified, minutes });
  return { checked, overdue, escalated, notified };
}

module.exports = { watchRunning, responseMinutes, RUNNING };
