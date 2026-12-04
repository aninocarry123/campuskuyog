/**
 * POST /.netlify/functions/link-email
 * Authorization: Bearer <Firebase ID token of a USG / OSA admin>
 * Body: { "studentUid": "...", "email": "student@school.edu.ph" }
 *
 * Gives an older Student ID-only account a real login email (same account,
 * same uid). See lib/link-email-core.js for every check.
 */
const { getAuth } = require('firebase-admin/auth');
const { getFirestore } = require('firebase-admin/firestore');
const { app } = require('../lib/firebase-app');
const { handleLinkEmail } = require('../lib/link-email-core');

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
    if ((event.body || '').length > 1024) throw new Error('too large');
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
      now: Date.now(),
      log: (entry) => console.log(JSON.stringify(entry)),
    };
  } catch (e) {
    console.error(JSON.stringify({ event: 'link_config_error', error: e.message }));
    return { statusCode: 503, headers: HEADERS, body: '{"error":"Unavailable"}' };
  }
  const res = await handleLinkEmail({ idToken, body }, deps);
  return { statusCode: res.status, headers: HEADERS, body: JSON.stringify(res.json) };
};
