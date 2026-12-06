/**
 * Scheduled (every 10 minutes, see netlify.toml):
 * - expires open errands that passed their deadline without a runner, and
 *   notifies the requesters (lib/expire-core.js);
 * - tells both sides once when an accepted errand is overdue, and sends
 *   cancellation requests nobody answered in time to USG/OSA
 *   (lib/overdue-core.js);
 * - deletes the parts of attachment uploads abandoned for over an hour
 *   (lib/attachments-core.js), so no orphaned file data is kept.
 * Netlify scheduled functions are free and cannot be called from outside.
 */
const { getFirestore } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const { app } = require('../lib/firebase-app');
const { expireDue } = require('../lib/expire-core');
const { watchRunning } = require('../lib/overdue-core');
const { connectLambda, getStore } = require('@netlify/blobs');
const { sweepUploads } = require('../lib/attachments-core');
const { sweepCounters } = require('../lib/rate-limit');

exports.handler = async (event) => {
  try {
    const a = app();
    const deps = {
      db: getFirestore(a),
      messaging: getMessaging(a),
      now: Date.now(),
      log: (entry) => console.log(JSON.stringify(entry)),
    };
    const expiry = await expireDue(deps);
    const running = await watchRunning(deps);
    let uploads = {};
    try {
      connectLambda(event);
      uploads = await sweepUploads({ ...deps, store: getStore('attachments') });
      uploads = { ...uploads, ...(await sweepCounters(getStore('ratelimit'), deps.now)) };
    } catch (e) {
      console.error(JSON.stringify({ event: 'upload_sweep_error', error: e.message }));
    }
    return { statusCode: 200, body: JSON.stringify({ ...expiry, ...running, ...uploads }) };
  } catch (e) {
    console.error(JSON.stringify({ event: 'expire_error', error: e.message }));
    return { statusCode: 500, body: '{"error":"failed"}' };
  }
};
