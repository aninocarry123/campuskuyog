import '../utils/app_constants.dart';

class ErrandModel {
  final String id;
  final String number; // e.g. E1001
  final String requesterId;
  final String? runnerId;
  final String category;
  final String title;
  final String details;
  final String pickup;
  final String dropoff;
  final String instructions;

  /// Estimated item cost / budget.
  final int itemCost;

  /// Maximum the runner may spend (approved spending limit).
  final int spendLimit;

  /// Runner reward (kept as `serviceFee` for compatibility).
  final int serviceFee;
  final bool receiptRequired;
  final bool hasReceipt;

  /// Actual purchase cost recorded by the runner.
  final int? actualCost;
  final String urgency;
  final int timeLimitMinutes;
  final int? deadlineAt;
  final String status;
  final String handoffPin;
  final bool archived;

  /// When and by which admin the errand was archived. Null for records
  /// archived before these were saved.
  final int? archivedAt;
  final String? archivedBy;
  final int createdAt;
  final int? acceptedAt;
  final int? startedAt;
  final int? deliveredAt;
  final int? completedAt;

  /// Community service hours: errands submitted together share a
  /// submission id (older submissions have none). The USG/OSA decision
  /// records who decided, when, and the remarks (required to reject).
  final String? hoursSubmissionId;
  final int? hoursSubmittedAt;
  final String? hoursReviewedBy;
  final int? hoursReviewedAt;
  final String hoursRemarks;

  /// USG/OSA confirmed the school finished processing the approved hours
  /// (status stays "approved"). Not the settlement* fields, which are for
  /// cancelled-errand expenses.
  final String? hoursSettledBy;
  final int? hoursSettledAt;
  final String hoursSettlementRemark;

  /// The points the runner was paid were added to their earned balance
  /// (StudentModel.earnedPoints), once. Such errands are converted from
  /// the balance, never submitted one by one.
  final bool pointsCredited;
  final String disputeReason;
  final String cancelReason;

  /// Who cancelled it (requester, runner, or the one who approved a
  /// cancellation request) and when. The record itself is never deleted.
  final String? cancelledBy;
  final int? cancelledAt;

  /// An open cancellation request on a running errand: who asked, why and
  /// when. The other party approves (errand becomes cancelled) or declines.
  final String? cancelRequestedBy;
  final String cancelRequestReason;
  final int? cancelRequestedAt;

  /// A cancellation request sent to USG/OSA: when, why (`no_response`: the
  /// other side did not answer within [AppConstants.cancelResponseMinutes];
  /// `agreed_after_purchase`: both agreed but money was already spent) and
  /// by whom (a participant, or `system` for the scheduled job).
  final int? cancelEscalatedAt;
  final String? cancelEscalation;
  final String? cancelEscalatedBy;
  final String? cancelAgreedBy;

  /// How an admin settled the last escalated case (`cancelled`, `continue`
  /// or `completed`), with the admin's note.
  final String? cancelResolvedBy;
  final int? cancelResolvedAt;
  final String? cancelResolution;
  final String cancelResolutionNote;

  /// When the scheduled job told both sides the errand is overdue.
  final int? overdueNotifiedAt;

  /// Money spent on an errand that was cancelled by agreement is settled
  /// separately from the delivery: `pending` until USG/OSA record how it
  /// is settled (`settled`, with their note). The delivery itself is
  /// already cancelled, so the runner is free meanwhile.
  final String? settlementStatus;
  final int? settlementRequestedAt;
  final String? settledBy;
  final int? settledAt;
  final String settlementNote;

  /// Requester / runner who removed this finished errand from their own
  /// lists ("Archive" / "Remove from my list"). Nothing is deleted; each
  /// person can restore it.
  final List<String> hiddenBy;

  /// Expiry and recovery history (see [isExpired]).
  final int? expiredAt;
  final int? renewedAt;
  final int renewCount;

  /// When the requester last edited the errand before a runner took it,
  /// and how many times (each edit sends it back to USG/OSA review).
  final int? editedAt;
  final int editCount;

  /// Verified files attached (set only by the attachments backend; the
  /// files themselves are private, see AttachmentService).
  final int attachmentCount;

  /// Id of the new errand this expired one was reposted as.
  final String? repostedAs;

  /// Admin who approved / declined / removed the errand, and when.
  final String? reviewedBy;
  final int? reviewedAt;

  /// Reason given when an admin declines or removes the errand.
  final String reviewNote;

  const ErrandModel({
    required this.id,
    required this.number,
    required this.requesterId,
    this.runnerId,
    required this.category,
    this.title = '',
    required this.details,
    this.pickup = '',
    this.dropoff = '',
    this.instructions = '',
    required this.itemCost,
    int? spendLimit,
    required this.serviceFee,
    this.receiptRequired = false,
    this.hasReceipt = false,
    this.actualCost,
    required this.urgency,
    required this.timeLimitMinutes,
    this.deadlineAt,
    this.status = 'posted',
    this.handoffPin = '',
    this.archived = false,
    this.archivedAt,
    this.archivedBy,
    required this.createdAt,
    this.acceptedAt,
    this.startedAt,
    this.deliveredAt,
    this.completedAt,
    this.hoursSubmissionId,
    this.hoursSubmittedAt,
    this.hoursReviewedBy,
    this.hoursReviewedAt,
    this.hoursRemarks = '',
    this.hoursSettledBy,
    this.hoursSettledAt,
    this.hoursSettlementRemark = '',
    this.pointsCredited = false,
    this.disputeReason = '',
    this.cancelReason = '',
    this.cancelledBy,
    this.cancelledAt,
    this.cancelRequestedBy,
    this.cancelRequestReason = '',
    this.cancelRequestedAt,
    this.cancelEscalatedAt,
    this.cancelEscalation,
    this.cancelEscalatedBy,
    this.cancelAgreedBy,
    this.cancelResolvedBy,
    this.cancelResolvedAt,
    this.cancelResolution,
    this.cancelResolutionNote = '',
    this.overdueNotifiedAt,
    this.settlementStatus,
    this.settlementRequestedAt,
    this.settledBy,
    this.settledAt,
    this.settlementNote = '',
    this.hiddenBy = const [],
    this.expiredAt,
    this.renewedAt,
    this.renewCount = 0,
    this.editedAt,
    this.editCount = 0,
    this.attachmentCount = 0,
    this.repostedAs,
    this.reviewedBy,
    this.reviewedAt,
    this.reviewNote = '',
  }) : spendLimit = spendLimit ?? itemCost;

  /// Display title (older errands only had details).
  String get displayTitle {
    if (title.trim().isNotEmpty) return title.trim();
    final line = details.trim().split('\n').first;
    if (line.isEmpty) return category;
    return line.length > 48 ? '${line.substring(0, 48)}…' : line;
  }

  int get deadline => deadlineAt ?? createdAt + timeLimitMinutes * 60000;

  bool get involvesPurchase => spendLimit > 0 || itemCost > 0;

  /// Open to runners: approved, not taken, not archived and before its
  /// deadline. (The Firestore rules refuse late accepts too.)
  bool get isOpen =>
      status == AppConstants.statusPosted &&
      runnerId == null &&
      !archived &&
      deadline > DateTime.now().millisecondsSinceEpoch;

  /// Nobody accepted it in time. Either already marked `expired`, or still
  /// `posted` past its deadline and not yet marked. Accepted and running
  /// errands never expire.
  bool get isExpired =>
      status == AppConstants.statusExpired ||
      (status == AppConstants.statusPosted &&
          runnerId == null &&
          deadline <= DateTime.now().millisecondsSinceEpoch);

  /// Expired and the requester has not reposted, cancelled or archived it.
  bool get needsRecovery =>
      isExpired && repostedAs == null && !archived && !hiddenFor(requesterId);

  bool get canRenew => needsRecovery && renewCount < AppConstants.maxRenewals;

  /// The requester may still change the details: waiting for approval, or
  /// approved but not yet taken by a runner and not expired. Saving sends
  /// it back to USG/OSA review.
  bool get canEdit =>
      !archived &&
      runnerId == null &&
      editCount < AppConstants.maxEdits &&
      (status == AppConstants.statusPendingReview ||
          (status == AppConstants.statusPosted && !isExpired));

  /// The status to show: an unmarked late errand already shows "Expired".
  String get displayStatus => isExpired ? AppConstants.statusExpired : status;

  /// Waiting for USG/OSA approval; not visible to runners yet.
  bool get isPendingReview => status == AppConstants.statusPendingReview;

  bool get isRunning => AppConstants.runningStatuses.contains(status);

  bool get isCompleted => AppConstants.completedStatuses.contains(status);

  /// The runner may confirm hand-off once the receipt step is satisfied.
  bool get readyForHandoff =>
      status == AppConstants.statusAwaiting ||
      (!receiptRequired &&
          (status == AppConstants.statusAccepted ||
              status == AppConstants.statusInProgress));

  bool involves(String uid) => requesterId == uid || runnerId == uid;

  /// Accepted / running past its deadline. Overdue is not expired: the
  /// runner may still deliver, so it only unlocks the ways out below.
  bool get isOverdue =>
      isRunning && deadline < DateTime.now().millisecondsSinceEpoch;

  /// The runner already spent money (cost or receipt recorded, or heading
  /// to the drop-off). From then on only an agreed cancellation or a
  /// dispute can end the errand, so nobody is left out of pocket.
  bool get purchaseRecorded =>
      hasReceipt || actualCost != null || status == AppConstants.statusAwaiting;

  /// The runner can drop the errand on their own: nothing bought yet.
  bool get canRunnerRelease =>
      (status == AppConstants.statusAccepted ||
          status == AppConstants.statusInProgress) &&
      !purchaseRecorded;

  /// The requester can cancel on their own: the runner is well past the
  /// deadline and has not bought anything.
  bool get canRequesterCancelOverdue =>
      canRunnerRelease &&
      DateTime.now().millisecondsSinceEpoch >=
          deadline + AppConstants.overdueCancelGraceMinutes * 60000;

  /// An unanswered cancellation request on a running errand.
  bool get hasCancelRequest => isRunning && cancelRequestedBy != null;

  /// When the other side must have answered [cancelRequestedBy]'s request.
  int? get cancelReplyBy => cancelRequestedAt == null
      ? null
      : cancelRequestedAt! + AppConstants.cancelResponseMinutes * 60000;

  /// The request is with USG/OSA; only an admin (or the asker withdrawing,
  /// or a completed hand-off) ends it.
  bool get isEscalated => hasCancelRequest && cancelEscalatedAt != null;

  /// Nobody answered in time: either side may send it to USG/OSA now (the
  /// scheduled job does it too).
  bool get canEscalateCancel =>
      hasCancelRequest &&
      cancelEscalatedAt == null &&
      cancelReplyBy != null &&
      DateTime.now().millisecondsSinceEpoch >= cancelReplyBy!;

  /// Both agreed to cancel before this release, after money was spent, and
  /// the case went to USG/OSA while still running. Either of the two can
  /// now finish the cancellation (the expense is settled separately).
  bool get agreedAwaitingFinish =>
      isEscalated && cancelEscalation == 'agreed_after_purchase';

  /// Cancelled, with money spent that USG/OSA still has to settle.
  bool get settlementPending =>
      status == AppConstants.statusCancelled && settlementStatus == 'pending';

  /// Cancelled by an admin after a review.
  bool get cancelledByAdmin =>
      status == AppConstants.statusCancelled &&
      cancelResolution == 'cancelled' &&
      cancelResolvedBy != null &&
      cancelledBy == cancelResolvedBy;

  /// Final states a participant may remove from their own lists.
  bool get canHide =>
      AppConstants.finishedStatuses.contains(status) && !archived;

  bool hiddenFor(String uid) => hiddenBy.contains(uid);

  Map<String, dynamic> toMap() => {
    'id': id,
    'number': number,
    'requesterId': requesterId,
    'runnerId': runnerId,
    'category': category,
    'title': title,
    'details': details,
    'pickup': pickup,
    'dropoff': dropoff,
    'instructions': instructions,
    'itemCost': itemCost,
    'spendLimit': spendLimit,
    'serviceFee': serviceFee,
    'receiptRequired': receiptRequired,
    'hasReceipt': hasReceipt,
    'actualCost': actualCost,
    'urgency': urgency,
    'timeLimitMinutes': timeLimitMinutes,
    'deadlineAt': deadlineAt,
    'status': status,
    'handoffPin': handoffPin,
    'archived': archived,
    'archivedAt': archivedAt,
    'archivedBy': archivedBy,
    'createdAt': createdAt,
    'acceptedAt': acceptedAt,
    'startedAt': startedAt,
    'deliveredAt': deliveredAt,
    'completedAt': completedAt,
    'disputeReason': disputeReason,
    'expiredAt': expiredAt,
    'renewedAt': renewedAt,
    'renewCount': renewCount,
    'editedAt': editedAt,
    'editCount': editCount,
    'repostedAs': repostedAs,
    'cancelReason': cancelReason,
    'cancelledBy': cancelledBy,
    'cancelledAt': cancelledAt,
    'cancelRequestedBy': cancelRequestedBy,
    'cancelRequestReason': cancelRequestReason,
    'cancelRequestedAt': cancelRequestedAt,
    'hiddenBy': hiddenBy,
    // Escalation / resolution / overdue-notice fields are written only by
    // their own steps (FirestoreService and the Netlify job), like the
    // review fields below.
    // Review fields are written only by the admin approve / decline /
    // remove actions; the rules reject a new errand that carries them.
  };

  static int? _int(dynamic v) => v == null ? null : (v as num).toInt();

  factory ErrandModel.fromMap(Map<String, dynamic> map) => ErrandModel(
    id: map['id'] ?? '',
    number: map['number'] ?? '',
    requesterId: map['requesterId'] ?? '',
    runnerId: map['runnerId'],
    category: map['category'] ?? '',
    title: map['title'] ?? '',
    details: map['details'] ?? '',
    pickup: map['pickup'] ?? '',
    dropoff: map['dropoff'] ?? '',
    instructions: map['instructions'] ?? '',
    itemCost: (map['itemCost'] ?? 0).toInt(),
    spendLimit: _int(map['spendLimit']),
    serviceFee: (map['serviceFee'] ?? 0).toInt(),
    receiptRequired: map['receiptRequired'] ?? false,
    hasReceipt: map['hasReceipt'] ?? false,
    actualCost: _int(map['actualCost']),
    urgency: map['urgency'] ?? 'can_wait',
    timeLimitMinutes: (map['timeLimitMinutes'] ?? 15).toInt(),
    deadlineAt: _int(map['deadlineAt']),
    status: map['status'] ?? 'posted',
    handoffPin: map['handoffPin'] ?? '',
    archived: map['archived'] ?? false,
    archivedAt: _int(map['archivedAt']),
    archivedBy: map['archivedBy'] as String?,
    createdAt: (map['createdAt'] ?? 0).toInt(),
    acceptedAt: _int(map['acceptedAt']),
    startedAt: _int(map['startedAt']),
    deliveredAt: _int(map['deliveredAt']),
    completedAt: _int(map['completedAt']),
    hoursSubmissionId: map['hoursSubmissionId'] as String?,
    hoursSubmittedAt: _int(map['hoursSubmittedAt']),
    hoursReviewedBy: map['hoursReviewedBy'] as String?,
    hoursReviewedAt: _int(map['hoursReviewedAt']),
    hoursRemarks: map['hoursRemarks'] ?? '',
    hoursSettledBy: map['hoursSettledBy'] as String?,
    hoursSettledAt: _int(map['hoursSettledAt']),
    hoursSettlementRemark: map['hoursSettlementRemark'] ?? '',
    pointsCredited: map['pointsCredited'] == true,
    disputeReason: map['disputeReason'] ?? '',
    expiredAt: _int(map['expiredAt']),
    renewedAt: _int(map['renewedAt']),
    renewCount: (map['renewCount'] ?? 0).toInt(),
    editedAt: _int(map['editedAt']),
    editCount: (map['editCount'] as num?)?.toInt() ?? 0,
    attachmentCount: (map['attachmentCount'] as num?)?.toInt() ?? 0,
    repostedAs: map['repostedAs'] as String?,
    cancelReason: map['cancelReason'] ?? '',
    cancelledBy: map['cancelledBy'] as String?,
    cancelledAt: _int(map['cancelledAt']),
    cancelRequestedBy: map['cancelRequestedBy'] as String?,
    cancelRequestReason: map['cancelRequestReason'] ?? '',
    cancelRequestedAt: _int(map['cancelRequestedAt']),
    cancelEscalatedAt: _int(map['cancelEscalatedAt']),
    cancelEscalation: map['cancelEscalation'] as String?,
    cancelEscalatedBy: map['cancelEscalatedBy'] as String?,
    cancelAgreedBy: map['cancelAgreedBy'] as String?,
    cancelResolvedBy: map['cancelResolvedBy'] as String?,
    cancelResolvedAt: _int(map['cancelResolvedAt']),
    cancelResolution: map['cancelResolution'] as String?,
    cancelResolutionNote: map['cancelResolutionNote'] ?? '',
    overdueNotifiedAt: _int(map['overdueNotifiedAt']),
    settlementStatus: map['settlementStatus'] as String?,
    settlementRequestedAt: _int(map['settlementRequestedAt']),
    settledBy: map['settledBy'] as String?,
    settledAt: _int(map['settledAt']),
    settlementNote: map['settlementNote'] ?? '',
    hiddenBy: List<String>.from(map['hiddenBy'] ?? const []),
    reviewedBy: map['reviewedBy'],
    reviewedAt: _int(map['reviewedAt']),
    reviewNote: map['reviewNote'] ?? '',
  );
}
