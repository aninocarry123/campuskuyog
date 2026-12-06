/**
 * POST /.netlify/functions/attachments
 * Authorization: Bearer <Firebase ID token>
 * Body (JSON): { "action": "start" | "chunk" | "finish" | "download" | "remove", ... }
 *
 * Errand document attachments, stored privately in Netlify Blobs (store
 * "attachments"). Every check is in lib/attachments-core.js.
 *
 * A modern (Request/Response) function: only these get strongly consistent
 * Blobs reads, which "finish" and "download" need to read back the parts
 * that were just stored.
 */
import { getStore } from '@netlify/blobs';
import rateLimit from '../lib/rate-limit.js';
import corsLib from '../lib/cors.js';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import firebaseApp from '../lib/firebase-app.js';
import core from '../lib/attachments-core.js';

const HEADERS = {
  'Content-Type': 'application/json',
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Content-Security-Policy': "default-src 'none'; frame-ancestors 'none'",
  'Referrer-Policy': 'no-referrer',
};

// One 2 MB part as base64 plus a little JSON.
const MAX_BODY = 3 * 1024 * 1024;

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
    if (raw.length > MAX_BODY) throw new Error('too large');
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
      store: getStore({ name: 'attachments', consistency: 'strong' }),
      now: Date.now(),
      log: (entry) => console.log(JSON.stringify(entry)),
    };
    deps.limit = rateLimit.limiter(
      getStore({ name: 'ratelimit', consistency: 'strong' }), 'attachments', deps.now, deps.log);
  } catch (e) {
    console.error(JSON.stringify({ event: 'attachments_config_error', error: e.message }));
    return reply(503, { error: 'Unavailable' });
  }
  const res = await core.handleAttachments({ idToken, body }, deps);
  return reply(res.status, res.json);
};
