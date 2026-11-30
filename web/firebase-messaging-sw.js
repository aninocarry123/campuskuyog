// Service worker for web push (Firebase Cloud Messaging).
// Shows notifications sent by the Cloud Functions while the tab is closed.
// The config below is the public web config from lib/firebase_options.dart.
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/10.12.2/firebase-messaging-compat.js');

firebase.initializeApp({
  apiKey: 'AIzaSyCkcmtUae59qSdbcjeOY3ogodNw6YAoIYE',
  appId: '1:945418700749:web:914d64af6dab9ae23c6684',
  messagingSenderId: '945418700749',
  projectId: 'activity-57280',
  authDomain: 'activity-57280.firebaseapp.com',
  storageBucket: 'activity-57280.firebasestorage.app',
});

firebase.messaging();
