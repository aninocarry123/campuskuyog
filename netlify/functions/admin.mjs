/**
 * POST /.netlify/functions/admin
 * Authorization: Bearer <Firebase ID token>   (not needed for "redeem"
 *                                              and "signInFailed")
 * Body (JSON): { "action": "bootstrap" | "invite" | "list" | "revoke" |
 *                          "setStatus" | "redeem" | "signInFailed", ... }
 *
 * Administrator accounts and invitations. Every check is in
 * lib/admin-core.js. Needs ADMIN_BOOTSTRAP_SECRET (24+ characters) in the
 * Netlify environment for the one-time Super Admin setup.
 */
import crypto from 'node:crypto';
import { getStore } from '@netlify/blobs';
import rateLimit from '../lib/rate-limit.js';
import corsLib from '../lib/cors.js';
import { getAuth } from 'firebase-admin/auth';
import { getFirestore } from 'firebase-admin/firestore';
import firebaseApp from '../lib/firebase-app.js';
import core from '../lib/admin-core.js';

const HEADERS = {
  'Content-Type': 'application/json',
  'Cache-Control': 'no-store',
  'X-Content-Type-Options': 'nosniff',
  'X-Frame-Options': 'DENY',
  'Content-Security-Policy': "default-src 'none'; frame-ancestors 'none'",
  'Referrer-Policy': 'no-referrer',
};
const MAX_BODY = 4096;

const { corsHeaders } = corsLib;
const replier = (cors) => (status, json) =>
  new Response(json === null ? null : JSON.stringify(json), {
    status,
    headers: { ...HEADERS, ...cors },
  });

export default async (req, context) => {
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
  // Counted per IP for sign-up attempts and failed-login reports; only a
  // short hash is stored.
  const rawIp = (context && context.ip) || req.headers.get('x-nf-client-connection-ip') || 'unknown';
  const ip = crypto.createHash('sha256').update(rawIp).digest('hex').slice(0, 16);

  let deps;
  try {
    const a = firebaseApp.app();
    deps = {
      auth: getAuth(a),
      db: getFirestore(a),
      now: Date.now(),
      bootstrapSecret: process.env.ADMIN_BOOTSTRAP_SECRET || '',
      log: (entry) => console.log(JSON.stringify(entry)),
    };
    const store = getStore({ name: 'ratelimit', consistency: 'strong' });
    deps.limit = (name, key) => rateLimit.allow(store, name, key, deps.now, deps.log);
  } catch (e) {
    console.error(JSON.stringify({ event: 'admin_config_error', error: e.message }));
    return reply(503, { error: 'Unavailable' });
  }
  const res = await core.handleAdmin({ idToken, body, ip }, deps);
  return reply(res.status, res.json);
};
