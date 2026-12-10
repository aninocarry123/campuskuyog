import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/student_model.dart';
import '../utils/app_constants.dart';
import 'firestore_service.dart';
import 'push_service.dart';

class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _db = FirebaseFirestore.instance;

  User? get currentUser => _auth.currentUser;
  Stream<User?> get authChanges => _auth.authStateChanges();

  Stream<bool> watchIsAdmin(String uid) =>
      _db.collection('admins').doc(uid).snapshots().map((d) => d.exists);

  /// `super_admin` or `admin` for an active administrator, else null. Read
  /// from the record the server writes; only used to show or hide screens
  /// (the server checks the role again on every request).
  Stream<String?> watchAdminRole(String uid) => _db
      .collection('admins')
      .doc(uid)
      .snapshots()
      .map(
        (d) => d.exists
            ? (d.data()?['role'] == 'super_admin' ? 'super_admin' : 'admin')
            : null,
      );

  // ---------- Students ----------

  /// Students log in with their email. The Student ID is only checked
  /// against the roster and reserved in `studentIds/{id}` so it cannot be
  /// registered twice. Only the uid is stored there (no personal data).
  Future<void> registerStudent({
    required String studentId,
    required String fullName,
    required String password,
    required bool shareDetails,
    String email = '',
    String program = '',
    String yearLevel = '',
  }) async {
    final id = studentId.trim();
    final realEmail = email.trim();
    // The email is the login and the only way to reset a forgotten
    // password.
    if (realEmail.isEmpty) {
      throw StateError('Enter your email address.');
    }
    final cred = await _createOrResume(realEmail, password);
    final student = StudentModel(
      uid: cred.user!.uid,
      studentId: id,
      fullName: fullName.trim(),
      email: realEmail,
      program: program.trim(),
      yearLevel: yearLevel,
      points: AppConstants.startingPoints,
      validationStatus: AppConstants.verifyUnsubmitted,
      shareDetails: shareDetails,
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    try {
      // Eligibility: when USG/OSA has turned on the roster check, only
      // Student IDs on the official roster may register (also enforced by
      // the security rules on the Student ID reservation).
      if (!await FirestoreService.instance.isEligible(id)) {
        throw StateError(
          'This Student ID is not on the USTP student roster. Check the '
          'number, or contact USG/OSA if you are a currently enrolled student.',
        );
      }
      final reserved = await _db.collection('studentIds').doc(id).get();
      if (reserved.exists) {
        throw StateError('This Student ID is already registered.');
      }
      final batch = _db.batch();
      batch.set(_db.collection('studentIds').doc(id), {'uid': student.uid});
      batch.set(_db.collection('students').doc(student.uid), student.toMap());
      await batch.commit();
    } on FirebaseException catch (e) {
      // Remove the login again so no half-made account is left behind.
      await cred.user!.delete();
      if (e.code == 'permission-denied') {
        throw StateError(
          'Registration could not be completed. Check your Student ID and '
          'try again, or contact USG/OSA.',
        );
      }
      rethrow;
    } catch (e) {
      await cred.user!.delete();
      rethrow;
    }
    // Lets the student confirm the address is theirs (and spot a typo)
    // before they ever need a password reset. Not required to continue.
    try {
      await cred.user!.sendEmailVerification();
    } catch (_) {}
  }

  /// Creates the login for a new registration. If this email already has a
  /// login that never got a student profile (an earlier registration that
  /// failed halfway), and the same password is given, that login is reused
  /// so the student can finish instead of being locked out.
  Future<UserCredential> _createOrResume(String email, String password) async {
    try {
      return await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      if (e.code != 'email-already-in-use') rethrow;
    }
    const taken =
        'An account with this email already exists. Log in, or '
        'use "Forgot password?" if you do not remember the password.';
    final UserCredential cred;
    try {
      cred = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on FirebaseAuthException {
      throw StateError(taken);
    }
    final uid = cred.user!.uid;
    final complete =
        (await _db.collection('students').doc(uid).get()).exists ||
        (await _db.collection('admins').doc(uid).get()).exists;
    if (complete) {
      await _auth.signOut();
      throw StateError(taken);
    }
    return cred;
  }

  /// Firebase sign-in. A wrong password, disabled account or too many tries
  /// is recorded in the background (without the password or the email
  /// itself) so the owner and USG/OSA can spot password guessing.
  Future<UserCredential> _signIn(
    String email,
    String password, {
    required String role,
  }) async {
    try {
      return await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      final reason = failedSignInReason(e.code);
      if (reason != null && email.contains('@')) {
        unawaited(
          FirestoreService.instance.recordFailedSignIn(
            email: email,
            reason: reason,
            role: role,
            platform: FirestoreService.platformName,
          ),
        );
      }
      rethrow;
    }
  }

  /// The server's name for a failed login, or null when the error is not
  /// a login failure (for example no internet).
  static String? failedSignInReason(String code) => switch (code) {
    'wrong-password' ||
    'invalid-credential' ||
    'invalid-login-credentials' ||
    'user-not-found' => 'wrong_password',
    'user-disabled' => 'disabled',
    'too-many-requests' => 'too_many',
    _ => null,
  };

  /// Logs a student in with their email and password. A Student ID is not
  /// a login: it is only used to check eligibility at registration.
  Future<void> loginStudent(String email, String password) async {
    final v = email.trim();
    if (!v.contains('@')) {
      throw StateError('Enter a valid email address');
    }
    final cred = await _signIn(v, password, role: 'student');
    final uid = cred.user!.uid;
    final doc = await _db.collection('students').doc(uid).get();
    if (!doc.exists) {
      await _auth.signOut();
      final admin = (await _db.collection('admins').doc(uid).get()).exists;
      throw StateError(
        admin
            ? 'This is a USG / OSA admin account. Use the admin login.'
            : 'Your registration was not finished. Open Register and enter '
                  'the same email and password to complete it.',
      );
    }
    // The login email was just changed from the profile (and confirmed by
    // its link): show the same email in the profile.
    final loginEmail = cred.user!.email ?? '';
    if (loginEmail.isNotEmpty &&
        '${doc.data()?['email'] ?? ''}'.toLowerCase() !=
            loginEmail.toLowerCase()) {
      try {
        await _db.collection('students').doc(uid).update({'email': loginEmail});
      } catch (_) {}
    }
    await FirestoreService.instance.recordActivity(uid, 'sign_in');
  }

  /// Sends Firebase's password reset email. Its link opens Firebase's
  /// secure reset page, or the CampusKuyog reset page once the action URL
  /// is set in Firebase Authentication (see README). Unknown emails get the
  /// same response as known ones so the form cannot be used to discover who
  /// has an account.
  Future<void> sendPasswordReset(String email) async {
    final e = email.trim();
    if (!e.contains('@')) throw StateError('Enter a valid email address');
    try {
      // After the new password is saved, Firebase's page shows a Continue
      // button back to CampusKuyog (the address must be an authorized
      // domain in Firebase Authentication).
      await _auth.sendPasswordResetEmail(
        email: e,
        actionCodeSettings: ActionCodeSettings(url: AppConstants.webAppUrl),
      );
    } on FirebaseAuthException catch (err) {
      if (err.code == 'user-not-found') return;
      rethrow;
    }
  }

  /// The one-time code in a reset link. Accepts the whole link from the
  /// email (or any part of it containing `oobCode=`), or the code itself.
  static String resetCodeFrom(String input) {
    final t = input.trim();
    final m = RegExp(r'oobCode=([^&#\s]+)').firstMatch(t);
    if (m != null) return Uri.decodeComponent(m.group(1)!);
    return t;
  }

  /// Checks a reset link before asking for a new password. Returns the
  /// email of the account it resets; throws if expired, used or invalid.
  Future<String> checkResetCode(String linkOrCode) =>
      _auth.verifyPasswordResetCode(resetCodeFrom(linkOrCode));

  /// Completes a reset with the link or code from the email.
  Future<void> confirmPasswordReset(String linkOrCode, String newPassword) =>
      _auth.confirmPasswordReset(
        code: resetCodeFrom(linkOrCode),
        newPassword: newPassword,
      );

  /// Applies one of the other email links (confirm email, confirm a new
  /// login email, undo an email change). Returns the email concerned;
  /// throws if the link expired, was used or is invalid.
  Future<String?> applyEmailAction(String code) async {
    final info = await _auth.checkActionCode(code);
    await _auth.applyActionCode(code);
    return info.data['email'] as String?;
  }

  /// Whether this login's email address has been confirmed through the link
  /// sent at registration. Reloads from Firebase so a link opened a moment
  /// ago counts, and refreshes the sign-in token so the database rules see
  /// the confirmation too.
  Future<bool> refreshEmailVerified() async {
    final user = _auth.currentUser;
    if (user == null) return false;
    await user.reload();
    final fresh = _auth.currentUser;
    if (fresh == null || !fresh.emailVerified) return false;
    await fresh.getIdToken(true);
    return true;
  }

  /// Sends the email confirmation link again.
  Future<void> resendEmailVerification() async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Please log in again.');
    await user.sendEmailVerification();
  }

  /// Uploads the student ID photo (base64, compressed) for admin review and
  /// marks the account as pending. The email address must be confirmed
  /// first (the database rules check this too).
  Future<void> submitVerification({
    required StudentModel student,
    required String base64Image,
  }) async {
    if (!await refreshEmailVerified()) {
      throw StateError(
        'Confirm your email address first: open the link we sent to '
        '${student.email}, then try again.',
      );
    }
    final batch = _db.batch();
    batch.set(_db.collection('verifications').doc(student.uid), {
      'uid': student.uid,
      'studentId': student.studentId,
      'fullName': student.fullName,
      'program': student.program,
      'yearLevel': student.yearLevel,
      'image': base64Image,
      'submittedAt': DateTime.now().millisecondsSinceEpoch,
    });
    batch.update(_db.collection('students').doc(student.uid), {
      'validationStatus': AppConstants.verifyPending,
    });
    await batch.commit();
  }

  Stream<StudentModel?> watchStudent(String uid) => _db
      .collection('students')
      .doc(uid)
      .snapshots()
      .map((d) => d.data() == null ? null : StudentModel.fromMap(d.data()!));

  /// The email this account signs in with.
  String? get loginEmail => _auth.currentUser?.email;

  /// Makes [newEmail] this account's login email. Firebase first emails a
  /// confirmation link to [newEmail]; the change only happens when it is
  /// clicked, so a typo or someone else's address cannot take the account.
  /// Requires the current password.
  Future<void> requestLoginEmailChange({
    required String currentPassword,
    required String newEmail,
  }) async {
    final user = _auth.currentUser;
    if (user == null || user.email == null) {
      throw StateError('Please log in again.');
    }
    final email = newEmail.trim();
    if (email.toLowerCase() == user.email!.toLowerCase()) return;
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(
        email: user.email!,
        password: currentPassword,
      ),
    );
    await user.verifyBeforeUpdateEmail(email);
    await FirestoreService.instance.recordActivity(user.uid, 'profile_update');
  }

  /// Changes the password after confirming the current one, so a phone
  /// left unlocked is not enough to take over the account.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    String role = 'student',
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Please log in again.');
    final email = user.email;
    if (email == null || email.isEmpty) {
      throw StateError('This account has no email; use "Forgot password".');
    }
    if (newPassword == currentPassword) {
      throw StateError('Choose a password different from the current one.');
    }
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: email, password: currentPassword),
    );
    await user.updatePassword(newPassword);
    await FirestoreService.instance.recordActivity(
      user.uid,
      'password_change',
      role: role,
    );
  }

  // ---------- Admins ----------

  Future<void> loginAdmin(String email, String password) async {
    final cred = await _signIn(email.trim(), password, role: 'admin');
    final doc = await _db.collection('admins').doc(cred.user!.uid).get();
    if (!doc.exists) {
      await _auth.signOut();
      throw StateError('This account is not a USG / OSA admin.');
    }
    await FirestoreService.instance.recordActivity(
      cred.user!.uid,
      'sign_in',
      role: 'admin',
    );
  }

  Future<Map<String, dynamic>?> adminProfile() async {
    final uid = currentUser?.uid;
    if (uid == null) return null;
    return (await _db.collection('admins').doc(uid).get()).data();
  }

  /// Signs out: records it, stops push notifications to this device, then
  /// ends the Firebase session. AuthGate then clears every open screen.
  Future<void> logout({String role = 'student'}) async {
    final uid = _auth.currentUser?.uid;
    if (uid != null) {
      await FirestoreService.instance.recordActivity(
        uid,
        'sign_out',
        role: role,
      );
    }
    await PushService.instance.unregister();
    await _auth.signOut();
  }
}
