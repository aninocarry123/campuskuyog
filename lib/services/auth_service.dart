import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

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
    // Every new account needs a real email: it is the login and the only
    // way to reset a forgotten password. (Older Student ID-only accounts
    // keep working; they just cannot be created any more.)
    if (realEmail.isEmpty) {
      throw StateError('Enter your email address.');
    }
    if (realEmail.toLowerCase().endsWith('@campuskuyog.app')) {
      throw StateError('Use your own email address.');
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

  /// Logs a student in with their email and password. The Student ID is
  /// for verification only; older Student ID-only accounts first link an
  /// email ([linkLegacyEmail]) and then log in with it.
  Future<void> loginStudent(String email, String password) async {
    final v = email.trim();
    if (!v.contains('@')) {
      throw StateError(
        'Log in with your email address. Registered with only a Student ID? '
        'Tap "Registered with only a Student ID?" below to add your email.',
      );
    }
    if (v.toLowerCase().endsWith('@campuskuyog.app')) {
      throw StateError('Log in with your own email address.');
    }
    final cred = await _auth.signInWithEmailAndPassword(
      email: v,
      password: password,
    );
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
    // An older account whose new login email was just confirmed: show the
    // same email in the profile.
    final loginEmail = cred.user!.email ?? '';
    if (loginEmail.isNotEmpty &&
        '${doc.data()?['email'] ?? ''}'.toLowerCase() !=
            loginEmail.toLowerCase()) {
      try {
        await _db.collection('students').doc(uid).update({
          'email': loginEmail,
        });
      } catch (_) {}
    }
    await FirestoreService.instance.recordActivity(uid, 'sign_in');
  }

  /// Older accounts registered with only a Student ID: adds a real login
  /// email to the SAME account (same uid, so every errand, message, point
  /// and record stays). Needs the current password, and the change only
  /// happens when the student opens the confirmation link sent to
  /// [newEmail], which proves they own it. Leaves the student signed out.
  Future<void> linkLegacyEmail({
    required String studentId,
    required String password,
    required String newEmail,
  }) async {
    final id = studentId.trim();
    final email = newEmail.trim();
    if (!RegExp(r'^\d{10}$').hasMatch(id)) {
      throw StateError('Enter your 10-digit Student ID.');
    }
    if (email.toLowerCase().endsWith('@campuskuyog.app')) {
      throw StateError('Use your own email address.');
    }
    final UserCredential cred;
    try {
      cred = await _auth.signInWithEmailAndPassword(
        email: AppConstants.studentEmail(id),
        password: password,
      );
    } on FirebaseAuthException catch (e) {
      if (e.code == 'too-many-requests' ||
          e.code == 'network-request-failed' ||
          e.code == 'user-disabled') {
        rethrow;
      }
      // Same reply for a wrong password, an unknown ID and an ID that
      // already uses an email, so the form reveals nothing about accounts.
      throw StateError(
        'Incorrect Student ID or password, or this account already logs in '
        'with an email. Forgot the password? Visit the USG / OSA office.',
      );
    }
    try {
      await cred.user!.verifyBeforeUpdateEmail(email);
      await FirestoreService.instance.recordActivity(
        cred.user!.uid,
        'profile_update',
      );
    } finally {
      await _auth.signOut();
    }
  }

  /// Admin: gives an older Student ID-only account a login email after
  /// checking the student's school ID in person (for students who forgot
  /// their password). Runs on the server (netlify/functions/link-email.js);
  /// the student then uses "Forgot password?" with that email.
  Future<void> adminLinkEmail({
    required String studentUid,
    required String email,
  }) async {
    final user = _auth.currentUser;
    if (user == null) throw StateError('Please log in again.');
    final http.Response res;
    try {
      res = await http
          .post(
            Uri.parse(AppConstants.linkEmailEndpoint),
            headers: {
              'Authorization': 'Bearer ${await user.getIdToken()}',
              'Content-Type': 'application/json',
            },
            body: jsonEncode({'studentUid': studentUid, 'email': email.trim()}),
          )
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      throw StateError('You appear to be offline. Check your connection.');
    }
    if (res.statusCode == 200) return;
    String msg = 'Could not link the email. Try again.';
    try {
      msg = '${(jsonDecode(res.body) as Map)['error'] ?? msg}';
    } catch (_) {}
    throw StateError(msg);
  }

  /// Message for accounts that cannot get a reset email: older accounts
  /// registered with only a Student ID have no email on file.
  static const legacyResetHelp =
      'Registered with only a Student ID? Your account has no email yet, so '
      'a reset link cannot be sent. If you know your password, add your email '
      'from the login screen ("Registered with only a Student ID?"). If you '
      'forgot it, visit the USG / OSA office with your school ID: they will '
      'add your email, then use Forgot password here.';

  /// Sends a reset link. Unknown emails get the same response as known ones
  /// so the form cannot be used to discover who has an account. A Student
  /// ID is refused outright (for every ID, existing or not), so the form
  /// never reveals whether an ID is registered either.
  Future<void> sendPasswordReset(String email) async {
    final e = email.trim();
    if (RegExp(r'^\d+$').hasMatch(e) ||
        e.toLowerCase().endsWith('@campuskuyog.app')) {
      throw StateError(legacyResetHelp);
    }
    try {
      await _auth.sendPasswordResetEmail(email: e);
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
