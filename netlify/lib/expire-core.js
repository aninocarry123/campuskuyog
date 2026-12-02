/**
 * Marks open errands that nobody accepted before their deadline as
 * `expired`, and tells each requester (in-app notification + phone push)
 * that they can renew, repost or cancel it.
 *
 * Runs on a schedule (functions/expire-errands.js). The Firestore rules
 * already refuse late accepts, so this job only makes the state visible
 * and sends the notice; if it is late, nothing unsafe can happen.
 */
const { wants, sendToUser, androidPart } = require('./push-core');

/** ErrandModel.deadline */
function deadlineOf(e) {
  if (typeof e.deadlineAt === 'number') return e.deadlineAt;
  return (e.createdAt || 0) + (e.timeLimitMinutes || 15) * 60000;
}

/**
 * @param {{ db, messaging, now: number, log?: Function }} deps
 * @returns {Promise<{ expired: number, notified: number }>}
 */
async function expireDue(deps) {
  const { db, messaging, now } = deps;
  const log = deps.log || (() => {});
  const snap = await db.collection('errands').where('status', '==', 'posted').get();
  let expired = 0;
  let notified = 0;
  for (const doc of snap.docs) {
    const e = doc.data();
    if (e.runnerId || e.archived || deadlineOf(e) > now) continue;
    try {
      // Only if nothing changed since we read it (e.g. a runner accepted at
      // the last second, or the requester renewed it).
      await doc.ref.update(
        { status: 'expired', expiredAt: now },
        { lastUpdateTime: doc.updateTime },
      );
    } catch (_) {
      continue;
    }
    expired++;
    if (!e.requesterId) continue;
    const number = e.number || 'Your errand';
    const title = `Errand expired · ${number}`;
    const body =
      'No runner accepted it before the deadline. Open it to renew, ' +
      'repost or cancel it.';
    const ref = db.collection('notifications').doc();
    await ref.set({
      id: ref.id,
      toUid: e.requesterId,
      fromUid: 'system',
      type: 'expired',
      title,
      body,
      errandId: doc.id,
      read: false,
      createdAt: now,
      pushedAt: now,
    });
    const student = await db.doc(`students/${e.requesterId}`).get();
    if (student.exists && wants(student.data(), 'errand')) {
      notified += await sendToUser(db, messaging, e.requesterId, {
        notification: { title, body },
        data: { type: 'expired', errandId: doc.id },
        android: androidPart({ channelId: 'errands', tag: `errand_${doc.id}` }),
        apns: { payload: { aps: { sound: 'default' } } },
      });
    }
  }
  log({ event: 'expire_errands', checked: snap.docs.length, expired, notified });
  return { expired, notified };
}

module.exports = { expireDue, deadlineOf };
