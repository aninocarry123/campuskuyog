class AppConstants {
  static const String appName = 'CampusKuyog';
  static const String tagline = 'Campus errands, done by peers.';

  // Stored category values (kept for compatibility with existing data).
  static const String catFood = 'Canteen / Food order';
  static const String catPrint = 'Printing / Photocopy';
  static const String catFetch = 'Fetching';
  static const String catDocs = 'Document drop-off';
  static const List<String> categories = [catFood, catPrint, catFetch, catDocs];

  /// Categories offered when posting a new errand.
  static const List<String> postCategories = [catFood, catPrint, catDocs];

  static const String urgencyWait = 'can_wait';
  static const String urgencyNow = 'needed_now';
  static const String urgencyVery = 'very_urgent';

  // Suggested runner reward: base P5, +P5 needed now, +P10 very urgent.
  // baseFee is also the minimum reward (firestore.rules: serviceFee >= 5).
  static const int baseFee = 5;
  static const int feeNeededNow = 5;
  static const int feeVeryUrgent = 10;
  static const int maxReward = 500;

  static const List<int> timeLimits = [15, 30, 60, 120];

  // Errand lifecycle
  /// Submitted by the requester, waiting for USG/OSA approval. Hidden from
  /// runners (enforced by the Firestore rules, not just the feed query).
  static const String statusPendingReview = 'pending';

  /// Approved by an admin and open to runners (shown as "Open").
  static const String statusPosted = 'posted';
  static const String statusAccepted = 'accepted';
  static const String statusInProgress = 'in_progress';
  static const String statusAwaiting = 'awaiting_delivery';
  static const String statusHandedOff = 'handed_off'; // shown as "Completed"
  static const String statusPaid = 'paid';
  static const String statusHoursPending = 'hours_pending';
  static const String statusApproved = 'approved';
  static const String statusRejected = 'rejected';
  static const String statusFulfilled = 'fulfilled';
  static const String statusCancelled = 'cancelled';
  static const String statusDisputed = 'disputed';

  /// Admin rejected the request before it reached runners. (`rejected` is
  /// already the service-hours outcome, so this uses a separate value.)
  static const String statusDeclined = 'declined';

  /// Admin took the errand down after a report.
  static const String statusRemoved = 'removed';

  /// Approved and open, but no runner accepted it before the deadline.
  /// The requester can renew, repost or cancel it.
  static const String statusExpired = 'expired';

  /// How often one errand can be renewed; after that, repost it.
  static const int maxRenewals = 3;

  /// How many times a requester may edit one errand before a runner takes it.
  static const int maxEdits = 5;

  /// How long after the deadline a requester may cancel an accepted errand
  /// on their own (only while nothing was bought yet). Must match
  /// `overdueGrace()` in firestore.rules.
  static const int overdueCancelGraceMinutes = 15;

  /// How long the other side has to answer a cancellation request before
  /// it goes to USG/OSA. Must match `cancelTimeout()` in firestore.rules
  /// and CANCEL_RESPONSE_MINUTES of the Netlify job.
  static const int cancelResponseMinutes = 30;

  /// Statuses only the requester, the runner and admins may see.
  static const Set<String> hiddenStatuses = {
    statusPendingReview,
    statusDeclined,
    statusRemoved,
  };

  /// Statuses an admin can set by hand in the legacy editor. Review states
  /// are excluded: they only change through approve / decline / remove.
  static const List<String> allStatuses = [
    statusPosted,
    statusAccepted,
    statusInProgress,
    statusAwaiting,
    statusHandedOff,
    statusPaid,
    statusHoursPending,
    statusApproved,
    statusRejected,
    statusFulfilled,
    statusCancelled,
    statusDisputed,
  ];
  static const Set<String> finishedStatuses = {
    statusExpired,
    statusApproved,
    statusRejected,
    statusFulfilled,
    statusCancelled,
    statusDeclined,
    statusRemoved,
  };

  /// Runner is on the job (before hand-off is confirmed).
  static const Set<String> runningStatuses = {
    statusAccepted,
    statusInProgress,
    statusAwaiting,
  };

  /// Hand-off confirmed (completed), including payment / hours steps.
  static const Set<String> completedStatuses = {
    statusHandedOff,
    statusPaid,
    statusHoursPending,
    statusApproved,
    statusRejected,
    statusFulfilled,
  };

  // Reports (`reports` collection)
  static const String reportTypeErrand = 'errand';
  static const String reportTypeSecurity = 'security';
  static const String reportOpen = 'open';
  static const String reportUnderReview = 'under_review';
  static const String reportResolved = 'resolved';
  static const String reportDismissed = 'dismissed';

  static const List<String> errandReportReasons = [
    'Fake or misleading errand',
    'Suspicious activity',
    'Inappropriate content',
    'Incorrect or false information',
    'Fraud or scam attempt',
    'Other',
  ];

  static const String payCash = 'cash';
  static const String payPoints = 'points';

  static const int pointsPerHour = 200; // 100 points = 30 minutes
  static const int startingPoints = 500;

  // Max live (non-archived) errand records shown in the Data tab.
  static const int errandCapacity = 10;

  static const List<String> offices = ['USG', 'OSA'];

  // Student verification
  static const String verifyUnsubmitted = 'unsubmitted';
  static const String verifyPending = 'pending';
  static const String validationApproved = 'approved'; // = Verified
  static const String verifyRejected = 'rejected';

  static const List<String> yearLevels = [
    '1st Year',
    '2nd Year',
    '3rd Year',
    '4th Year',
    '5th Year',
  ];

  /// Hand-off QR / PIN validity.
  static const Duration pinValidity = Duration(minutes: 10);

  /// Default break length when a runner switches availability off.
  static const Duration breakLength = Duration(minutes: 15);

  /// Web push key: Firebase console > Project settings > Cloud Messaging >
  /// Web Push certificates > Generate key pair. Empty = no push on web
  /// (Android/iOS are unaffected; the in-app inbox always works).
  static const String webPushVapidKey = '';

  /// Netlify Function that sends phone push notifications (netlify/).
  /// Empty = no phone push; in-app notifications still work.
  static const String pushEndpoint =
      'https://campuskuyog-push.netlify.app/.netlify/functions/send-push';

  /// Netlify Function for administrator accounts: Super Admin setup,
  /// invitations with single-use access codes, registration by code and
  /// admin management (netlify/functions/admin.mjs).
  static const String adminEndpoint =
      'https://campuskuyog-push.netlify.app/.netlify/functions/admin';

  /// The hosted web app. Email links (password reset and others) lead
  /// back here.
  static const String webAppUrl = 'https://campuskuyog-app.netlify.app/';

  /// Netlify Function that stores and serves errand attachments (Word,
  /// PDF, images) in private Netlify Blobs storage
  /// (netlify/functions/attachments.js).
  static const String attachmentsEndpoint =
      'https://campuskuyog-push.netlify.app/.netlify/functions/attachments';

  /// QR payload prefix: `ck:errandId:pin`
  static const String qrPrefix = 'ck';

  static int feeForUrgency(String urgency) {
    if (urgency == urgencyVery) return baseFee + feeVeryUrgent;
    if (urgency == urgencyNow) return baseFee + feeNeededNow;
    return baseFee;
  }
}
