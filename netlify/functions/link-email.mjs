/**
 * POST /.netlify/functions/link-email
 * Authorization: Bearer <Firebase ID token of a USG / OSA admin>
 * Body: { "studentUid": "...", "email": "student@school.edu.ph" }
 *
 * Gives an older Student ID-only account a real login email (same account,
 * same uid). See lib/link-email-core.js for every check.
 *
 * A modern (Request/Response) function so the per-user request counter in
 * Netlify Blobs can be read with strong consistency.
 */
import { getStore } from '@netlify/blobs';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import firebaseApp from '../lib/firebase-app.js';
import rateLimit from '../lib/rate-limit.js';
import corsLib from '../lib/cors.js';
import core from '../lib/link-email-core.js';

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
    if (raw.length > 1024) throw new Error('too large');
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
      now: Date.now(),
      log: (entry) => console.log(JSON.stringify(entry)),
    };
  } catch (e) {
    console.error(JSON.stringify({ event: 'link_config_error', error: e.message }));
    return reply(503, { error: 'Unavailable' });
  }
  try {
    deps.limit = rateLimit.limiter(
      getStore({ name: 'ratelimit', consistency: 'strong' }), 'link-email', deps.now, deps.log);
  } catch (e) {
    console.error(JSON.stringify({ event: 'rate_limit_setup_error', error: e.message }));
  }
  const res = await core.handleLinkEmail({ idToken, body }, deps);
  return reply(res.status, res.json);
};
