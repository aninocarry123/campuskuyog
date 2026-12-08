import '../utils/app_constants.dart';
import 'errand_model.dart';
import 'transaction_model.dart';

/// Points as community service hours: 100 points = 30 minutes.
double pointsToHours(int points) => points / AppConstants.pointsPerHour;

/// pending -> approved or rejected -> (approved only) settled: the school
/// finished the official processing, confirmed by USG/OSA.
enum SubmissionStatus { pending, approved, rejected, settled }

/// One runner's request for USG/OSA to validate community service hours:
/// the errands they sent together. Built from the errands and their payment
/// records, so the points and hours are always the ones the database rules
/// checked when the requester paid (never typed in by anyone). Errands
/// submitted before submission ids existed form a submission of their own.
class HoursSubmission {
  final String id;
  final String runnerId;
  final List<(ErrandModel, TransactionModel)> items;
  const HoursSubmission(this.id, this.runnerId, this.items);

  int get points => items.fold(0, (s, i) => s + i.$2.pointsToRunner);
  double get hours => items.fold(0, (s, i) => s + i.$2.hoursEarned);
  List<String> get errandIds => [for (final i in items) i.$1.id];

  /// When it was sent (older submissions: when the errand was paid).
  int get submittedAt => items
      .map((i) => i.$1.hoursSubmittedAt ?? i.$2.createdAt)
      .reduce((a, b) => a < b ? a : b);

  /// Pending while any errand still waits (a decision is made for the whole
  /// submission; partly decided means a decision is still being saved).
  SubmissionStatus get status {
    final s = items.map((i) => i.$1.status).toSet();
    if (s.contains(AppConstants.statusHoursPending)) {
      return SubmissionStatus.pending;
    }
    if (!s.contains(AppConstants.statusApproved)) {
      return SubmissionStatus.rejected;
    }
    // Settled once every approved errand of it is settled.
    final approved = items.where(
      (i) => i.$1.status == AppConstants.statusApproved,
    );
    return approved.every((i) => i.$1.hoursSettledAt != null)
        ? SubmissionStatus.settled
        : SubmissionStatus.approved;
  }

  /// Approved or settled: the hours count toward the official total.
  bool get countsAsApproved =>
      status == SubmissionStatus.approved || status == SubmissionStatus.settled;

  ErrandModel? get _settled {
    for (final (e, _) in items) {
      if (e.hoursSettledAt != null) return e;
    }
    return null;
  }

  int? get settledAt => _settled?.hoursSettledAt;
  String? get settledBy => _settled?.hoursSettledBy;
  String get settlementRemark => _settled?.hoursSettlementRemark ?? '';

  /// Approved errands not settled yet (what "Mark as settled" will settle).
  List<String> get unsettledApprovedIds => [
    for (final (e, _) in items)
      if (e.status == AppConstants.statusApproved && e.hoursSettledAt == null)
        e.id,
  ];

  ErrandModel? get _decided {
    for (final (e, _) in items) {
      if (e.hoursReviewedAt != null) return e;
    }
    return null;
  }

  int? get reviewedAt => _decided?.hoursReviewedAt;
  String? get reviewedBy => _decided?.hoursReviewedBy;
  String get remarks => _decided?.hoursRemarks ?? '';

  /// How many points-paid errands one requester may pay the same runner
  /// before the pair is flagged for a closer look.
  static const repeatLimit = 3;

  /// Warning signs of friends trading errands to farm hours, from all
  /// payment records ([all]). Empty when nothing looks unusual. Only a
  /// hint for USG/OSA: flagged submissions are never decided in bulk.
  List<String> abuseFlags(Iterable<TransactionModel> all) {
    final paid = [
      for (final t in all)
        if (t.pointsToRunner > 0) t,
    ];
    final out = <String>[];
    final requesters = {for (final i in items) i.$2.requesterId};
    for (final r in requesters) {
      if (r.isEmpty) continue;
      final n = paid
          .where((t) => t.requesterId == r && t.runnerId == runnerId)
          .length;
      if (n >= repeatLimit) {
        out.add('The same requester paid this runner in points $n times.');
      }
      final back = paid.any(
        (t) => t.requesterId == runnerId && t.runnerId == r,
      );
      if (back) {
        out.add('This runner and a requester pay each other in points.');
      }
    }
    if (items.any((i) => i.$2.requesterId == runnerId)) {
      out.add('The runner paid for their own errand.');
    }
    return out.toSet().toList();
  }

  static const _submitted = {
    AppConstants.statusHoursPending,
    AppConstants.statusApproved,
    AppConstants.statusRejected,
  };

  /// Groups submitted errands (paid in points and sent for validation) into
  /// submissions, newest first. [tx] is keyed by errand id. The runner is
  /// taken from the payment record, which keeps it after archiving.
  static List<HoursSubmission> group(
    Iterable<ErrandModel> errands,
    Map<String, TransactionModel> tx,
  ) {
    final by = <String, List<(ErrandModel, TransactionModel)>>{};
    final runner = <String, String>{};
    for (final e in errands) {
      final t = tx[e.id];
      if (t == null || t.pointsToRunner <= 0) continue;
      if (!_submitted.contains(e.status)) continue;
      final key = e.hoursSubmissionId ?? e.id;
      by.putIfAbsent(key, () => []).add((e, t));
      runner[key] = t.runnerId;
    }
    return [
      for (final MapEntry(:key, :value) in by.entries)
        HoursSubmission(key, runner[key]!, value),
    ]..sort((a, b) => b.submittedAt.compareTo(a.submittedAt));
  }

  /// Errands paid in points whose points are not in the runner's earned
  /// balance yet (not submitted the old way, not credited).
  static List<(ErrandModel, TransactionModel)> eligible(
    Iterable<ErrandModel> errands,
    Map<String, TransactionModel> tx,
  ) => [
    for (final e in errands)
      if (e.status == AppConstants.statusPaid &&
          !e.pointsCredited &&
          (tx[e.id]?.pointsToRunner ?? 0) > 0)
        (e, tx[e.id]!),
  ];
}
