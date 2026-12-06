'use strict';
/**
 * Which websites may call the functions from a browser. The hosted web app
 * and this computer (localhost, for development and tests) only, instead of
 * any site. Requests from the Android app carry no Origin and are not
 * affected: CORS is enforced by browsers only. Every function still
 * requires a valid Firebase ID token.
 */
const ALLOWED = ['https://campuskuyog-app.netlify.app'];
const LOCAL = /^http:\/\/(localhost|127\.0\.0\.1)(:\d{1,5})?$/;

const allowedOrigin = (origin) =>
  typeof origin === 'string' && (ALLOWED.includes(origin) || LOCAL.test(origin));

/** CORS headers for a request from [origin]. */
function corsHeaders(origin) {
  const h = {
    'Access-Control-Allow-Headers': 'Authorization, Content-Type',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    Vary: 'Origin',
  };
  if (allowedOrigin(origin)) h['Access-Control-Allow-Origin'] = origin;
  return h;
}

module.exports = { corsHeaders, allowedOrigin, ALLOWED };
