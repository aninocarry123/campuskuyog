import '../utils/app_constants.dart';

class StudentModel {
  final String uid;
  final String studentId;
  final String fullName;
  final String email;

  /// Course / program, e.g. BSIT.
  final String program;
  final String yearLevel;
  final String phone;
  final int points;
  final double serviceHours;

  /// Points earned as a runner (paid in points by requesters) that can be
  /// converted into community service hours. Separate from [points], the
  /// balance the student spends as a requester.
  final int earnedPoints;

  /// unsubmitted | pending | approved (verified) | rejected
  final String validationStatus;
  final String verificationNote;
  final bool shareDetails;
  final bool permissionRequested;
  final bool deletionRequested;
  final bool suspended;
  final bool available;
  final int? breakUntil;
  final Map<String, bool> notifPrefs;
  final int createdAt;

  const StudentModel({
    required this.uid,
    required this.studentId,
    required this.fullName,
    this.email = '',
    this.program = '',
    this.yearLevel = '',
    this.phone = '',
    this.points = 500,
    this.serviceHours = 0,
    this.earnedPoints = 0,
    this.validationStatus = 'approved',
    this.verificationNote = '',
    this.shareDetails = false,
    this.permissionRequested = false,
    this.deletionRequested = false,
    this.suspended = false,
    this.available = true,
    this.breakUntil,
    this.notifPrefs = const {},
    required this.createdAt,
  });

  bool get isVerified =>
      validationStatus == AppConstants.validationApproved && !suspended;

  String get firstName {
    final p = fullName.trim().split(RegExp(r'\s+'));
    return p.isEmpty || p.first.isEmpty ? 'there' : p.first;
  }

  /// e.g. "BSIT · 3rd Year"
  String get courseLine {
    final parts = [
      if (program.isNotEmpty) program,
      if (yearLevel.isNotEmpty) yearLevel,
    ];
    return parts.isEmpty ? 'Student $studentId' : parts.join(' · ');
  }

  bool wantsNotif(String key) => notifPrefs[key] ?? true;

  Map<String, dynamic> toMap() => {
    'uid': uid,
    'studentId': studentId,
    'fullName': fullName,
    'email': email,
    'program': program,
    'yearLevel': yearLevel,
    'phone': phone,
    'points': points,
    'serviceHours': serviceHours,
    'validationStatus': validationStatus,
    'verificationNote': verificationNote,
    'shareDetails': shareDetails,
    'permissionRequested': permissionRequested,
    'deletionRequested': deletionRequested,
    'suspended': suspended,
    'available': available,
    'breakUntil': breakUntil,
    'notifPrefs': notifPrefs,
    'createdAt': createdAt,
  };

  factory StudentModel.fromMap(Map<String, dynamic> map) => StudentModel(
    uid: map['uid'] ?? '',
    studentId: map['studentId'] ?? '',
    fullName: map['fullName'] ?? '',
    email: map['email'] ?? '',
    program: map['program'] ?? '',
    yearLevel: map['yearLevel'] ?? '',
    phone: map['phone'] ?? '',
    points: (map['points'] ?? 0).toInt(),
    serviceHours: (map['serviceHours'] ?? 0).toDouble(),
    earnedPoints: (map['earnedPoints'] ?? 0).toInt(),
    validationStatus: map['validationStatus'] ?? 'approved',
    verificationNote: map['verificationNote'] ?? '',
    shareDetails: map['shareDetails'] ?? false,
    permissionRequested: map['permissionRequested'] ?? false,
    deletionRequested: map['deletionRequested'] ?? false,
    suspended: map['suspended'] ?? false,
    available: map['available'] ?? true,
    breakUntil: (map['breakUntil'] as num?)?.toInt(),
    notifPrefs: {
      for (final e in ((map['notifPrefs'] as Map?) ?? {}).entries)
        '${e.key}': e.value == true,
    },
    createdAt: (map['createdAt'] ?? 0).toInt(),
  );
}
