import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../models/student_model.dart';
import '../utils/app_constants.dart';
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
          'The server rejected the registration. The Firestore security '
          'rules may be out of date; ask the admin to deploy them.',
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
    final cred = await _auth.signInWithEmailAndPassword(
      email: v.contains('@') ? v : AppConstants.studentEmail(v),
      password: password,
    );
    final doc = await _db.collection('students').doc(cred.user!.uid).get();
    if (!doc.exists) {
      await _auth.signOut();
      throw StateError('No student profile found for this account.');
    }
  }

  Future<void> sendPasswordReset(String email) =>
      _auth.sendPasswordResetEmail(email: email.trim());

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

  Future<void> updatePassword(String newPassword) =>
      _auth.currentUser!.updatePassword(newPassword);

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
      final snap = await codeRef.get();
      if (!snap.exists || snap.data()?['used'] == true) {
        throw StateError('Invalid or already used access code.');
      }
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
  }

  Future<Map<String, dynamic>?> adminProfile() async {
    final uid = currentUser?.uid;
    if (uid == null) return null;
    return (await _db.collection('admins').doc(uid).get()).data();
  }

  Future<void> logout() async {
    await PushService.instance.unregister();
    await _auth.signOut();
  }
}
