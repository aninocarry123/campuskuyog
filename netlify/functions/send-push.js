/**
 * POST /.netlify/functions/send-push
 * Authorization: Bearer <Firebase ID token of the signed-in student/admin>
 * Body: { "kind": "message", "chatId": "...", "messageId": "..." }
 *    or { "kind": "notification", "id": "..." }
 *
 * The Firebase service account lives only in Netlify's environment
 * variables (never in the app or in git):
 *   FIREBASE_PROJECT_ID, FIREBASE_CLIENT_EMAIL, FIREBASE_PRIVATE_KEY
 */
const { initializeApp, cert, getApps } = require('firebase-admin/app');
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');
const { getMessaging } = require('firebase-admin/messaging');
const { handlePush } = require('../lib/push-core');

function app() {
  if (getApps().length) return getApps()[0];
  const { FIREBASE_PROJECT_ID, FIREBASE_CLIENT_EMAIL, FIREBASE_PRIVATE_KEY } =
    process.env;
  if (!FIREBASE_PROJECT_ID || !FIREBASE_CLIENT_EMAIL || !FIREBASE_PRIVATE_KEY) {
    throw new Error('Firebase credentials are not configured');
  }
  return initializeApp({
    credential: cert({
      projectId: FIREBASE_PROJECT_ID,
      clientEmail: FIREBASE_CLIENT_EMAIL,
      // Netlify stores the key on one line with literal "\n".
      privateKey: FIREBASE_PRIVATE_KEY.replace(/\\n/g, '\n'),
    }),
  });
}

const HEADERS = {
  'Content-Type': 'application/json',
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'Authorization, Content-Type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Cache-Control': 'no-store',
};

exports.handler = async (event) => {
  if (event.httpMethod === 'OPTIONS') {
    return { statusCode: 204, headers: HEADERS, body: '' };
  }
  if (event.httpMethod !== 'POST') {
    return { statusCode: 405, headers: HEADERS, body: '{"error":"Use POST"}' };
  }
  let body;
  try {
    if ((event.body || '').length > 2048) throw new Error('too large');
    body = JSON.parse(event.body || '{}');
  } catch (_) {
    return { statusCode: 400, headers: HEADERS, body: '{"error":"Bad request"}' };
  }
  const header = event.headers.authorization || event.headers.Authorization || '';
  const idToken = header.startsWith('Bearer ') ? header.slice(7) : '';

  let deps;
  try {
    const a = app();
    deps = {
      auth: getAuth(a),
      db: getFirestore(a),
      messaging: getMessaging(a),
      now: Date.now(),
      log: (entry) => console.log(JSON.stringify(entry)),
    };
  } catch (e) {
    console.error(JSON.stringify({ event: 'push_config_error', error: e.message }));
    return { statusCode: 503, headers: HEADERS, body: '{"error":"Push unavailable"}' };
  }
  const res = await handlePush({ idToken, body }, deps);
  return {
    statusCode: res.status,
    headers: HEADERS,
    body: JSON.stringify(res.json),
  };
};
