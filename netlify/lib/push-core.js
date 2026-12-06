/**
 * CampusKuyog push logic, kept free of Netlify and of how Firebase is set
 * up so it can be unit-tested with fakes (see ../test/push-core.test.js).
 *
 * Nothing in the request is trusted except the Firebase ID token:
 *  - the sender is whoever the verified token says,
 *  - the message or notification is read from Firestore and must have been
 *    written by that sender,
 *  - for chat messages the sender must be one of the chat's two
 *    participants, and the push goes only to the other one,
 *  - each message / notification is pushed at most once (pushedAt),
 *  - the recipient's notification settings are respected,
 *  - device tokens FCM reports as dead are deleted.
 */

const MAX_AGE_MS = 10 * 60 * 1000; // ignore requests for old records
const ID_RE = /^[A-Za-z0-9_-]{1,128}$/;
const STALE_TOKEN_CODES = new Set([
  'messaging/registration-token-not-registered',
  'messaging/invalid-registration-token',
  'messaging/invalid-argument',
]);

class PushError extends Error {
  constructor(status, message) {
    super(message);
    this.status = status;
  }
}

/** Notification type -> student preference key (NotificationSettings). */
function prefKey(type) {
  if (type === 'message') return 'message';
  if (type === 'new_errand') return 'new_errand';
  return 'errand';
}

function wants(student, key) {
  const prefs = (student && student.notifPrefs) || {};
  return prefs[key] !== false;
}

function firstName(student) {
  const name = String((student && student.fullName) || '').trim();
  return name ? name.split(/\s+/)[0] : '';
}

function clip(text, n) {
  const t = String(text || '').replace(/\s+/g, ' ').trim();
  return t.length > n ? `${t.slice(0, n - 1)}…` : t;
}

/**
 * Claims a record for pushing inside a transaction, so two requests for the
 * same record cannot both send. `check(data)` throws a PushError when the
 * caller may not push it. Returns the record's data.
 */
async function claim(db, ref, now, check) {
  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new PushError(404, 'Not found');
    const data = snap.data();
    check(data);
    if (data.pushedAt) throw new PushError(409, 'Already sent');
    if (typeof data.createdAt === 'number' && now - data.createdAt > MAX_AGE_MS) {
      throw new PushError(410, 'Too old');
    }
    tx.update(ref, { pushedAt: now });
    return data;
  });
}

/** Sends to every device of `uid`; deletes dead tokens. Returns sent count. */
async function sendToUser(db, messaging, uid, payload) {
  const snap = await db.collection(`students/${uid}/devices`).get();
  const devices = snap.docs.map((d) => ({ token: d.id, ref: d.ref }));
  if (!devices.length) return 0;
  let sent = 0;
  for (let i = 0; i < devices.length; i += 500) {
    const chunk = devices.slice(i, i + 500);
    const res = await messaging.sendEachForMulticast({
      ...payload,
      tokens: chunk.map((d) => d.token),
    });
    sent += res.successCount;
    await Promise.all(
      res.responses.map((r, j) =>
        !r.success && r.error && STALE_TOKEN_CODES.has(r.error.code)
          ? chunk[j].ref.delete()
          : null,
      ),
    );
  }
  return sent;
}

function androidPart({ channelId, tag }) {
  return {
    priority: 'high',
    collapseKey: tag,
    notification: {
      channelId,
      // Same tag = the newer notification replaces the older one, so a chat
      // shows one up-to-date notification instead of a pile.
      tag,
      icon: 'ic_stat_campuskuyog',
      color: '#125B53',
    },
  };
}

async function pushMessage(deps, uid, { chatId, messageId }) {
  const { db, messaging, now } = deps;
  if (!ID_RE.test(chatId || '') || !ID_RE.test(messageId || '')) {
    throw new PushError(400, 'Bad request');
  }
  const chat = (await db.doc(`chats/${chatId}`).get()).data();
  const people = (chat && chat.participants) || [];
  if (!people.includes(uid)) throw new PushError(403, 'Not allowed');
  const to = people.find((p) => p && p !== uid);
  if (!to) throw new PushError(404, 'No recipient');

  const msg = await claim(
    db,
    db.doc(`chats/${chatId}/messages/${messageId}`),
    now,
    (m) => {
      if (m.senderId !== uid) throw new PushError(403, 'Not allowed');
    },
  );

  const [sender, recipient] = await Promise.all([
    db.doc(`students/${uid}`).get(),
    db.doc(`students/${to}`).get(),
  ]);
  if (!recipient.exists || !wants(recipient.data(), 'message')) {
    return { sent: 0, skipped: 'preference' };
  }
  const name = firstName(sender.data()) || 'New message';
  const title = chat.errandNumber ? `${name} · ${chat.errandNumber}` : name;
  const sent = await sendToUser(db, messaging, to, {
    notification: { title, body: clip(msg.text, 100) },
    data: { type: 'message', chatId, errandId: chatId },
    android: androidPart({ channelId: 'messages', tag: `chat_${chatId}` }),
    apns: { payload: { aps: { sound: 'default', 'thread-id': chatId } } },
  });
  return { sent, to };
}

async function pushNotification(deps, uid, { id }) {
  const { db, messaging, now } = deps;
  if (!ID_RE.test(id || '')) throw new PushError(400, 'Bad request');
  const isAdmin = (await db.doc(`admins/${uid}`).get()).exists;

  const n = await claim(db, db.doc(`notifications/${id}`), now, (d) => {
    if (d.fromUid !== uid) throw new PushError(403, 'Not allowed');
  });
  // Chat messages are pushed per message (pushMessage), not here.
  if (n.type === 'message' || !n.toUid || n.toUid === uid) {
    return { sent: 0, skipped: 'type' };
  }
  // Students may only notify the other party of a shared errand (the same
  // check the Firestore rules make when the notification is created).
  if (!isAdmin) {
    const e = n.errandId
      ? (await db.doc(`errands/${n.errandId}`).get()).data()
      : null;
    const party = e ? [e.requesterId, e.runnerId] : [];
    if (!party.includes(uid) || !party.includes(n.toUid)) {
      throw new PushError(403, 'Not allowed');
    }
  }
  const recipient = await db.doc(`students/${n.toUid}`).get();
  if (!recipient.exists || !wants(recipient.data(), prefKey(n.type))) {
    return { sent: 0, skipped: 'preference' };
  }
  const sent = await sendToUser(db, messaging, n.toUid, {
    notification: { title: clip(n.title, 80) || 'CampusKuyog', body: clip(n.body, 160) },
    data: { type: n.type || 'system', errandId: n.errandId || '' },
    android: androidPart({
      channelId: 'errands',
      tag: `errand_${n.errandId || id}`,
    }),
    apns: { payload: { aps: { sound: 'default' } } },
  });
  return { sent, to: n.toUid };
}

/**
 * Handles one push request.
 * @param {{ idToken?: string, body: any }} req
 * @param {{ auth, db, messaging, now: number, log?: Function }} deps
 * @returns {Promise<{ status: number, json: object }>}
 */
async function handlePush(req, deps) {
  const log = deps.log || (() => {});
  try {
    if (!req.idToken) throw new PushError(401, 'Sign in required');
    let uid;
    try {
      uid = (await deps.auth.verifyIdToken(req.idToken, true)).uid;
    } catch (_) {
      throw new PushError(401, 'Sign in required');
    }
    if (deps.limit && !(await deps.limit(uid))) {
      throw new PushError(429, 'Too many requests. Wait a minute and try again.');
    }
    const body = req.body || {};
    let result;
    if (body.kind === 'message') {
      result = await pushMessage(deps, uid, body);
    } else if (body.kind === 'notification') {
      result = await pushNotification(deps, uid, body);
    } else {
      throw new PushError(400, 'Bad request');
    }
    // Audit trail without message contents.
    log({ event: 'push', kind: body.kind, from: uid, ...result });
    return { status: 200, json: { sent: result.sent } };
  } catch (e) {
    if (e instanceof PushError) {
      log({ event: 'push_refused', status: e.status, reason: e.message });
      return { status: e.status, json: { error: e.message } };
    }
    log({ event: 'push_error', error: String(e && e.message) });
    return { status: 500, json: { error: 'Push failed' } };
  }
}

module.exports = {
  handlePush,
  PushError,
  prefKey,
  wants,
  sendToUser,
  androidPart,
  MAX_AGE_MS,
};
