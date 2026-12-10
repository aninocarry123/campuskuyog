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
| Login: email and password (Student ID is for verification only), plus a separate admin login | `services/auth_service.dart`, `screens/admin/admin_access_screen.dart` |
| Student ID verification by an admin | `screens/auth/verification_screen.dart`, admin **Verification** page |
| Dashboard | `screens/student/dashboard_tab.dart`, `AdminDashboardPage` |
| Profile: view, edit, photo, privacy settings | `screens/student/profile_tab.dart`, `settings_screens.dart` |
| Errands: post, edit, cancel, delete, QR / PIN handoff; overdue and cancellation handling with USG/OSA review | `screens/student/post_errand_screen.dart`, `screens/errands/`, `screens/qr/` |
| Search and filtering | dashboard feed, My Errands, admin tables (`widgets/admin_table.dart`) |
| Notifications: in-app and phone push | `services/push_service.dart`, `netlify/functions/` |
| Document attachments (Word, PDF, images) for printing and document errands | `services/attachment_service.dart`, `screens/errands/attachment_widgets.dart`, `netlify/functions/attachments.mjs` |
| Reports and summaries | admin **Reports**, **Transactions**, **Analytics** (with **Download CSV**) and **Ratings** pages |
| Logout | profile tab, student and admin menus |

## Security checklist

| # | Requirement | How CampusKuyog meets it |
|---|---|---|
| 1 | Sign in before protected functions | `AuthGate` shows only public screens when signed out; Firestore rules require `request.auth` |
| 2 | Verify identity | Firebase Authentication (email + password); students must confirm their email through the emailed link before they can send their student ID, then pass admin ID verification before they can post or run errands (both checked in the app and in `firestore.rules`) |
| 3 | Role-based access | `admins/{uid}` collection; `isAdmin()` checks throughout `firestore.rules`; separate admin and student shells |
| 4 | No access to other users' accounts | Rules limit profile, photo, chat and errand reads/writes to the owner, the other party to the errand, and admins |
| 5 | Change / reset credentials securely | Change password (asks for the current password first); reset link by email that gives the same reply whether or not the email exists |
| 6 | Protect sensitive information | ID photos visible only to the owner and admins; students choose whether to share their name and details |
| 7 | Prevent unauthorized changes | Rules check which fields may change and who may change them; activity records are append-only |
| 8 | Least privilege | Students see only their own data and open errands; admin tools only in the admin shell |
| 9 | Secure handling of data | All traffic over HTTPS (Firebase); input checked in the app and again in the rules; Android cleartext traffic and app-data backup disabled |
| 10 | Secure logout | Logout records the event, removes this device's push token, ends the session and closes every protected screen. **Automatic logout after inactivity:** 30 minutes for students, 15 for admins, including time with the app in the background (`widgets/idle_timeout.dart`) |
| 11 | Activity logging | `activity` collection: sign-ins, sign-outs, password and profile changes; admin actions (approvals, cancellation decisions, report downloads) are logged too |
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

Release builds are signed with the upload key: `android/app/upload-keystore.jks`
and its passwords in `android/key.properties`. Both are git-ignored and must
never be shared or committed. Keep a private backup of the two files: without
them you cannot publish updates to the same app. On a computer without
`key.properties` the build falls back to the debug key.

Before publishing to the Play Store, also change the application ID
(`com.example.my_app` in `android/app/build.gradle.kts`, which the Play Store
refuses) and register the new ID in Firebase so `google-services.json`
matches.

## Administrators (Super Admin and Admin)

Two levels, stored in `admins/{uid}.role` and in the matching Firebase
custom claim:

- **Super Admin** — invites, activates and deactivates administrators
  (admin console → **Admin Management**).
- **Admin** — uses the admin console; cannot create administrators.
  Accounts made before roles existed count as Admin.

Everything that grants or removes admin access runs on the server
(`netlify/functions/admin.mjs`, checks in `netlify/lib/admin-core.js`,
Firebase Admin SDK). The Firestore rules refuse every app write to
`admins`, `inactiveAdmins`, `adminInvitations` and the old `adminCodes`.

**First Super Admin (one time).** In Netlify → `campuskuyog-push` →
Environment variables, set `ADMIN_BOOTSTRAP_SECRET` to a long random value
(24+ characters) and redeploy. An existing admin then opens **System
Settings → First-time Super Admin setup** and enters that secret. It only
works while no Super Admin exists; students can never use it.

**Inviting an administrator.** Admin Management → enter the person's email,
role and office → **Create invitation and access code**. The server makes a
random code like `CK-7KQM-X3PD-9WTR` (`crypto.randomBytes`, 60 bits), stores
only its SHA-256 hash in `adminInvitations`, and shows the code once with a
**Copy** button. Send it privately. The code:

- works only for the invited email, once, within 24 hours;
- is claimed in a Firestore transaction before the account is made, so two
  people cannot redeem it at the same time;
- is released again if creating the account fails (the half-made login is
  deleted);
- can be revoked while unused.

The invited person opens Admin access → **Sign up** and enters full name,
the invited email, password (8+ with letters and numbers), confirmation and
the code. The server creates the Firebase account, sets the role claim and
writes `admins/{uid}`.

**Deactivating.** Admin Management → **Deactivate** moves the record to
`inactiveAdmins/{uid}` (so the rules stop that admin on the next request),
disables the login and ends open sessions. **Activate** reverses it. You
cannot deactivate yourself or the last Super Admin. Every action is written
to the Activity Log (`adminLogs`). Codes, passwords and tokens are never
logged. Requests are rate limited (sign-up attempts per IP address).

## Student accounts and password reset

- **Registration** needs full name, 10-digit Student ID, email, course /
  program, year level, password (8+ characters with letters and numbers)
  and confirmation. The Student ID is only for identity and eligibility:
  it is reserved in `studentIds/{id}` so it can be used once, and when the
  roster check is on only roster IDs can register. If saving the profile
  fails, the new login is deleted again. A login left without a profile by
  an earlier failed registration is completed when the student registers
  again with the same email and password. A confirmation link is emailed;
  USG / OSA approval of the ID photo is still needed to post or run
  errands.
- **Login** is by email and password only. A Student ID is never a login.
  The old Student ID login and the "Add your email" screen for older
  accounts were removed (no accounts still used them).
- **Forgot password** sends Firebase Authentication's reset email
  (`sendPasswordResetEmail` with the web app as the continue address).
  Today its link opens Firebase's secure reset page
  (`activity-57280.firebaseapp.com/__/auth/action`): the student types the
  new password and saves it, then **Continue** returns to CampusKuyog to
  log in. Links work once and expire after 1 hour. The link can also be
  pasted into the app (**Link not opening? Paste it here**), which opens
  the CampusKuyog reset page. The app gives the same reply whether or not
  an email has an account, and allows one request per minute per device
  (Firebase adds its own limits).
- **CampusKuyog reset page** (`ResetPasswordScreen`): opened as
  `https://campuskuyog-app.netlify.app/?mode=resetPassword&oobCode=…` it
  checks the link, asks for the new password twice and saves it through
  Firebase. An invalid, used or expired link shows an error and a button to
  request a new one. The same web app also handles the other email links
  (confirm email, confirm a new login email, undo an email change).

To make the email link open the CampusKuyog page directly (optional):

1. Firebase console → Authentication → **Settings → Authorized domains**
   must include `campuskuyog-app.netlify.app` (added 7 Dec 2026).
2. Authentication → **Templates → Password reset → Edit (pencil) →
   Customize action URL:** `https://campuskuyog-app.netlify.app/`. This
   one action URL is used by every email template; the web app handles all
   of them. The Firebase API refused this change for this project
   (`EMAIL_TEMPLATE_UPDATE_NOT_ALLOWED`, 7 Dec 2026); it can only be tried
   in the console. Deploy the web app before changing it.

Emails come from `noreply@activity-57280.firebaseapp.com`. In the
Firebase console → Project settings → General, set **Public-facing name**
to `CampusKuyog` so the email says CampusKuyog (it is shown as
`%APP_NAME%` in Authentication → Templates).

## Errand report (CSV)

Admin → **Analytics & Reports** → **Download CSV** saves
`campuskuyog-errands-<date>-<time>.csv`: one row per errand document in
Firestore, every status, archived ones included (the dashboard numbers
leave archived errands out). It is built from the live data the admin
panel already loads (`lib/services/errand_report.dart`); nothing is
sample or cached.

* Web: a normal browser download. Android: saved straight into the
  phone's **Downloads** folder (Android 9 and older: a "Save to" dialog).
  iOS: a "Save to" dialog (not yet tested on an iPhone).
* Columns: errand details, status (plus Overdue / Cancellation requested /
  With USG/OSA flags), dates, requester and runner, locations, costs and
  payment methods, recognition hours, cancellation and USG/OSA decisions,
  approval review, renewals, reposts and archiving. "Last activity" is the
  newest of the errand's own recorded times (errands keep no separate
  "updated" time).
* Privacy: names appear only for students who allowed sharing ("Name
  hidden" otherwise, as in the rest of the admin panel); hand-off PINs,
  PIN guesses and receipt photos are never exported. Every download is
  recorded in the activity log ("Downloaded the errand report (CSV)").
* Safe to open in Excel or Google Sheets: UTF-8 with BOM, properly quoted,
  and text that starts like a formula (`=`, `+`, `-`, `@`) is prefixed with
  `'` so it cannot run.

## Overdue errands and cancellations

An accepted errand is never cancelled automatically. The ways out:

| Situation | What happens |
|-----------|--------------|
| Runner, nothing bought yet | **Release errand**: cancelled at once, runner is free |
| Requester, runner 15+ min overdue, nothing bought | **Cancel overdue errand** |
| Either side asks to cancel | The other side has **30 minutes** to approve or decline |
| Approved, nothing bought | Cancelled at once |
| Approved after money was spent | The delivery is cancelled at once (runner free); the expense (cost, receipt) waits for USG/OSA as a separate **settlement** |
| No answer within 30 minutes | Sent to USG/OSA, by either student (**Send to USG/OSA**) or by the scheduled job |

The scheduled Netlify job (`expire-errands`, every 10 minutes, free plan)
also tells both students once when an errand becomes overdue, and sends
unanswered requests to USG/OSA. Both students are notified in the app and
by push.

**One errand at a time is enforced by the server:** accepting writes the
runner's lock (`runnerActive/{uid}`) in the same transaction, and the
rules refuse it while the errand it points at is still running. A lock
whose errand ended in any way (completed, cancelled, released, expired,
deleted) never blocks, so no exit path has to clear it and a runner can
never be left stuck by an old record.

**Expense settlement:** an errand cancelled after money was spent shows
*Expense to settle*. USG/OSA open it, check the cost and receipt, and use
**Record settlement** ("Requester pays the runner ₱100 in cash"); it is
logged (*Settled an errand expense*) and both students are told. The
delivery stays cancelled. Cases agreed before this change show **Finish
cancellation** to the two students.

**USG/OSA:** the dashboard shows *Cancellations & expenses to settle*; Errands →
*Overdue errands & cancellations* lists them (filters: Overdue, Cancel
requests, USG/OSA review). Open one to see the reason, times, actual cost
and receipt, then choose **Cancel errand**, **Continue errand** or **Mark
completed (delivered)**, with a note both students see (for example how
money already spent is settled). Each decision is written with an audit
entry (*Activity log → Settled a cancellation request*). After a
cancellation the runner can accept other errands and the requester can
repost; the original errand, chat, cost and receipt stay in the history.

While an unanswered request is with USG/OSA the errand is still running, so the runner cannot accept other errands until they decide; the
asker can still withdraw the request. The 30 minutes is
`AppConstants.cancelResponseMinutes`, `cancelTimeout()` in
`firestore.rules` and the Netlify env var `CANCEL_RESPONSE_MINUTES`; change
all three together.

## Errand attachments (Word, PDF, images)

Printing / Photocopy and Document drop-off errands can carry files: the
requester attaches them on **Post new errand** (or later on the errand page),
and the runner who accepts downloads the original file to print it.

- Formats: `.docx`, `.doc`, `.pdf`, `.jpg`, `.jpeg`, `.png`. Macro-enabled
  Word files (`.docm`, or a `.docx`/`.doc` that contains macros) and every
  other type are refused. Canteen orders take no files.
- Limits (server-enforced, `netlify/lib/attachments-core.js` `LIMITS`):
  10 MB per file, 5 files per errand, 25 MB per errand.
- Storage: **Netlify Blobs** (store `attachments` on the `campuskuyog-push`
  site, included in the free plan). The Firebase project stays on Spark, so
  there is no Cloud Storage bucket, and file contents never go into
  Firestore. Nothing is served from a public URL.
- Access: every call to `/.netlify/functions/attachments` carries the
  user's Firebase ID token; the uid comes from the verified token and the
  role is read from Firestore each time. Only the requester uploads or
  removes (until the runner starts); the requester, the runner while the
  errand is running, and USG/OSA admins download.
- Upload: the app sends the file in 2 MB parts with its SHA-256. On
  `finish` the server reads every part back and checks the size, the hash
  and the real contents (PDF/PNG/JPEG signatures, Word ZIP/OLE structure,
  no macros) before writing `errands/{id}/attachments/{attId}` and the
  errand's `attachmentCount`. Unfinished uploads live only in the
  backend-only `attachmentUploads` collection; they are removed on failure
  and swept after an hour by the scheduled `expire-errands` function.
- Download: the app checks the size and SHA-256 of what it received, then
  saves the original file under its own name: a browser download on the
  web, the Downloads folder on Android (system "Save to" dialog on Android 9
  and older and on iOS). There is no in-app Word or PDF preview; images
  show a thumbnail before upload.
- Firestore rules: attachment records are readable by the requester, the
  errand's runner and admins, and writable by no client.

## Deploying the backend

```bash
firebase deploy --only firestore:rules
firebase deploy --only functions
```

## Phone push notifications (Netlify)

The project stays on the free Spark plan, so pushes are sent by a Netlify
Function (`netlify/functions/send-push.mjs`) instead of Cloud Functions.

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

## Web app hosting and security headers

The web build is hosted free on Netlify at
`https://campuskuyog-app.netlify.app` (site `campuskuyog-app`, separate from
the functions site):

```bash
flutter build web --release --no-web-resources-cdn
netlify deploy --prod --no-build --dir build/web --site campuskuyog-app
```

- `web/_headers` (copied into `build/web` by the build) sets the
  Content-Security-Policy, X-Frame-Options, nosniff, Referrer-Policy and
  Permissions-Policy (camera allowed for QR scanning only). The policy lists
  only the services the app uses. The `sha256-…` values allow exactly the
  small fixed inline script and styles Flutter and Firebase add at start-up;
  after upgrading Flutter or Firebase, load the app, check the browser
  console for "Content Security Policy" errors and add any new hash.
- `web/flutter-fixes.css` repeats the small style rules Flutter adds inline
  (for example hiding the browser's own placeholder under Flutter's hint
  text). If a browser refuses the inline copy, this file still applies, so
  hints never show twice.
- `--no-web-resources-cdn` serves the graphics engine from the site itself
  instead of Google's CDN.
- The site's Netlify login protection must be **off** so anyone can open it.
- The functions only answer browsers on this address and on localhost
  (`netlify/lib/cors.js`). If the web app moves, add the new address there
  and redeploy the functions. The Android app is not affected.

## Request limits

The functions limit how often one signed-in user may call them
(`netlify/lib/rate-limit.js`, counters in Netlify Blobs store `ratelimit`):
attachments 120 a minute and 1,200 an hour, push 30 a minute and 300 an
hour, admin email linking 20 a minute. Over the limit the answer is
`429 Too many requests`. The scheduled `expire-errands` job deletes old
counters.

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

**Automatic weekly backup.** A Windows scheduled task, "CampusKuyog weekly
backup", runs `tool/scheduled_backup.cmd` every Sunday at 8 PM (or at the next
start if the PC was off) and logs to `backups/backup-log.txt`. To set it up on
another PC (PowerShell):

```powershell
$a = New-ScheduledTaskAction -Execute cmd.exe -Argument '/c "<project>\tool\scheduled_backup.cmd"'
$t = New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At 8pm
Register-ScheduledTask -TaskName 'CampusKuyog weekly backup' -Action $a -Trigger $t `
  -Settings (New-ScheduledTaskSettingsSet -StartWhenAvailable)
```

**Restore test without touching live data.** Restores a backup into the free
Firestore emulator (Java 21 or newer; Android Studio's bundled Java works) and
checks every document came back identical:

```bash
firebase emulators:exec --only firestore --project demo-campuskuyog \
  "python tool/restore_test.py backups/<file>.json"
```
