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

  // ---------- Students ----------

  /// New accounts sign in with their real email. The Student ID is reserved
  /// in `studentIds/{id}` so it cannot be registered twice. Only the uid is
  /// stored there (no personal data).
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
    final cred = await _auth.createUserWithEmailAndPassword(
      email: realEmail.isEmpty ? AppConstants.studentEmail(id) : realEmail,
      password: password,
    );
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
  }

  /// Accepts an email, or a 10-digit Student ID for older accounts.
  Future<void> loginStudent(String idOrEmail, String password) async {
    final v = idOrEmail.trim();
    if (!v.contains('@') && !RegExp(r'^\d{10}$').hasMatch(v)) {
      throw StateError(
        'A Student ID has exactly 10 digits (you typed ${v.length}). '
        'Or log in with your email.',
      );
    }
    final UserCredential cred;
    try {
      cred = await _auth.signInWithEmailAndPassword(
        email: v.contains('@') ? v : AppConstants.studentEmail(v),
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      // Students who linked a real email now log in with that email.
      if (!v.contains('@') &&
          const {'invalid-credential', 'user-not-found', 'wrong-password',
              'INVALID_LOGIN_CREDENTIALS'}.contains(e.code)) {
        throw StateError(
          'Incorrect Student ID or password. If you added an email to your '
          'account, log in with that email instead.',
        );
      }
      rethrow;
    }
    final doc = await _db.collection('students').doc(cred.user!.uid).get();
    if (!doc.exists) {
      await _auth.signOut();
      throw StateError('No student profile found for this account.');
    }
    await FirestoreService.instance.recordActivity(cred.user!.uid, 'sign_in');
  }

  /// Sends a reset link. Unknown emails get the same response as known ones
  /// so the form cannot be used to discover who has an account.
  Future<void> sendPasswordReset(String email) async {
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found') return;
      rethrow;
    }
  }

  /// Completes a reset with the code from the email link (oobCode).
  Future<void> confirmPasswordReset(String code, String newPassword) =>
      _auth.confirmPasswordReset(code: code.trim(), newPassword: newPassword);

  /// Uploads the student ID photo (base64, compressed) for admin review and
  /// marks the account as pending.
  Future<void> submitVerification({
    required StudentModel student,
    required String base64Image,
  }) async {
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

  /// The email this account signs in with, or null for older accounts that
  /// only have the Student ID login (`…@campuskuyog.app`).
  String? get loginEmail {
    final e = _auth.currentUser?.email;
    if (e == null || e.endsWith('@campuskuyog.app')) return null;
    return e;
  }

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
    if (email.toLowerCase().endsWith('@campuskuyog.app')) {
      throw StateError('Use your own email address.');
    }
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(email: user.email!, password: currentPassword),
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

  Future<void> registerAdmin({
    required String fullName,
    required String office,
    required String email,
    required String password,
    required String accessCode,
  }) async {
    final cred = await _auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    final uid = cred.user!.uid;
    try {
      final codeId = accessCode.trim().toUpperCase();
      final codeRef = _db.collection('adminCodes').doc(codeId);
      // Codes cannot be read (so they cannot be probed); a wrong, used or
      // short code makes the write below fail instead.
      final batch = _db.batch();
      batch.update(codeRef, {'used': true, 'usedBy': uid});
      batch.set(_db.collection('admins').doc(uid), {
        'fullName': fullName.trim(),
        'office': office,
        'email': email.trim(),
        'code': codeId,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      });
      await batch.commit();
    } on FirebaseException catch (e) {
      await cred.user!.delete();
      if (e.code == 'permission-denied' || e.code == 'not-found') {
        throw StateError('Invalid or already used access code.');
      }
      rethrow;
    } catch (e) {
      await cred.user!.delete();
      rethrow;
    }
  }

  Future<void> loginAdmin(String email, String password) async {
    final cred = await _auth.signInWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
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
      await FirestoreService.instance.recordActivity(uid, 'sign_out', role: role);
    }
    await PushService.instance.unregister();
    await _auth.signOut();
  }
}
