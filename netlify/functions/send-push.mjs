/**
 * POST /.netlify/functions/send-push
 * Authorization: Bearer <Firebase ID token of the signed-in student/admin>
 * Body: { "kind": "message", "chatId": "...", "messageId": "..." }
 *    or { "kind": "notification", "id": "..." }
 *
 * The Firebase service account lives only in Netlify's environment
 * variables (never in the app or in git):
 *   FIREBASE_PROJECT_ID, FIREBASE_CLIENT_EMAIL, FIREBASE_PRIVATE_KEY
 *
 * A modern (Request/Response) function so the per-user request counter in
 * Netlify Blobs can be read with strong consistency.
 */
import { getStore } from '@netlify/blobs';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import { getMessaging } from 'firebase-admin/messaging';
import firebaseApp from '../lib/firebase-app.js';
import rateLimit from '../lib/rate-limit.js';
import corsLib from '../lib/cors.js';
import core from '../lib/push-core.js';

const HEADERS = {
  'Content-Type': 'application/json',
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Content-Security-Policy': "default-src 'none'; frame-ancestors 'none'",
  'Referrer-Policy': 'no-referrer',
};

const { corsHeaders } = corsLib;
// Per request: CORS headers depend on the caller's Origin.
const replier = (cors) => (status, json) =>
  new Response(json === null ? null : JSON.stringify(json), {
    status,
    headers: { ...HEADERS, ...cors },
  });

export default async (req) => {
  const reply = replier(corsHeaders(req.headers.get('origin')));
  if (req.method === 'OPTIONS') return reply(204, null);
  if (req.method !== 'POST') return reply(405, { error: 'Use POST' });
  let body;
  try {
    const raw = await req.text();
    if (raw.length > 2048) throw new Error('too large');
    body = JSON.parse(raw || '{}');
  } catch (_) {
    return reply(400, { error: 'Bad request' });
  }
  const header = req.headers.get('authorization') || '';
  const idToken = header.startsWith('Bearer ') ? header.slice(7) : '';

  let deps;
  try {
    const a = firebaseApp.app();
    deps = {
      auth: getAuth(a),
      db: getFirestore(a),
      messaging: getMessaging(a),
      now: Date.now(),
      log: (entry) => console.log(JSON.stringify(entry)),
    };
  } catch (e) {
    console.error(JSON.stringify({ event: 'push_config_error', error: e.message }));
    return reply(503, { error: 'Push unavailable' });
  }
  // Per-user request limit. Without the store the request still goes
  // through; the failure is logged.
  try {
    deps.limit = rateLimit.limiter(
      getStore({ name: 'ratelimit', consistency: 'strong' }), 'push', deps.now, deps.log);
  } catch (e) {
    console.error(JSON.stringify({ event: 'rate_limit_setup_error', error: e.message }));
  }
  const res = await core.handlePush({ idToken, body }, deps);
  return reply(res.status, res.json);
};
