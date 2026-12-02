/**
 * Firebase Admin app from Netlify environment variables (never from files
 * in git): FIREBASE_PROJECT_ID, FIREBASE_CLIENT_EMAIL, FIREBASE_PRIVATE_KEY.
 */
const { initializeApp, cert, getApps } = require('firebase-admin/app');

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
      // Stored on one line with literal "\n".
      privateKey: FIREBASE_PRIVATE_KEY.replace(/\n/g, '\n'),
    }),
  });
}

module.exports = { app };
