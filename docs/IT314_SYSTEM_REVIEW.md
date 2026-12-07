# CampusKuyog: IT314 System Review and Test Report

Date: 6 December 2026. Branch: `feature/approval-and-security`.

Labels used: **IMPLEMENTED** (code written), **TESTED: PASS** (run and passed),
**TESTED: FAIL** (run and failed), **NOT TESTED** (not run; reason given).

## 1. Test environment (actual)

| Item | Value |
|---|---|
| Test machine | HP 15 Notebook PC, Intel Core i7-5500U (2 cores / 4 threads, 2.4 GHz), 7.9 GB RAM, Intel HD 5500 + NVIDIA 820M, Kingston SA400 480 GB SSD |
| OS | Windows 10 Pro 10.0.19045 |
| Flutter / Dart | Flutter 3.47.5 stable, Dart 3.13.4 |
| App version | 1.0.0+1 |
| Web build under test | `flutter build web --release` (6 Dec 2026), served from `build/web` at `http://127.0.0.1:8765` |
| Browser | Google Chrome 158.0.8127.108, driven headless over the DevTools protocol |
| Android build | `build/app/outputs/flutter-apk/app-release.apk` (75.5 MB, rebuilt 7 Dec 2026 14:26 with all changes, including email-only login); minSdk 24 (Android 7.0), target/compile SDK 36 |
| Backend | Firebase project `activity-57280` (Spark plan: Auth + Firestore), Netlify site `campuskuyog-push` (Free plan: Functions + Blobs) |
| Tooling | Node 22.21.1, Python 3.13.3, firebase-tools 15.37.0, netlify-cli 27.20.1, OWASP ZAP 2.17.1 (Java 17) |

All live tests ran against the **real** Firebase project and Netlify functions
with throwaway `@example.com` accounts. Every script deletes its own test data
and reports "Left over: nothing". No real user accounts or records were changed.

## 2. Findings (prioritised) and root causes

| # | Priority | Finding | Root cause | Status |
|---|---|---|---|---|
| F1 | High (security) | Public Netlify site and functions lacked CSP, anti-clickjacking and nosniff headers (ZAP passive alerts 10038, 10020, 10021) | No `[[headers]]` block in `netlify.toml`; function responses set only CORS / cache headers | IMPLEMENTED and deployed 6 Dec 2026; live headers checked; ZAP re-scan: TESTED: PASS (alerts gone) |
| F2 | Medium (security) | Chat messages accepted any extra fields and empty text | Message create rule checked sender and length but not the field list | IMPLEMENTED and deployed; rules tests PASS (348/348) |
| F3 | Low (UX) | Browser tab, PWA install name and description read "my_app" / "A new Flutter project." | Flutter template defaults never replaced in `web/index.html` and `web/manifest.json` | IMPLEMENTED; checked in the release build (`<title>CampusKuyog`) |
| F5 | High (security) | No limit on how fast one user could call the backend functions (spam uploads, push floods, using up the free quota) | Functions checked who the user was but not how often they called | IMPLEMENTED and deployed: per-user limits in Netlify Blobs. TESTED: PASS (see TC-31) |
| F6 | Medium (security) | Password rule enforced only in the app; a script could create an account with a weak password | No Firebase Auth password policy configured | Server policy turned on (8+ characters, a number). TESTED: PASS (see TC-32) |
| F7 | Medium (security) | The web app had no public host with security headers, and the functions accepted browser calls from any website (ZAP 10098) | Web build only ran on a local test server; functions sent `Access-Control-Allow-Origin: *` | IMPLEMENTED and deployed: web app at `https://campuskuyog-app.netlify.app` with CSP and other headers; functions allow only that address and localhost. TESTED: PASS (TC-34, TC-35) |
| F4 | Low (test quality) | Five live checks still expected old behaviour (plain accept without the runner lock; cancellation after purchase sent to USG/OSA; Student ID login) | The app changed on purpose (commits 5db7128, 3c53a91); the scripts were not updated | Scripts updated to the current rules; TESTED: PASS |

Earlier in this session (already deployed and tested live): ₱5 default reward,
faster accept with a 20 s timeout, the Word/PDF/image attachment system, and
the QR / PIN hand-off fix (success dialog not shown in the release web build
because of an uninitialised variable, plus the back camera on phones).

## 3. Files modified in this review

- `netlify/netlify.toml`: security headers for the static page
- `netlify/lib/rate-limit.js` (new), `netlify/test/rate-limit.test.js` (new): per-user request limits
- `netlify/functions/send-push.mjs`, `link-email.mjs` (later removed, see TC-40) (converted from `.js` to modern functions so the counters read back exactly), `attachments.mjs`, `expire-errands.js` (sweeps old counters); `lib/*-core.js`: limit check after sign-in
- `lib/utils/ui.dart`, `test/security_test.dart`: message for the server password-policy error
- Same functions: `X-Content-Type-Options`, `X-Frame-Options`, `Content-Security-Policy`, `Referrer-Policy` on every response
- `firestore.rules`: stricter chat message create rule
- `tool/rules_test.py`: four new chat rule cases
- `web/index.html`, `web/manifest.json`: CampusKuyog name and description; Flutter template comments removed
- `web/_headers` (new): security headers for the hosted web app
- `netlify/lib/cors.js` (new), `netlify/test/cors.test.js` (new): browser access only from the app address and localhost
- `README.md`: web hosting, security headers, request limits
- `docs/IT314_MOBILE_TEST_CHECKLIST.md` (new): phone test record for section 3.6

## 4. Functional improvements

What changed for users and admins (all tested; see section 5):

| Area | Improvement | Status |
|---|---|---|
| Post errand | Default suggested reward is ₱5; ₱5 is also the minimum, enforced by the database rules | IMPLEMENTED, TESTED: PASS |
| Accept errand | Accept saved in about 1.5 s; if the connection is too slow the app stops waiting after 20 s and checks whether the accept went through instead of hanging | IMPLEMENTED, TESTED: PASS |
| Attachments | Requesters attach Word, PDF and image files (up to 5 files, 10 MB each, 25 MB total) to printing and document errands; only the requester, the assigned runner and admins can download them; fake or macro-containing files are refused | IMPLEMENTED, TESTED: PASS |
| Hand-off | QR scan uses the back camera; success is shown as "QR code verified" / "PIN verified" with the completion time; the confirmation no longer disappears in the release web build | IMPLEMENTED, TESTED: PASS (web, simulated camera) |
| Chat | Empty messages and hidden extra data are refused by the server | IMPLEMENTED, TESTED: PASS (rules) |
| Accounts | Weak passwords are refused by the server, not only by the app | IMPLEMENTED, TESTED: PASS |
| Reliability | One user can no longer flood uploads or notifications; others are unaffected | IMPLEMENTED, TESTED: PASS |
| Web | Browser tab and install name show "CampusKuyog"; app hosted at `https://campuskuyog-app.netlify.app` with security headers | IMPLEMENTED, TESTED: PASS |

## 5. Functional test records

Build: web release of 6 Dec 2026 on the test machine above, Chrome 158 headless, live backend.

| ID | Feature | Scenario | Expected | Actual | Status |
|---|---|---|---|---|---|
| TC-01 | Registration | Register a valid new student | Account and pending profile created | Created; verification screen shown | PASS |
| TC-02 | Registration | Duplicate email / Student ID / weak password / bad email | Refused with a clear message | Each refused with its message | PASS |
| TC-03 | Login | Correct email and password | Signed in to the student home | Signed in | PASS |
| TC-04 | Login | Wrong password, unknown email, disabled account | Refused; disabled says "Contact USG/OSA" | As expected | PASS |
| TC-05 | Login | Student ID typed in the email field | Refused ("Enter a valid email address") | Refused | PASS |
| TC-06 | Legacy accounts | Older Student ID account adds an email | Same UID gets the email; old login stops working; data kept | As expected (16/16). **Feature later removed** (7 Dec 2026, see TC-40); no account still used a Student ID login | PASS (then removed) |
| TC-07 | Password reset | Request link, open the real Firebase link, set a new password | New password works, old fails, link single-use | New OK, old rejected, reuse rejected (INVALID_OOB_CODE) | PASS |
| TC-08 | Account flow summary | account_e2e (28 checks) | All pass | 28/28 | PASS |
| TC-09 | Post errand | Default reward | "Suggested ₱5", saved `serviceFee` = 5 | Shown; saved integer 5 | PASS |
| TC-10 | Post errand | Reward box pre-filled with 5 (read from the screen) | Value visible to the test | Flutter does not expose field values to the browser test; covered by the widget test and by the confirm dialog showing "+ ₱5 reward" | FAIL (test limitation, not an app fault) |
| TC-11 | Admin approval | New errand waits for approval, admin approves | Pending, then in the feed | As expected | PASS |
| TC-12 | Accept errand | Runner taps Accept | Saved in Firestore and shown quickly | Saved in 1.48 s, shown in 1.80 s | PASS |
| TC-13 | One errand at a time | Accept without the runner lock / with the lock | Without: refused; with: allowed | 403 / 200 | PASS |
| TC-14 | Attachments | Upload Word, PDF and image; runner downloads; same bytes; opens in Word | Uploaded, identical download, opens | 41/41 checks | PASS |
| TC-15 | Attachments security | Outsider read, fake .docx, macro file, oversize, too many files | All refused | All refused | PASS |
| TC-16 | Hand-off by PIN | Wrong PIN, correct PIN, replay, expired PIN | Wrong: attempts left; correct: "PIN verified" and handed_off; replay and expired refused | As expected | PASS |
| TC-17 | Hand-off by QR | Runner camera (simulated) reads the requester QR | "QR code verified", status handed_off | As expected | PASS |
| TC-18 | Hand-off security | Unassigned runner records an attempt | Refused | Refused | PASS |
| TC-19 | Cancellation | Runner releases an overdue errand; requester cancels overdue; grace period | Allowed / refused per the rules | 28/28 checks (exit_live) | PASS |
| TC-20 | Cancellation after purchase | Agreement cancels at once, expense marked for USG/OSA settlement | `status` cancelled, `settlementStatus` pending, runner and cost kept | As expected | PASS |
| TC-21 | USG/OSA disputes | Escalation, admin decision with audit log, students cannot fake decisions | As rules state | 23/23 checks (cancel_live) | PASS |
| TC-22 | Stuck runner | Cancellation with expense; runner freed; can accept another | As expected | 23/23 checks | PASS |
| TC-23 | Admin reports | Download CSV of all errands | Real .csv, every errand and column, no PINs, logged | 11/11 (31 rows, 56 columns) | PASS |
| TC-24 | Payments / points / hours | Transaction must match errand and balance | Enforced by rules | Rules tests PASS; no browser test | PASS (rules) / UI NOT TESTED |
| TC-25 | Ratings | One rating per party after completion; totals change only with a rating | Enforced by rules | Rules tests PASS; no browser test | PASS (rules) / UI NOT TESTED |
| TC-26 | Chat | Only participants; no fake sender, empty, oversized or extra fields | Refused | Rules tests PASS; no browser test | PASS (rules) / UI NOT TESTED |
| TC-27 | Security rules suite | 348 allow/deny cases against the real rules engine | All as expected | 348/348; 354/354 after the admin invitation rules; 358/358 after the chat fixes (7 Dec 2026) | PASS |
| TC-28 | Flutter unit and widget tests | `flutter test` | All pass | 299/299; 297/297 after the old-login tests were replaced; 306/306 with the admin invitation tests; 314/314 after the chat fixes; 318/318 with the failed sign-in tests (7 Dec 2026) | PASS |
| TC-29 | Backend unit tests | `npm test` in `netlify/` | All pass | 67/67 (0 fail); 59/59 after the `link-email` function and its 8 tests were removed (TC-40); 83/83 with the admin function's 24 tests; 86/86 with the failed sign-in tests | PASS |
| TC-30 | Static analysis | `flutter analyze` | No issues | No issues found | PASS |
| TC-31 | Rate limiting | One user sends 33 push requests in one minute, one after another | First 30 handled, the rest refused with "Too many requests" | 30 handled, 3 refused (429); another user and signed-out requests unaffected | PASS |
| TC-31b | Rate limiting | One user sends 40 push requests at the same instant | No more than about 30 through | 32 through, 8 refused (a few extra when requests race to create the counter) | PASS (approximate) |
| TC-32 | Password policy (server) | Sign up through the Firebase API with `abc1`, `abcdefgh`, `Abcdefg1` | First two refused, third accepted | Refused (too short), refused (no number), accepted; test account deleted | PASS |
| TC-33 | Regression after limits | Attachment and hand-off suites against the deployed functions | All pass | 41/41 and 14/14 | PASS |
| TC-34 | Hosted web app | Account (28 checks), attachments (41), hand-off by PIN and QR (14), accept (2) on `https://campuskuyog-app.netlify.app` with the security headers on | All pass; app works under the Content-Security-Policy | 28/28, 41/41, 14/14, 2/2; no CSP violation from the app (only Netlify's own badge script, which the policy blocks) | PASS |
| TC-35 | CORS restriction | Preflight from the app address and from another website | App address allowed; other website gets no `Access-Control-Allow-Origin` | As expected | PASS |
| TC-36 | Security headers before hosting | All 8 browser suites on a local copy with the same headers | All pass, no CSP violation | Found one real problem: QR reader download from `fastly.jsdelivr.net` blocked (QR scan failed). Added to the policy; hand-off then 14/14 with 0 violations | PASS after fix |
| TC-37 | ID verification photo (hosted web) | New student taps Verify, chooses an ID photo, submits | Photo saved for USG/OSA review; status pending; no error | First reported by the user as "Something went wrong": the security policy blocked the photo picker's `blob:` read (also affected receipt and profile photos). Fixed (`blob:` and `data:` allowed in connect-src). Re-test: 6/6, photo saved (41,040 chars), status pending, screen shows "Under review", 0 policy violations; ZAP unchanged (0 High, 0 Medium) | PASS after fix |
| TC-38 | Hint text in boxes (hosted web) | Open "Ask to cancel" and the chat box; look at the grey hint text | One clear hint per box | First reported by the user: hints showed twice and looked blurry. Cause: Flutter adds an inline style that hides the browser's own placeholder; the security policy refused it in the user's Chrome, so the browser's placeholder showed under Flutter's hint. Fixed: the same rules now load from `web/flutter-fixes.css` (a normal file, always allowed), and the hint grey was darkened (about 4.5:1 contrast) to read more clearly. Re-test: reproduced with the inline styles blocked, then fixed (placeholder hidden, one hint); live site checked the same way; account 28/28, handoff 14/14 and ID photo 6/6 re-run on the live site, 0 policy errors from the app | PASS (web) |
| TC-39 | Backup and restore (security items 16-17) | `python tool/firestore_backup.py backup`, then `verify`, then `restore` without `--yes` | Every collection saved to a private local file; restore lists what it would write | 789 documents saved (6 Dec 2026, 20:18; 15 collections incl. errands 112, students 22, chats 88); verify read it back; restore dry run listed the same documents. A real restore was **not** run, to avoid writing to the live database | PASS (backup); restore dry run only |
| TC-40 | Old login removed (7 Dec 2026) | Login screen; type a Student ID at login and at Forgot password | Only email + password, Show/Hide, Forgot password, Log in, Create account; Student ID refused | No "Registered with only a Student ID?" link or "Add your email" screen; route, service code, admin "Add login email" action and the `link-email` server function deleted. Firebase had 0 accounts still using a Student ID login before removal. Student ID refused at login and reset ("Enter a valid email address") | PASS (local build, then live site) |
| TC-41 | Registration (all fields) | Valid student; duplicate Student ID; duplicate email; invalid ID, email, weak password, mismatch; offline; unfinished registration | Account + profile + ID reservation; every invalid case refused with nothing half-saved | All as expected (account suite) | PASS (local build, then live site) |
| TC-42 | CampusKuyog reset page | Real Firebase reset code opened as `<web app>/?mode=resetPassword&oobCode=…` (pasted link, or the email link once the action URL is changed) | Page checks the link, asks new password twice, refuses weak/mismatched, saves through Firebase | "Choose a new password" for the right email; weak and mismatch refused; "Password updated" only after save; new password works, old fails; app login with new password | PASS (local build, then live site) |
| TC-43 | Reset link errors | Invalid code; used code opened again; used code sent to Firebase | Clear error, no password form, button to request a new link | All refused (INVALID_OOB_CODE) | PASS (local build, then live site) |
| TC-44 | Confirm-email and change-email links | Real VERIFY_EMAIL and VERIFY_AND_CHANGE_EMAIL codes opened in the web app; invalid code | Firebase marks the email confirmed / switches the login email (same UID); invalid shows an error | Confirmed; login email switched, new email logs in, old does not; invalid shows "This link did not work" | PASS (local build, then live site) |
| TC-45 | Admin access | Admin login; student at admin login; admin at student login; student writes `admins/{own uid}`, reads admin log and admin records | Only accounts in `admins` reach the admin dashboard; students refused by the database rules (403), whatever the email domain | All as expected (HTTP 403 for the three student requests) | PASS (local build, then live site) |
| TC-46 | Session | Log in, reload the page; log out, reload | Still signed in after reload; after logout the welcome screen stays | As expected | PASS (local build, then live site) |
| TC-47 | Account suites after the change | account_e2e, auth2_e2e on the new build | All pass | 34/34 and 17/17 | PASS (local build, then live site) |
| TC-48 | Real reset email delivered to an inbox | Request a reset for a real address, open the email | Email arrives; its link opens the CampusKuyog page | Not run by the tester tool (it cannot read an inbox). To be done by the student after the action URL is changed | NOT TESTED |
| TC-49 | Reset link as emailed today | Real reset code with CampusKuyog as continue address; open the link, save a new password on Firebase's page, tap Continue | Password saved; Continue returns to CampusKuyog; new password logs in, old fails | 8/8 on the live site. Pointing the email link straight at the CampusKuyog page was refused by Firebase's API (`EMAIL_TEMPLATE_UPDATE_NOT_ALLOWED`); the app's address was added to Firebase's authorized domains | PASS |
| TC-50 | Super Admin setup (7 Dec 2026) | No login / wrong secret / server secret / second attempt; test account made the old way opens System Settings → "First-time Super Admin setup" | Only a signed-in non-student with the server secret, only once; role set by the server (custom claim + `admins` record) | 401 without login; "Wrong setup secret"; 200 and role `super_admin` in the login token; second try 409; in the app "Admin Management" appears only after setup | PASS (live) |
| TC-51 | Invitation and code (spec items 1-3) | Super Admin invites an email in Admin Management, copies the code, closes the dialog | Server makes a random `CK-XXXX-XXXX-XXXX` code, stores only its hash, 24 h expiry; code shown once with Copy | Code in the right form, different for each invitation; Firestore holds only the hash; expiry exactly 24 h; Copy put the code on the clipboard; after Done the code is not shown again; listed as pending; second pending invite for the same email refused | PASS (live, API + browser) |
| TC-52 | Admin sign-up with the code (items 4, 5, 7) | Invited person signs up (name, email, password twice, code); same code again; random code; right code with another email | Account made once with the invitation's role; every other case refused | Signed up in the app and landed on the admin dashboard; role `admin` even though the request also sent `super_admin`; invitation marked used; reuse "already used" (in the app and the API); invalid "Invalid access code."; other email refused | PASS (live) |
| TC-53 | Expired and revoked codes (items 6, 8) | Code whose expiry was moved into the past; code revoked by the Super Admin; revoke a used invitation | Refused with a clear reason | "has expired" (410); "was revoked by the Super Admin" (409); used invitation cannot be revoked; list shows used / revoked / expired | PASS (live) |
| TC-54 | Who can manage admins (items 9-11) | Calls with no login and a forged token; a student; a regular Admin (invite, list, revoke, change status, setup); direct Firestore writes to `admins`, `adminInvitations`, `adminCodes` | Only the Super Admin; nobody can set a role from the app | No login / forged token 401; student and Admin 403 for every action; Admin cannot promote itself (setup 409, Firestore 403); Admin and student cannot read or write invitations (403); old `adminCodes` route closed (403); Admin does not see "Admin Management" | PASS (live) |
| TC-55 | Deactivate / activate | Super Admin deactivates a test admin, then activates it; tries to deactivate itself | Deactivated admin cannot log in and loses database access at once; self-deactivation refused | Login refused (USER_DISABLED); old session token refused by the rules (403); record moved to `inactiveAdmins`; activate restores login; self refused; all actions in the Activity Log | PASS (live, API) |
| TC-56 | Regression (items 12-13) | Account suite (registration, login, reset), errand posting, hand-off by PIN and QR, on the live site after the deploy | All pass | 34/34; posting 8/9 (the one miss reads the reward box from the page, which Flutter web leaves empty off-screen; the saved errand had the default ₱5); hand-off 14/14 | PASS |
| TC-57 | Chat fixes (7 Dec 2026; spec items 1-10) | Requester and runner in two browsers on the new build against the live database; an outsider with another errand | Messages show at once, arrive live, keep their order and sides, stay after reopening, never mix between chats; outsiders refused | 24/24: sent message shows at once and the box clears; runner and requester receive live; Enter sends on a computer; 5 messages in order for both users; own bubbles green on the right and the other's white on the left (checked on screenshot pixels); "Seen" after reading; saved once each with the right sender and the server's time; still there after reload; last message in the inbox list; switching chats shows only that chat's messages; outsider read, open, send and send-as-someone-else all 403, and their inbox lists only their own chat. Account 34/34 and hand-off 14/14 on the same build. Web deploy refused by Netlify (account out of credits), so the test ran on a local copy of the new build | PASS (new build, live database) |
| TC-58 | Chat unit tests | Double tap, blank message, Enter / Shift+Enter, Sent then Seen, server time beats a wrong phone clock, unread clears when the sender's clock runs ahead, switching chats | All as expected | 8 new widget tests; whole suite 314/314; rules 358/358 (4 new chat cases: server time, made-up time refused, outsider cannot send, no editing) | PASS |
| TC-59 | Failed sign-in record (security items 11-12) | Wrong password at the student and admin login | Attempt saved for the account owner (Security & privacy) and USG/OSA (Activity Log, "Failed sign-ins" filter); warning for 5+ failures on one account in 24 h or failures on 3+ accounts from one network; no password sent or stored; same reply whether or not the email has an account | Server: 3 new tests (saved without the password, masked email for unknown accounts, bad input cleaned, limits per address and per account). App: 4 new tests (only real login failures reported, no login token or password sent, a failed report never blocks login). **Live: NOT TESTED**, because the server function cannot be deployed while the Netlify account is out of credits | PASS (unit) / live NOT TESTED |
| TC-60 | Package updates (security item 14) | `flutter pub outdated`, `npm outdated`, `npm audit` | No known vulnerabilities; safe updates applied | `npm audit`: 0 vulnerabilities. 18 Flutter packages updated within their major version (for example file_picker 13.4.1 → 13.5.0); analyze clean, 318/318 tests, web release build OK. Not applied: major versions (flutter_local_notifications 23, cupertino_icons 2, firebase-admin 14, @netlify/blobs 11), which need code changes and device testing | PASS |

## 6. Software environment results

| Platform | Result |
|---|---|
| Web (Chrome 158, Windows 10) | TESTED: PASS (all suites above), on the local build and on the hosted site |
| Android | APK builds (release, minSdk 24). Install and on-device use: **NOT TESTED** (no emulator runs on this PC). A ready-to-fill device test record is in `docs/IT314_MOBILE_TEST_CHECKLIST.md` (41 cases) |
| iOS | **NOT TESTED**: no Mac or iOS device. Project targets iOS 15.0 but no build was made |
| Other browsers (Firefox, Edge, Safari) | NOT TESTED |

## 7. Hardware results

- Low-spec laptop above (dual-core i7-5500U, 8 GB RAM): web release build runs; accept 1.5 to 1.8 s; full release web compile 427 s. TESTED: PASS.
- Phone hardware (camera QR scan, file picker, Downloads folder, push notifications): NOT TESTED on a device. The QR path was tested with Chrome's simulated camera only.

## 8. Security: OWASP ZAP passive scan

A real passive scan was run with OWASP ZAP 2.17.1 (spider + passive rules
only, no active attacks) on 6 Dec 2026 against the live
`https://campuskuyog-push.netlify.app` and the local web build. No score is
claimed. Alerts **before** the fixes:

| Target | Alert | Risk | Action |
|---|---|---|---|
| Netlify site | CSP header not set (10038) | Medium | Fixed (F1); gone in the re-scan |
| Netlify site | Missing anti-clickjacking header (10020) | Medium | Fixed (F1); gone in the re-scan |
| Netlify site | X-Content-Type-Options missing (10021) | Low | Fixed (F1); gone in the re-scan |
| Netlify functions | Cross-domain misconfiguration, `Access-Control-Allow-Origin: *` (10098) | Medium | At first kept (token-based API, no cookies). Fixed later (F7): functions now allow only the hosted app's address and localhost; gone in the final scan |
| Netlify site | Cache-control / retrieved from cache | Info | No action (public static page) |
| Local web build | CSP, anti-clickjacking, nosniff, Server version | Medium/Low | These come from Python's test web server. Fixed by hosting the app with security headers (F7); see the final scan below |

Re-scans after deploy (same plan, 6 Dec 2026):

- First re-scan: CSP, anti-clickjacking and nosniff alerts gone; one new Medium, "CSP: style-src unsafe-inline" (10055), because the first policy allowed inline styles the page does not use. Removed and redeployed.
- Final re-scan of the Netlify site: only the intended cross-domain item (10098, explained above) and two informational cache notes remain. No High or Low alerts.
- After deployment the attachment (41/41) and hand-off (14/14) live tests were run again: PASS.

Final scan after hosting the web app and restricting CORS (same passive
plan, 6 Dec 2026):

| Target | High | Medium | Low | Informational |
|---|---|---|---|---|
| Hosted app `https://campuskuyog-app.netlify.app` | 0 | 0 | 1 | 3 |
| Backend `https://campuskuyog-push.netlify.app` | 0 | 0 | 0 | 2 |

- Low: "Timestamp Disclosure - Unix" (10096, 5 instances in `main.dart.js`): large numbers in Flutter's compiled code that look like dates. False positive; no data is exposed.
- Informational: modern web application, cache-control notes, retrieved from cache.
- The cross-domain Medium (10098) is gone: functions now allow only the app's address and localhost.
- Against the IT314 scoring table (counting alert types per risk level): High 0, Medium 0, Low 1, Informational 3 for the app; 0/0/0/2 for the backend. If alerts are counted per instance instead, the app's Low has 5 instances. No score is claimed; the instructor's scan decides.

Other security checks: no service-account keys in the app or repo; passwords
only in Firebase Auth (8+ characters with letters and numbers in the app);
reset tokens never stored in Firestore; attachments private to the requester,
the assigned runner and admins.

## 9. Flutter Analyze results

Final run on 6 December 2026, after all changes in this review (Flutter 3.47.5, Dart 3.13.4, test machine in section 1):

| Check | Command | Result | Status |
|---|---|---|---|
| Static analysis, whole project | `flutter analyze` | No issues found (105 s); again on 7 Dec 2026 after the admin invitation work: no issues (130 s) | TESTED: PASS |
| Unit and widget tests | `flutter test` | 299/299 passed; 7 Dec 2026: 306/306, then 314/314 after the chat fixes; 318/318 with the failed sign-in tests | TESTED: PASS |
| Backend unit tests | `npm test` (in `netlify/`) | 67/67 passed; 7 Dec 2026: 83/83, then 86/86 | TESTED: PASS |
| Security rules | `python tool/rules_test.py` | 348/348 passed; 7 Dec 2026: 354/354, then 358/358 after the chat fixes | TESTED: PASS |
| Admin invitation system, live | `admin_api_e2e` and `admin_ui_e2e` against the deployed function, rules and web app | 53/53 and 12/12 (test accounts removed afterwards) | TESTED: PASS |

## 10. Remaining limitations

1. Android and iOS device behaviour not tested (camera, file picker, Downloads, push). Use `docs/IT314_MOBILE_TEST_CHECKLIST.md` on a real phone.
2. Chat, payment and rating screens are protected by tested rules but have no browser end-to-end test.
3. The server password policy requires 8+ characters and a number; "must contain a letter" is checked in the app only (Firebase can require a specific letter case, not "any letter"). Existing users are not forced to change passwords.
4. Errand numbers use a client-side counter: any signed-in user can advance it by one (cannot reuse or change existing errands).
5. Rate limits are per signed-in user: 120/min and 1,200/hour for attachments, 30/min and 300/hour for push; admin management 30/min, Super Admin setup 3/min, admin sign-up 5/min per IP address. During a same-instant flood a few extra requests can get through, because the Blobs library reports some write conflicts as success. If the counter store fails, requests are allowed (logged) so students are never locked out.
6. Email enumeration protection was already on in Firebase Auth (checked, not changed).
7. Netlify adds its "Built with Netlify" badge script to every page of the hosted app on the free plan. The Content-Security-Policy blocks its inline code (harmless console messages only); the badge could not be turned off through the API.
8. The security policy allows fixed hashes for Flutter's and Firebase's start-up code. After upgrading Flutter or Firebase, recheck the browser console and update `web/_headers` (see README).
9. ZAP active scan (attack mode) not run; only passive scans.
10. The first Super Admin is set up with a secret kept in the Netlify settings of `campuskuyog-push` (`ADMIN_BOOTSTRAP_SECRET`). Anyone who can read those settings could become Super Admin while none exists; after setup the secret no longer works and can be deleted.
11. Invitation codes are given to the new admin by the Super Admin (copy and send privately); the app does not email them.
12. The chat fixes are deployed to the database rules but not yet to the hosted web app: Netlify refused the deploy because the account is out of credits. Run `netlify deploy --prod --no-build --dir build/web --site campuskuyog-app` once credits are available.
13. Failed sign-ins are reported by the app, so a script could send false reports. They are limited per network (10 a minute) and per account (20 an hour), shown only as "attempts", and never lock an account. Firebase itself still slows down repeated wrong passwords. The server part goes live with the next Netlify deploy (see 12); until then failed logins are not recorded.
14. Major package upgrades (TC-60) were left for later because they need code changes and testing on a phone.
