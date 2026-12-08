import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import 'app_colors.dart';
import 'app_constants.dart';

void showMsg(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

/// User-facing message for an error. Never shows passwords, stack traces
/// or raw backend details; unknown errors get a generic message.
String errText(Object e) {
  if (e is FirebaseAuthException) {
    switch (e.code) {
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
      case 'INVALID_LOGIN_CREDENTIALS':
        return 'Incorrect ID/email or password.';
      case 'invalid-email':
      case 'missing-email':
        return 'Enter a valid email address.';
      case 'email-already-in-use':
        return 'An account with this email already exists. Log in, or use '
            '"Forgot password?".';
      case 'weak-password':
      case 'password-does-not-meet-requirements':
        return 'Password is too weak. Use 8+ characters with letters and numbers.';
      case 'requires-recent-login':
        return 'Please log out and log in again, then retry.';
      case 'too-many-requests':
        return 'Too many attempts. Wait a few minutes and try again.';
      case 'user-disabled':
        return 'This account has been disabled. Contact USG/OSA.';
      case 'network-request-failed':
        return 'You appear to be offline. Check your connection.';
      case 'expired-action-code':
        return 'This reset link has expired (links last 1 hour). Request a '
            'new one.';
      case 'invalid-action-code':
        return 'This reset link is not valid or was already used. Copy the '
            'whole link from the newest email, or request a new one.';
    }
    return 'Sign-in failed. Please try again.';
  }
  if (e is FirebaseException) {
    switch (e.code) {
      case 'permission-denied':
        return 'You are not allowed to do that. If you think this is a '
            'mistake, contact USG/OSA.';
      case 'unavailable':
      case 'deadline-exceeded':
        return 'You appear to be offline. Check your connection.';
      case 'not-found':
        return 'That record no longer exists.';
      case 'already-exists':
        return 'That record already exists.';
      case 'resource-exhausted':
        return 'The service is busy right now. Please try again later.';
    }
    return 'Something went wrong. Please try again.';
  }
  if (e is TimeoutException) {
    return 'The connection is too slow or offline. Check your connection '
        'and try again.';
  }
  // Our own validation messages (StateError / ArgumentError) are written
  // for users and shown as-is.
  if (e is StateError) return e.message;
  if (e is ArgumentError) return '${e.message}';
  return 'Something went wrong. Please try again.';
}

/// Shown under every new-password field.
const passwordRules =
    'Use at least 8 characters, with both letters and numbers.';

/// 8+ characters with at least one letter and one number (same policy as
/// registration).
String? strongPassword(String? v) {
  final p = v ?? '';
  if (p.length < 8) return 'At least 8 characters';
  if (!RegExp(r'[A-Za-z]').hasMatch(p) || !RegExp(r'\d').hasMatch(p)) {
    return 'Use letters and numbers';
  }
  return null;
}

String? requiredField(String? v) =>
    (v == null || v.trim().isEmpty) ? 'Required' : null;

String? emailField(String? v) {
  final t = (v ?? '').trim();
  if (t.isEmpty) return 'Required';
  if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t)) {
    return 'Enter a valid email address';
  }
  return null;
}

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

String fmtDate(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  return '${_months[d.month - 1]} ${d.day}';
}

String fmtTime(int ms) {
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
  final m = d.minute.toString().padLeft(2, '0');
  return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
}

String fmtDateTime(int ms) => '${fmtDate(ms)}, ${fmtTime(ms)}';

/// "just now", "4 min ago", "2 hr ago", "Nov 3"
String timeAgo(int ms) {
  final diff = DateTime.now().millisecondsSinceEpoch - ms;
  final min = diff ~/ 60000;
  if (min < 1) return 'just now';
  if (min < 60) return '$min min ago';
  final hr = min ~/ 60;
  if (hr < 24) return '$hr hr ago';
  return fmtDate(ms);
}

/// "Due in 12 min", "Due in 1 hr 5 min", "Overdue"
String dueLabel(int deadlineMs) {
  final left = deadlineMs - DateTime.now().millisecondsSinceEpoch;
  if (left <= 0) return 'Overdue';
  final min = (left / 60000).ceil();
  if (min < 60) return 'Due in $min min';
  final h = min ~/ 60;
  final m = min % 60;
  return m == 0 ? 'Due in $h hr' : 'Due in $h hr $m min';
}

String fmtHours(double h) => h.toStringAsFixed(h == h.roundToDouble() ? 0 : 2);

String limitLabel(int m) =>
    m < 60 ? '$m min' : (m == 60 ? '1 hour' : '${m ~/ 60} hours');

String urgencyLabel(String u) {
  switch (u) {
    case AppConstants.urgencyVery:
      return 'Very urgent';
    case AppConstants.urgencyNow:
      return 'Needed now';
    default:
      return 'Can wait';
  }
}

Color urgencyColor(String u) {
  switch (u) {
    case AppConstants.urgencyVery:
      return AppColors.danger;
    case AppConstants.urgencyNow:
      return AppColors.warning;
    default:
      return AppColors.textMuted;
  }
}

String statusLabel(String s) {
  switch (s) {
    case AppConstants.statusPendingReview:
      return 'Awaiting approval';
    case AppConstants.statusDeclined:
      return 'Declined';
    case AppConstants.statusRemoved:
      return 'Removed';
    case AppConstants.statusPosted:
      return 'Open';
    case AppConstants.statusAccepted:
      return 'Accepted';
    case AppConstants.statusInProgress:
      return 'In progress';
    case AppConstants.statusAwaiting:
      return 'Awaiting delivery';
    case AppConstants.statusHandedOff:
      return 'Completed';
    case AppConstants.statusPaid:
      return 'Paid';
    case AppConstants.statusHoursPending:
      return 'Hours pending';
    case AppConstants.statusApproved:
      return 'Hours approved';
    case AppConstants.statusRejected:
      return 'Hours rejected';
    case AppConstants.statusFulfilled:
      return 'Settled';
    case AppConstants.statusCancelled:
      return 'Cancelled';
    case AppConstants.statusDisputed:
      return 'Disputed';
    case AppConstants.statusExpired:
      return 'Expired';
  }
  return s;
}

String statusHelp(String s) {
  switch (s) {
    case AppConstants.statusPendingReview:
      return 'Submitted. USG/OSA will review it before runners can see it.';
    case AppConstants.statusDeclined:
      return 'USG/OSA declined this request. It was never shown to runners.';
    case AppConstants.statusRemoved:
      return 'USG/OSA removed this errand. It is no longer visible to runners.';
    case AppConstants.statusPosted:
      return 'Approved and open. Waiting for a runner to accept.';
    case AppConstants.statusAccepted:
      return 'A runner accepted and will start soon.';
    case AppConstants.statusInProgress:
      return 'The runner is working on the errand.';
    case AppConstants.statusAwaiting:
      return 'The runner is on the way. Show your QR code or PIN at hand-off.';
    case AppConstants.statusHandedOff:
      return 'Hand-off confirmed. Settle payment with the runner.';
    case AppConstants.statusPaid:
      return "Payment recorded. The points go to the runner's earned points.";
    case AppConstants.statusHoursPending:
      return 'Hours submitted. Waiting for USG/OSA admin approval.';
    case AppConstants.statusApproved:
      return 'Done. The admin approved the service hours.';
    case AppConstants.statusRejected:
      return 'The admin rejected the hours. Points were refunded.';
    case AppConstants.statusFulfilled:
      return 'Done. Paid in cash.';
    case AppConstants.statusCancelled:
      return 'This request was cancelled.';
    case AppConstants.statusDisputed:
      return 'A dispute was raised. USG/OSA will review it.';
    case AppConstants.statusExpired:
      return 'No runner accepted it before the deadline. Renew, repost or '
          'cancel it.';
  }
  return s;
}

Color statusColor(String s) {
  switch (s) {
    case AppConstants.statusApproved:
    case AppConstants.statusFulfilled:
    case AppConstants.statusPaid:
    case AppConstants.statusHandedOff:
      return AppColors.success;
    case AppConstants.statusRejected:
    case AppConstants.statusCancelled:
    case AppConstants.statusDisputed:
    case AppConstants.statusDeclined:
    case AppConstants.statusRemoved:
      return AppColors.danger;
    case AppConstants.statusPendingReview:
      return AppColors.warning;
    case AppConstants.statusExpired:
      return AppColors.textMuted;
    case AppConstants.statusPosted:
      return AppColors.primary;
    case AppConstants.statusInProgress:
    case AppConstants.statusAwaiting:
      return AppColors.info;
    default:
      return AppColors.warning;
  }
}

IconData categoryIcon(String c) {
  switch (c) {
    case AppConstants.catFood:
      return Icons.restaurant_rounded;
    case AppConstants.catPrint:
      return Icons.print_rounded;
    case AppConstants.catFetch:
      return Icons.shopping_bag_outlined;
    default:
      return Icons.upload_file_rounded;
  }
}

Color categoryColor(String c) {
  switch (c) {
    case AppConstants.catFood:
      return AppColors.catFood;
    case AppConstants.catPrint:
      return AppColors.catPrint;
    case AppConstants.catFetch:
      return AppColors.catFetch;
    default:
      return AppColors.catDocs;
  }
}

/// Short label used in chips and filters.
String categoryShort(String c) {
  switch (c) {
    case AppConstants.catFood:
      return 'Canteen';
    case AppConstants.catPrint:
      return 'Printing';
    case AppConstants.catFetch:
      return 'Fetching';
    default:
      return 'Drop-off';
  }
}

/// Long label used in forms.
String categoryLong(String c) {
  switch (c) {
    case AppConstants.catFood:
      return 'Canteen Order';
    case AppConstants.catPrint:
      return 'Printing / Photocopy Pickup';
    case AppConstants.catFetch:
      return 'Fetching';
    default:
      return 'Document Drop-off';
  }
}

String verificationLabel(String v) {
  switch (v) {
    case AppConstants.validationApproved:
      return 'ID Verified';
    case AppConstants.verifyPending:
      return 'Verification pending';
    case AppConstants.verifyRejected:
      return 'Verification rejected';
    default:
      return 'Not verified';
  }
}

Color verificationColor(String v) {
  switch (v) {
    case AppConstants.validationApproved:
      return AppColors.success;
    case AppConstants.verifyPending:
      return AppColors.warning;
    case AppConstants.verifyRejected:
      return AppColors.danger;
    default:
      return AppColors.textMuted;
  }
}

/// Runs [job] behind a "Please wait" dialog that blocks the screen, so the
/// action cannot be started twice, and never waits forever: after
/// [timeout] it stops waiting and says the connection is slow. Shows
/// [success] (if given) or the error. Returns true when the job finished.
Future<bool> runWithProgress(
  BuildContext context,
  Future<void> Function() job, {
  String? success,
  String label = 'Please wait…',
  Duration timeout = const Duration(seconds: 30),
}) async {
  final nav = Navigator.of(context, rootNavigator: true);
  final messenger = ScaffoldMessenger.maybeOf(context);
  var open = true;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (_) => PopScope(
        canPop: false,
        child: Center(
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 22),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.6),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    label,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ).whenComplete(() => open = false),
  );
  void close() {
    if (open) {
      open = false;
      nav.pop();
    }
  }

  void say(String m) => messenger
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m)));

  try {
    await job().timeout(timeout);
    close();
    if (success != null) say(success);
    return true;
  } catch (e) {
    close();
    say(errText(e));
    return false;
  }
}

Future<bool> confirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirm = 'Confirm',
  String cancel = 'Cancel',
  bool danger = false,
  Widget? body,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
      // A fixed width (440, less on narrow screens): AlertDialog measures
      // its content's natural width, which rows that size themselves to
      // the space they get (KeyValueRow) cannot report, and the dialog
      // then failed to draw (grey screen when accepting an errand).
      content: SizedBox(
        width: (MediaQuery.sizeOf(c).width - 128).clamp(200, 440).toDouble(),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message, style: const TextStyle(height: 1.4)),
              if (body != null) ...[const SizedBox(height: 14), body],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: Text(cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: danger ? AppColors.danger : AppColors.primary,
          ),
          onPressed: () => Navigator.pop(c, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Asks for a short text (reason, feedback). Returns null when cancelled.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  required String hint,
  String confirm = 'Submit',
  bool danger = false,
  String? message,
}) => showDialog<String>(
  context: context,
  builder: (_) => _PromptDialog(
    title: title,
    hint: hint,
    confirm: confirm,
    danger: danger,
    message: message,
  ),
);

/// Owns its text controller, so the controller is only disposed after the
/// dialog's closing animation (disposing it right after `showDialog`
/// returned broke that animation).
class _PromptDialog extends StatefulWidget {
  final String title;
  final String hint;
  final String confirm;
  final bool danger;
  final String? message;
  const _PromptDialog({
    required this.title,
    required this.hint,
    required this.confirm,
    required this.danger,
    this.message,
  });

  @override
  State<_PromptDialog> createState() => _PromptDialogState();
}

class _PromptDialogState extends State<_PromptDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    title: Text(
      widget.title,
      style: const TextStyle(fontWeight: FontWeight.w800),
    ),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.message != null) ...[
            Text(widget.message!, style: const TextStyle(height: 1.4)),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _ctrl,
            maxLines: 3,
            autofocus: true,
            decoration: InputDecoration(hintText: widget.hint),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: widget.danger ? AppColors.danger : AppColors.primary,
        ),
        onPressed: () {
          if (_ctrl.text.trim().isEmpty) return;
          Navigator.pop(context, _ctrl.text.trim());
        },
        child: Text(widget.confirm),
      ),
    ],
  );
}
