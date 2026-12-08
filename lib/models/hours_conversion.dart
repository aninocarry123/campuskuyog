import 'hours_submission.dart';

/// A runner's request to turn earned points into community service hours,
/// stored in `hoursConversions`. The points leave the runner's earned
/// balance when it is created (in the same write, checked by the database
/// rules), so they can never be converted twice. USG/OSA then approves it
/// (the hours are added to the official total) or rejects it with a
/// reason (the points go back to the runner's earned balance). Approved
/// conversions are later marked settled by USG/OSA, never automatically.
class HoursConversion {
  static const collection = 'hoursConversions';

  final String id;
  final String uid;
  final int points;
  final double hours;

  /// pending | approved | rejected (settled = approved + [settledAt]).
  final String state;
  final int createdAt;
  final String? reviewedBy;
  final int? reviewedAt;
  final String remarks;
  final String? settledBy;
  final int? settledAt;
  final String settlementRemark;

  const HoursConversion({
    required this.id,
    required this.uid,
    required this.points,
    required this.hours,
    this.state = 'pending',
    required this.createdAt,
    this.reviewedBy,
    this.reviewedAt,
    this.remarks = '',
    this.settledBy,
    this.settledAt,
    this.settlementRemark = '',
  });

  SubmissionStatus get status => switch (state) {
    'approved' =>
      settledAt != null ? SubmissionStatus.settled : SubmissionStatus.approved,
    'rejected' => SubmissionStatus.rejected,
    _ => SubmissionStatus.pending,
  };

  bool get countsAsApproved =>
      status == SubmissionStatus.approved || status == SubmissionStatus.settled;

  /// Short reference shown to students and USG/OSA.
  String get reference =>
      'CV-${id.length > 8 ? id.substring(0, 8) : id}'.toUpperCase();

  /// What a new conversion stores (the rules accept exactly these keys).
  static Map<String, dynamic> newDoc({
    required String id,
    required String uid,
    required int points,
    required int createdAt,
  }) => {
    'id': id,
    'uid': uid,
    'points': points,
    'hours': pointsToHours(points),
    'status': 'pending',
    'createdAt': createdAt,
  };

  factory HoursConversion.fromMap(Map<String, dynamic> m) => HoursConversion(
    id: m['id'] ?? '',
    uid: m['uid'] ?? '',
    points: (m['points'] ?? 0).toInt(),
    hours: (m['hours'] ?? 0).toDouble(),
    state: m['status'] ?? 'pending',
    createdAt: (m['createdAt'] ?? 0).toInt(),
    reviewedBy: m['reviewedBy'] as String?,
    reviewedAt: (m['reviewedAt'] as num?)?.toInt(),
    remarks: m['remarks'] ?? '',
    settledBy: m['settledBy'] as String?,
    settledAt: (m['settledAt'] as num?)?.toInt(),
    settlementRemark: m['settlementRemark'] ?? '',
  );
}
