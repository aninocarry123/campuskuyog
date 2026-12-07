# CampusKuyog: Mobile Functional Test Record (IT314 section 3.6)

Fill in the **Actual** and **Status** columns while testing on a real Android
phone. Status is **Pass** or **Fail**. Write what really happened in Actual,
including the exact message shown. Do not mark a test Pass unless you saw it
work.

## Build and test device

| Item | Value |
|---|---|
| App | CampusKuyog (Flutter) |
| Build file | `app-release.apk` (from `build/app/outputs/flutter-apk/`) |
| Version | 1.0.0 (build 1) |
| Build date | 7 December 2026, 14:26 (release, 75.8 MB; email-only login, admin invitations) |
| Backend | Firebase project `activity-57280` (Spark), Netlify functions `campuskuyog-push` |
| Test device 1 (requester) | realme RMX2001 (realme 6), Android 11 (API 30), 8 GB RAM. APK installed by USB 6 Dec 2026 20:22; app opened to the welcome screen |
| Test device 2 (runner) | Second phone, or the web app at `https://campuskuyog-app.netlify.app`: ____________ |
| Admin access | Web app (USG / OSA administrator access) |
| Network | Wi-Fi / mobile data: ____________ |
| Tester | ____________ |
| Test date | ____________ |

Find the phone details in **Settings > About phone**.

## Before you start

1. Install the APK. Allow "install unknown apps" for your file manager if asked.
2. Have two student accounts ready: a **requester** (phone 1) and a **runner**
   (phone 2 or the web app). New accounts must be approved by an admin first.
3. Have a small Word file (.docx), a PDF and a photo on phone 1.
4. Requester needs some points for the points-payment test.

## Test cases

| Test Case ID | Feature | Scenario | Expected | Actual | Status |
|---|---|---|---|---|---|
| MT-01 | Install and launch | Install the APK and open the app | App opens on the welcome screen with "Log in" and "Create student account" | | |
| MT-02 | Registration | Register with valid name, Student ID, email and a password like `Campus2026` | Account created; screen says it is waiting for USG / OSA verification | | |
| MT-03 | Registration (invalid) | Register with password `abc` | Refused: "At least 8 characters" | | |
| MT-04 | Registration (invalid) | Register with password `abcdefgh` (no number) | Refused: "Use letters and numbers" | | |
| MT-05 | Registration (invalid) | Register with email `juan@` | Refused: "Enter a valid email address" | | |
| MT-06 | Registration (invalid) | Register again with an email that already has an account | Refused: "An account with this email already exists…" | | |
| MT-07 | Admin approval | Admin approves the new student (web app) | Student can now use the app; ID shows "ID Verified" | | |
| MT-08 | Login | Log in with correct email and password | Opens the student dashboard | | |
| MT-09 | Login (invalid) | Log in with a wrong password | Refused: "Incorrect ID/email or password." | | |
| MT-10 | Login (invalid) | Type a Student ID instead of an email | Refused: "Enter a valid email address". The login screen has no "Registered with only a Student ID?" link | | |
| MT-11 | Forgot password | Request a reset link for your email, open the link in the email, set a new password | Email arrives (check Spam); the link opens the CampusKuyog "Choose a new password" page in the browser; "Password updated"; new password works in the app, old one does not | | |
| MT-12 | Post errand | Post a canteen errand with title, pickup, drop-off, item cost, default reward | Confirm dialog shows the amount and "₱5 reward"; errand saved as waiting for approval | | |
| MT-13 | Post errand (invalid) | Title with only 2 letters | Refused: "Give a short, clear title" | | |
| MT-14 | Post errand (invalid) | Reward below ₱5 or above ₱500 | Refused (minimum ₱5, maximum ₱500) | | |
| MT-15 | Errand approval | Admin approves the errand (web app) | Errand appears in the runner feed | | |
| MT-16 | Accept errand | Runner taps Accept errand | Errand shows as accepted within a few seconds for both users | | |
| MT-17 | Accept (exception) | Runner who already has a running errand tries to accept another | Refused: "Finish or cancel E… before accepting another." | | |
| MT-17b | Accept (exception) | Two runners tap Accept on the same errand at the same time | Only one gets it; the other sees "This errand was already taken by another runner." | | |
| MT-18 | Chat | Requester and runner send messages to each other | Messages appear on both sides; notification for the first message | | |
| MT-19 | Chat (invalid) | Try to send an empty message | Nothing is sent | | |
| MT-20 | Attachments | Post a Printing errand and attach a .docx, a PDF and a photo | All three upload; errand shows 3 attachments | | |
| MT-21 | Attachments (invalid) | Attach a file larger than 10 MB | Refused: "Files can be up to 10 MB each." | | |
| MT-22 | Attachments (invalid) | Attach an unsupported file (for example .zip or .mp4) | Refused: "Only Word (.doc, .docx), PDF, JPG and PNG files can be attached." | | |
| MT-23 | Attachments | Runner downloads the Word file and opens it | File saves to the phone and opens with the same content | | |
| MT-24 | Hand-off by QR | Requester shows the QR code; runner scans it with the phone camera | Camera opens (back camera); "QR code verified"; errand completed | | |
| MT-25 | Hand-off by PIN | Runner types the requester's 6-digit PIN | "PIN verified"; errand completed | | |
| MT-26 | Hand-off (invalid) | Runner types a wrong PIN | Refused: "Invalid, expired or already used code. 4 attempts left." | | |
| MT-27 | Hand-off (exception) | Deny camera permission when scanning | "Camera access is blocked" with a Try again button; PIN entry still available | | |
| MT-28 | Payment (cash) | Requester confirms payment in cash after hand-off | "Confirm payment?" shows the total; payment recorded; runner notified | | |
| MT-29 | Payment (points) | Requester pays with points | Points deducted from requester; runner gets points / service hours | | |
| MT-30 | Payment (invalid) | Pay with points when the balance is too low | Refused: "Not enough points." | | |
| MT-31 | Rating | Requester rates the runner 1–5 stars with feedback, taps Submit rating | Rating saved; cannot rate the same errand twice | | |
| MT-32 | Report | Report a problem with a reason and details | Report sent to USG / OSA | | |
| MT-33 | Report (invalid) | Report with details shorter than 10 characters | Refused: "Please describe what happened (10+ characters)." | | |
| MT-34 | Cancel errand | Requester cancels an errand nobody accepted yet | Errand marked cancelled; history kept | | |
| MT-35 | Cancel (exception) | Runner asks to cancel after buying items; requester agrees | Errand cancelled; expense sent to USG / OSA for settlement | | |
| MT-36 | Notifications | Close the app; the other user sends a message | Phone shows a push notification | | |
| MT-37 | Offline (exception) | Turn on airplane mode and try to post or accept | Clear message such as "You appear to be offline. Check your connection."; nothing half-saved | | |
| MT-38 | Profile | Change profile photo | New photo shows on the profile | | |
| MT-39 | Logout | Log out, then reopen the app | Returns to the welcome screen; data not visible without login | | |
| MT-40 | Admin report | Admin downloads the CSV report (web app) | A .csv file downloads with all errands | | |

## Summary

| Total test cases | Pass | Fail | Not run |
|---|---|---|---|
| 41 | | | |

Notes / problems found:

____________________________________________________________

____________________________________________________________
