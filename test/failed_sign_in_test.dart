import 'dart:convert';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:my_app/screens/student/settings_screens.dart';
import 'package:my_app/services/admin_service.dart';
import 'package:my_app/services/auth_service.dart';
import 'package:my_app/services/firestore_service.dart';

void main() {
  tearDown(() => AdminService.instance.postOverride = null);

  test('only real login failures are reported', () {
    expect(
      AuthService.failedSignInReason('invalid-credential'),
      'wrong_password',
    );
    expect(AuthService.failedSignInReason('wrong-password'), 'wrong_password');
    expect(AuthService.failedSignInReason('user-not-found'), 'wrong_password');
    expect(AuthService.failedSignInReason('user-disabled'), 'disabled');
    expect(AuthService.failedSignInReason('too-many-requests'), 'too_many');
    expect(AuthService.failedSignInReason('network-request-failed'), isNull);
    expect(AuthService.failedSignInReason('invalid-email'), isNull);
  });

  test(
    'report is sent without a login token and never holds the password',
    () async {
      late Map<String, String> sentHeaders;
      late Map<String, dynamic> sent;
      AdminService.instance.postOverride = (url, headers, body) async {
        sentHeaders = headers;
        sent = (jsonDecode(body) as Map).cast<String, dynamic>();
        return http.Response('{"ok":true}', 200);
      };
      await AdminService.instance.reportFailedSignIn(
        email: ' stud@gmail.com ',
        reason: 'wrong_password',
        role: 'student',
        platform: 'web',
      );
      expect(sent, {
        'action': 'signInFailed',
        'email': 'stud@gmail.com',
        'reason': 'wrong_password',
        'role': 'student',
        'platform': 'web',
      });
      expect(sentHeaders.containsKey('Authorization'), isFalse);
    },
  );

  test('a failed or refused report never throws', () async {
    AdminService.instance.postOverride = (url, headers, body) async =>
        http.Response('{"error":"Too many requests."}', 429);
    await AdminService.instance.reportFailedSignIn(
      email: 'stud@gmail.com',
      reason: 'too_many',
      role: 'admin',
      platform: 'android',
    );
    AdminService.instance.postOverride = (url, headers, body) async =>
        throw Exception('offline');
    await AdminService.instance.reportFailedSignIn(
      email: 'stud@gmail.com',
      reason: 'too_many',
      role: 'admin',
      platform: 'android',
    );
  });

  test('the account owner sees a clear label', () {
    expect(activityLabel('sign_in_failed'), 'Failed sign-in attempt');
  });

  group('recorded in Firestore (no server needed)', () {
    late FakeFirebaseFirestore db;
    setUp(() {
      db = FakeFirebaseFirestore();
      FirestoreService.testDb = db;
    });

    test('fingerprint is SHA-256 of the trimmed, lower-case email', () {
      // Standard SHA-256 test vector, the same function the rules use.
      expect(
        FirestoreService.emailHash('abc'),
        'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad',
      );
      expect(FirestoreService.emailHash(' Stud@Gmail.com '), hasLength(64));
      expect(
        FirestoreService.emailHash(' Stud@Gmail.com '),
        FirestoreService.emailHash('stud@gmail.com'),
      );
      expect(
        RegExp(r'^[0-9a-f]{64}$')
            .hasMatch(FirestoreService.emailHash('stud@gmail.com')),
        isTrue,
      );
    });

    test('masked hint keeps only the first two letters', () {
      expect(
        FirestoreService.maskEmail('Student@Gmail.com'),
        'st***@gmail.com',
      );
      expect(FirestoreService.maskEmail('a@x.edu'), 'a***@x.edu');
    });

    test(
      'saves the exact record the rules accept, no email or password',
      () async {
        await FirestoreService.instance.recordFailedSignIn(
          email: ' Stud@gmail.com ',
          reason: 'wrong_password',
          role: 'student',
          platform: 'web',
        );
        final docs = (await db.collection('failedSignIns').get()).docs;
        expect(docs, hasLength(1));
        final d = docs.single.data();
        expect(d.keys.toSet(), {
          'type',
          'emailHash',
          'emailHint',
          'reason',
          'role',
          'platform',
          'at',
        });
        expect(d['type'], 'sign_in_failed');
        expect(d['emailHash'], FirestoreService.emailHash('stud@gmail.com'));
        expect(d['emailHint'], 'st***@gmail.com');
        expect(
          d.values.whereType<String>().any((v) => v.contains('stud@')),
          isFalse,
        );
      },
    );

    test('odd values are cleaned to ones the rules accept', () async {
      await FirestoreService.instance.recordFailedSignIn(
        email: 'stud@gmail.com',
        reason: 'hacked',
        role: 'super_admin',
        platform: 'a-very-long-platform-name-here',
      );
      final d = (await db.collection('failedSignIns').get()).docs.single.data();
      expect(d['reason'], 'wrong_password');
      expect(d['role'], 'student');
      expect((d['platform'] as String).length, lessThanOrEqualTo(20));
    });

    test('admin activity list merges sign-ins and failed sign-ins, newest '
        'first', () async {
      await db.collection('activity').add({
        'uid': 'u1',
        'type': 'sign_in',
        'role': 'student',
        'platform': 'web',
        'at': 1000,
      });
      await db.collection('failedSignIns').add({
        'type': 'sign_in_failed',
        'emailHash': FirestoreService.emailHash('a@b.com'),
        'emailHint': 'a***@b.com',
        'reason': 'wrong_password',
        'role': 'student',
        'platform': 'web',
        'at': 2000,
      });
      final list = await FirestoreService.instance.watchAllActivity().first;
      expect(list.map((a) => a['type']), ['sign_in_failed', 'sign_in']);
    });
  });
}
