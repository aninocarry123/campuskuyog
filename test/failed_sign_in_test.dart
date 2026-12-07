import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:my_app/screens/student/settings_screens.dart';
import 'package:my_app/services/admin_service.dart';
import 'package:my_app/services/auth_service.dart';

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
}
