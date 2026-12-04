// Forgot password / reset password flow, with the Firebase calls replaced.
// The real Firebase link was tested end to end separately (see the commit).
import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/screens/auth/password_screens.dart';
import 'package:my_app/screens/student/student_auth_screen.dart';
import 'package:my_app/services/auth_service.dart';
import 'package:my_app/utils/ui.dart';

Future<void> _pump(WidgetTester t, Widget w) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(MaterialApp(home: w));
}

Finder _field(String label) => find.ancestor(
  of: find.text(label),
  matching: find.byType(Column),
).first;

Future<void> _type(WidgetTester t, String label, String text) async {
  await t.enterText(
    find.descendant(of: _field(label), matching: find.byType(TextField)),
    text,
  );
}

const _link =
    'https://activity-57280.firebaseapp.com/__/auth/action?mode=resetPassword'
    '&oobCode=AbC-123_xyz%3D&apiKey=KEY&lang=en';

void main() {
  group('reset link parsing', () {
    test('whole link from the email', () {
      expect(AuthService.resetCodeFrom(_link), 'AbC-123_xyz=');
    });
    test('link with spaces around it', () {
      expect(AuthService.resetCodeFrom('  $_link \n'), 'AbC-123_xyz=');
    });
    test('only the code', () {
      expect(AuthService.resetCodeFrom(' AbC-123 '), 'AbC-123');
    });
    test('part of a link', () {
      expect(AuthService.resetCodeFrom('oobCode=Q1w2&apiKey=x'), 'Q1w2');
    });
  });

  group('password rules', () {
    test('short, letters only and digits only are refused', () {
      expect(strongPassword('ab12'), isNotNull);
      expect(strongPassword('abcdefgh'), isNotNull);
      expect(strongPassword('12345678'), isNotNull);
    });
    test('8+ characters with letters and numbers pass', () {
      expect(strongPassword('campus2024'), isNull);
    });
  });

  group('Forgot password screen', () {
    testWidgets('refuses a Student ID and never sends', (t) async {
      var sent = 0;
      await _pump(t, ForgotPasswordScreen(sendReset: (_) async => sent++));
      await _type(t, 'Email address', '2024123456');
      await t.tap(find.text('Send reset link'));
      await t.pump();
      expect(find.text('Enter an email address, not a Student ID'), findsOne);
      expect(sent, 0);
    });

    testWidgets('sends once, shows the steps, then limits resends', (t) async {
      final sent = <String>[];
      final gate = Completer<void>();
      await _pump(
        t,
        ForgotPasswordScreen(
          resendSeconds: 3,
          sendReset: (e) async {
            sent.add(e);
            if (sent.length == 1) await gate.future;
          },
        ),
      );
      await _type(t, 'Email address', '  juan@school.edu.ph ');
      await t.tap(find.text('Send reset link'));
      await t.pump();
      // A second tap while sending does nothing (button shows a spinner).
      await t.tap(find.byType(FilledButton).first, warnIfMissed: false);
      await t.pump();
      gate.complete();
      await t.pumpAndSettle();
      expect(sent, ['juan@school.edu.ph']);

      expect(find.text('Check your email'), findsOne);
      expect(find.textContaining(resetEmailSender), findsOne);
      expect(find.textContaining('expires after 1 hour'), findsOne);
      expect(find.text('Resend link in 3s'), findsOne);

      // Disabled during the cooldown.
      await t.tap(find.text('Resend link in 3s'), warnIfMissed: false);
      await t.pump();
      expect(sent.length, 1);

      await t.pump(const Duration(seconds: 3));
      await t.ensureVisible(find.text('Resend link'));
      await t.pumpAndSettle();
      await t.tap(find.text('Resend link'));
      await t.pumpAndSettle();
      expect(sent, ['juan@school.edu.ph', 'juan@school.edu.ph']);
      expect(find.text('A new link was sent. Use the newest one.'), findsOne);
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('shows the reason when sending fails', (t) async {
      await _pump(
        t,
        ForgotPasswordScreen(
          sendReset: (_) async =>
              throw FirebaseAuthException(code: 'too-many-requests'),
        ),
      );
      await _type(t, 'Email address', 'juan@school.edu.ph');
      await t.tap(find.text('Send reset link'));
      await t.pumpAndSettle();
      expect(find.textContaining('Too many attempts'), findsOne);
      expect(find.text('Check your email'), findsNothing);
    });

    testWidgets('explains recovery for Student ID-only accounts', (t) async {
      await _pump(t, ForgotPasswordScreen(sendReset: (_) async {}));
      expect(find.text(AuthService.legacyResetHelp), findsOne);
    });
  });

  group('Email-only login', () {
    testWidgets('a Student ID is not accepted as a login', (t) async {
      await _pump(t, const StudentAuthScreen());
      expect(find.text('Email address'), findsOne);
      expect(find.text('Email or Student ID'), findsNothing);
      await _type(t, 'Email address', '2024123456');
      await _type(t, 'Password', 'whatever1');
      await t.ensureVisible(find.widgetWithText(FilledButton, 'Log in'));
      await t.tap(find.widgetWithText(FilledButton, 'Log in'));
      await t.pump();
      expect(find.text('Enter a valid email address'), findsOne);
      expect(find.text('Registered with only a Student ID?'), findsOne);
    });
  });

  group('Older Student ID-only accounts: add an email', () {
    testWidgets('checks the form, then explains the next steps', (t) async {
      final calls = <List<String>>[];
      await _pump(
        t,
        LinkEmailScreen(linkEmail: (i, p, e) async => calls.add([i, p, e])),
      );
      await t.ensureVisible(find.text('Send confirmation link'));
      await t.tap(find.text('Send confirmation link'));
      await t.pump();
      expect(find.text('Enter your 10-digit Student ID'), findsOne);
      expect(calls, isEmpty);

      await _type(t, 'Student ID number', '2020000001');
      await _type(t, 'Current password', 'oldpass12');
      await _type(t, 'Your email address', ' juan@school.edu.ph ');
      await t.ensureVisible(find.text('Send confirmation link'));
      await t.tap(find.text('Send confirmation link'));
      await t.pumpAndSettle();
      expect(calls, [
        ['2020000001', 'oldpass12', 'juan@school.edu.ph'],
      ]);
      expect(find.text('Check your email'), findsOne);
      expect(find.textContaining('Log in with juan@school.edu.ph'), findsOne);
    });

    testWidgets('shows the reason when linking fails', (t) async {
      await _pump(
        t,
        LinkEmailScreen(
          linkEmail: (_, _, _) async =>
              throw StateError('Incorrect Student ID or password'),
        ),
      );
      await _type(t, 'Student ID number', '2020000001');
      await _type(t, 'Current password', 'wrong');
      await _type(t, 'Your email address', 'juan@school.edu.ph');
      await t.ensureVisible(find.text('Send confirmation link'));
      await t.tap(find.text('Send confirmation link'));
      await t.pumpAndSettle();
      expect(find.text('Incorrect Student ID or password'), findsOne);
      expect(find.text('Check your email'), findsNothing);
    });
  });

  group('Small phones and large fonts', () {
    for (final (size, font) in const [
      (Size(320, 568), 1.0),
      (Size(360, 640), 1.3),
      (Size(360, 640), 2.0),
    ]) {
      testWidgets('every step fits at ${size.width.toInt()}px, font x$font', (
        t,
      ) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        t.platformDispatcher.textScaleFactorTestValue = font;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

        // Forgot password: request, then "Check your email".
        await t.pumpWidget(
          MaterialApp(home: ForgotPasswordScreen(sendReset: (_) async {})),
        );
        await _type(t, 'Email address', 'juan.dela.cruz@school.edu.ph');
        await t.ensureVisible(find.text('Send reset link'));
        await t.tap(find.text('Send reset link'));
        await t.pumpAndSettle();
        expect(find.text('Check your email'), findsOne);
        expect(t.takeException(), isNull);

        // Reset: link, new password, done.
        await t.pumpWidget(
          MaterialApp(
            home: ResetPasswordScreen(
              checkCode: (_) async => 'juan.dela.cruz@school.edu.ph',
              confirm: (_, _) async {},
            ),
          ),
        );
        await _type(t, 'Reset link', _link);
        await t.ensureVisible(find.text('Continue'));
        await t.tap(find.text('Continue'));
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        await _type(t, 'New password', 'campus2024');
        await _type(t, 'Confirm new password', 'campus2024');
        await t.ensureVisible(find.text('Save new password'));
        await t.tap(find.text('Save new password'));
        await t.pumpAndSettle();
        expect(find.text('Password updated'), findsOne);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 61));
      });
    }
  });

  group('Reset password screen', () {
    testWidgets('expired link: clear message and a way to get a new one', (
      t,
    ) async {
      await _pump(
        t,
        ResetPasswordScreen(
          checkCode: (_) async =>
              throw FirebaseAuthException(code: 'expired-action-code'),
          confirm: (_, _) async {},
        ),
      );
      await _type(t, 'Reset link', _link);
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.textContaining('has expired'), findsOne);
      expect(find.text('Request a new link'), findsOne);
    });

    testWidgets('used or invalid link is refused', (t) async {
      await _pump(
        t,
        ResetPasswordScreen(
          checkCode: (_) async =>
              throw FirebaseAuthException(code: 'invalid-action-code'),
          confirm: (_, _) async {},
        ),
      );
      await _type(t, 'Reset link', 'garbage');
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.textContaining('not valid or was already used'), findsOne);
    });

    testWidgets('valid link: checks the password, saves, confirms', (t) async {
      final saved = <(String, String)>[];
      await _pump(
        t,
        ResetPasswordScreen(
          checkCode: (l) async {
            expect(l, _link);
            return 'juan@school.edu.ph';
          },
          confirm: (l, p) async => saved.add((l, p)),
        ),
      );
      await _type(t, 'Reset link', _link);
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      expect(find.text('For juan@school.edu.ph'), findsOne);
      expect(find.text(passwordRules), findsOne);

      await _type(t, 'New password', 'short');
      await t.tap(find.text('Save new password'));
      await t.pump();
      expect(find.text('At least 8 characters'), findsOne);

      await _type(t, 'New password', 'campus2024');
      await _type(t, 'Confirm new password', 'campus2025');
      await t.tap(find.text('Save new password'));
      await t.pump();
      expect(find.text('Passwords do not match'), findsOne);
      expect(saved, isEmpty);

      await _type(t, 'Confirm new password', 'campus2024');
      await t.tap(find.text('Save new password'));
      await t.pumpAndSettle();
      expect(saved, [(_link, 'campus2024')]);
      expect(find.text('Password updated'), findsOne);
      expect(find.text('Go to log in'), findsOne);
    });

    testWidgets('link expires while typing: back to the link step', (t) async {
      await _pump(
        t,
        ResetPasswordScreen(
          checkCode: (_) async => 'juan@school.edu.ph',
          confirm: (_, _) async =>
              throw FirebaseAuthException(code: 'expired-action-code'),
        ),
      );
      await _type(t, 'Reset link', _link);
      await t.tap(find.text('Continue'));
      await t.pumpAndSettle();
      await _type(t, 'New password', 'campus2024');
      await _type(t, 'Confirm new password', 'campus2024');
      await t.tap(find.text('Save new password'));
      await t.pumpAndSettle();
      expect(find.textContaining('has expired'), findsOne);
      expect(find.text('Request a new link'), findsOne);
      expect(find.text('Password updated'), findsNothing);
    });

    testWidgets('opened from a link (web) checks it straight away', (t) async {
      var checks = 0;
      await _pump(
        t,
        ResetPasswordScreen(
          initialLink: _link,
          checkCode: (_) async {
            checks++;
            return 'juan@school.edu.ph';
          },
          confirm: (_, _) async {},
        ),
      );
      await t.pumpAndSettle();
      expect(checks, 1);
      expect(find.text('For juan@school.edu.ph'), findsOne);
    });
  });
}
