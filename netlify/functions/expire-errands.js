/**
 * Scheduled (every 10 minutes, see netlify.toml): expires open errands that
 * passed their deadline without a runner, and notifies the requesters.
 * Netlify scheduled functions are free and cannot be called from outside.
 */
const { getFirestore } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const { app } = require('../lib/firebase-app');
const { expireDue } = require('../lib/expire-core');

exports.handler = async () => {
  try {
    const a = app();
    const result = await expireDue({
      db: getFirestore(a),
      messaging: getMessaging(a),
      now: Date.now(),
      log: (entry) => console.log(JSON.stringify(entry)),
    });
    return { statusCode: 200, body: JSON.stringify(result) };
  } catch (e) {
    console.error(JSON.stringify({ event: 'expire_error', error: e.message }));
    return { statusCode: 500, body: '{"error":"failed"}' };
  }
};
