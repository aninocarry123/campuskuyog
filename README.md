# CampusKuyog

A Flutter mobile app for campus errands. Students post errands (food, printing,
supplies and the like) and other verified students run them. USG / OSA
administrators verify students, approve errands, handle reports and watch for
misuse.

- **Frontend:** Flutter / Dart (Android first; also runs on iOS and web)
- **Backend:** Firebase Authentication, Cloud Firestore, Cloud Messaging,
  Netlify Functions (`netlify/`): phone push and errand expiry
- **Access control:** Firestore security rules (`firestore.rules`)

## Features

| Feature | Where |
|---|---|
| Registration (requires accepting the Data Privacy terms) | `screens/student/student_auth_screen.dart` |
| Login: student ID or email, plus a separate admin login | `services/auth_service.dart`, `screens/admin/admin_access_screen.dart` |
| Student ID verification by an admin | `screens/auth/verification_screen.dart`, admin **Verification** page |
| Dashboard | `screens/student/dashboard_tab.dart`, `AdminDashboardPage` |
| Profile: view, edit, photo, privacy settings | `screens/student/profile_tab.dart`, `settings_screens.dart` |
| Errands: post, edit, cancel, delete, QR / PIN handoff | `screens/student/post_errand_screen.dart`, `screens/errands/`, `screens/qr/` |
| Search and filtering | dashboard feed, My Errands, admin tables (`widgets/admin_table.dart`) |
| Notifications: in-app and phone push | `services/push_service.dart`, `netlify/functions/` |
| Reports and summaries | admin **Reports**, **Transactions**, **Analytics** and **Ratings** pages |
| Logout | profile tab, student and admin menus |

## Security checklist

| # | Requirement | How CampusKuyog meets it |
|---|---|---|
| 1 | Sign in before protected functions | `AuthGate` shows only public screens when signed out; Firestore rules require `request.auth` |
| 2 | Verify identity | Firebase Authentication (email + password); students must also pass admin ID verification before they can post or run errands |
| 3 | Role-based access | `admins/{uid}` collection; `isAdmin()` checks throughout `firestore.rules`; separate admin and student shells |
| 4 | No access to other users' accounts | Rules limit profile, photo, chat and errand reads/writes to the owner, the other party to the errand, and admins |
| 5 | Change / reset credentials securely | Change password (asks for the current password first); reset link by email that gives the same reply whether or not the email exists |
| 6 | Protect sensitive information | ID photos visible only to the owner and admins; students choose whether to share their name and details |
| 7 | Prevent unauthorized changes | Rules check which fields may change and who may change them; activity records are append-only |
| 8 | Least privilege | Students see only their own data and open errands; admin tools only in the admin shell |
| 9 | Secure handling of data | All traffic over HTTPS (Firebase); input checked in the app and again in the rules; Android cleartext traffic and app-data backup disabled |
| 10 | Secure logout | Logout records the event, removes this device's push token, ends the session and closes every protected screen. **Automatic logout after inactivity:** 30 minutes for students, 15 for admins, including time with the app in the background (`widgets/idle_timeout.dart`) |
| 11 | Activity logging | `activity` collection: sign-ins, sign-outs, password and profile changes; admin actions are logged too |
| 12 | Review of suspicious activity | Admin **Activity Log** page flags unusual patterns (for example, many sign-ins or devices); per-student trace screen |
| 13 | Protection against common threats | Rate limits (errand posting, PIN attempts); rules validate every write; release builds shrink and obfuscate the code (R8 + `--obfuscate`) |
| 14 | Kept up to date | Dependencies upgraded regularly (`npm audit` in `netlify/`); see `flutter pub outdated` |
| 15 | Safe error messages | `errText()` in `utils/ui.dart` turns errors into plain messages; the startup error screen hides technical detail in release builds |
| 16 | Regular backups | `tool/firestore_backup.py backup` (see below) |
| 17 | Restore | `tool/firestore_backup.py restore` (see below) |
| 18 | Report a security incident | Profile → Security & privacy → report an incident (`SecurityReportScreen`); admins review reports |
| 19 | Users told of their responsibilities | Data Privacy terms at registration; Security & privacy screen; in-app guides |
| 20 | Access removed when no longer needed | Admins can suspend students and remove other admins; students can request account deletion |

## Running the app

```bash
flutter pub get
flutter run
```

Tests:

```bash
flutter analyze
flutter test
python tool/rules_test.py     # Firestore rules; needs `firebase login`
```

## Release build

```bash
flutter build apk --release --obfuscate --split-debug-info=build/debug-info
```

`--obfuscate` hides the Dart class and function names. Keep `build/debug-info`
for each release: you need it to read that release's crash stack traces
(`flutter symbolize`). The Java/Kotlin code is shrunk by R8
(`android/app/build.gradle.kts`, `android/app/proguard-rules.pro`).

The release build is still signed with the debug key. Before publishing to
the Play Store, create an upload key and set `signingConfig` in
`android/app/build.gradle.kts`.

## Adding an administrator

Admin accounts are created with a single-use access code:

1. `python tool/new_admin_code.py` prints a random code
   (`KUYOG-` + 16 letters/digits). Nothing is written anywhere.
2. Firebase console → Firestore → `adminCodes` → Add document: document ID
   = the code, field `used` (boolean) = `false`.
3. Give the code privately to the new administrator, who enters it on the
   admin sign-up screen. It stops working once used.

The rules reject codes shorter than 12 characters after `KUYOG-`, and nobody
can read the `adminCodes` collection, so codes cannot be guessed or probed.
To remove an administrator, another admin revokes their access in the admin
**System Settings** page (requirement 20).

## Student accounts and password reset

- **Registration** needs full name, 10-digit Student ID, email, password
  (8+ characters with letters and numbers) and confirmation. The Student
  ID is reserved in `studentIds/{id}` so it can be used once; when the
  roster check is on, only roster IDs can register. If saving the profile
  fails, the new login is deleted again. A login left without a profile by
  an older failed registration is completed when the student registers
  again with the same email and password. A confirmation link is emailed
  (not required to continue).
- **Login** is by email and password only. The Student ID is for
  verification, not for logging in.
- **Older Student ID-only accounts** (`<id>@campuskuyog.app` logins) add an
  email to the *same* account (same uid: errands, messages, points, hours
  and history stay). Students who know their password use **Registered
  with only a Student ID?** on the login screen: Student ID + current
  password + email, then they open the confirmation link sent to that
  email. Students who forgot their password go to USG / OSA: after
  checking their school ID, an admin uses **Users → ⋮ → Add login email
  (older account)** (`netlify/functions/link-email.js`, admin-only, logged
  in adminLogs); the student then uses **Forgot password?** with that
  email, which proves they own it.
- **Forgot password** sends Firebase Authentication's reset email. Its link
  opens Firebase's secure page (`activity-57280.firebaseapp.com/__/auth/action`),
  where the new password is saved; the student then logs in with it. If the
  link will not open, it can be pasted into the app (**Link not opening?
  Paste it here**). Links work once and expire after 1 hour. The app gives
  the same reply whether or not an email has an account, and allows one
  request per minute per device (Firebase adds its own limits).
- **Student ID-only accounts** have no email until they add one (above),
  so they cannot get a reset link before that. The form refuses every
  Student ID the same way, so it never reveals which IDs exist.

Reset emails come from `noreply@activity-57280.firebaseapp.com`. In the
Firebase console → Project settings → General, set **Public-facing name**
to `CampusKuyog` so the email and the reset page say CampusKuyog (it is
shown as `%APP_NAME%` in Authentication → Templates).

## Deploying the backend

```bash
firebase deploy --only firestore:rules
firebase deploy --only functions
```

## Phone push notifications (Netlify)

The project stays on the free Spark plan, so pushes are sent by a Netlify
Function (`netlify/functions/send-push.js`) instead of Cloud Functions.

1. The app saves a chat message (or an in-app notification) in Firestore.
2. Only after the save succeeds, it calls the function with the record's id
   and the user's Firebase ID token.
3. The function verifies the token, checks that the sender wrote the record
   and (for chats) is one of the two participants, skips it if the
   recipient turned the setting off, pushes it to the recipient's devices
   once (`pushedAt`), and deletes dead device tokens.

The Firebase service account is stored only in Netlify environment
variables, never in the app or in git.

Set-up (once):

1. Firebase console → Project settings → Service accounts → **Generate new
   private key**.
2. `cd netlify && npm install && netlify login`, then
   `netlify deploy --prod --no-build --dir public --functions functions --site-name campuskuyog-push`.
   The live site is `campuskuyog-push` (team `carry-anino`). In its
   Access & security settings, Netlify login protection must be **off**,
   or phones get a login page instead of the function.
3. Netlify → campuskuyog-push → Project configuration → Environment
   variables (all scopes, all contexts; the free plan cannot mark them
   secret or limit them to Functions, but only team members can see them):
   - `FIREBASE_PROJECT_ID` = `project_id` from the key file
   - `FIREBASE_CLIENT_EMAIL` = `client_email`
   - `FIREBASE_PRIVATE_KEY` = `private_key` (paste as-is, keeping each `\n`)
   Then delete the key file from your computer and redeploy.
4. `AppConstants.pushEndpoint` points at
   `https://campuskuyog-push.netlify.app/.netlify/functions/send-push`.
   A request with no or a forged sign-in must return `401 Sign in required`.

To revoke the key: Firebase console → Project settings → Service accounts →
Manage service account permissions → Keys → delete it, then generate a new
one and replace the three variables.

Tests: `cd netlify && npm test`. Uses firebase-admin 13: version 14 pulls in an
ESM-only `jose` that Netlify's function runtime cannot load.

## Backup and recovery

The free Spark plan has no automatic Firestore backups, so the responsible
administrator runs the backup script (signed in with `firebase login`):

```bash
python tool/firestore_backup.py backup                     # saves to backups/
python tool/firestore_backup.py verify  backups/<file>     # summary only
python tool/firestore_backup.py restore backups/<file>     # dry run
python tool/firestore_backup.py restore backups/<file> --yes
```

Run a backup at least weekly and before every rules or functions deployment.
Backup files contain personal data: keep them private. They are excluded from
git.
