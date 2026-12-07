// Admin sign-up by access code and the Super Admin's Admin Management page,
// with the server calls replaced. The server itself is tested in
// netlify/test/admin-core.test.js and against the live function.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/screens/admin/admin_access_screen.dart';
import 'package:my_app/screens/admin/admin_management_page.dart';
import 'package:my_app/services/admin_service.dart';

Future<void> _pump(
  WidgetTester t,
  Widget w, {
  Size size = const Size(420, 900),
}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(MaterialApp(home: Scaffold(body: w)));
}

Finder _input(String label) => find.descendant(
  of: find.ancestor(of: find.text(label), matching: find.byType(Column)).first,
  matching: find.byType(TextField),
);

Future<void> _type(WidgetTester t, String label, String text) =>
    t.enterText(_input(label), text);

Future<void> _tap(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pumpAndSettle();
  await t.tap(f);
}

const _me = 'superadmin01';

AdminList _sample() => (
  admins: const [
    AdminInfo(
      uid: _me,
      fullName: 'Boss',
      email: 'boss@gmail.com',
      office: 'OSA',
      role: 'super_admin',
      status: 'active',
      createdAt: 1700000000000,
    ),
    AdminInfo(
      uid: 'plainadmin01',
      fullName: 'Staff One',
      email: 'staff@gmail.com',
      office: 'USG',
      role: 'admin',
      status: 'active',
      createdAt: 1700000000000,
    ),
    AdminInfo(
      uid: 'oldadmin0001',
      fullName: 'Old Staff',
      email: 'old@gmail.com',
      office: 'USG',
      role: 'admin',
      status: 'inactive',
      createdAt: 1600000000000,
    ),
  ],
  invitations: const [
    AdminInvitation(
      id: 'inv0000001',
      email: 'pending@gmail.com',
      role: 'admin',
      office: 'USG',
      state: 'pending',
      createdByName: 'Boss',
      createdAt: 1700000000000,
      expiresAt: 1700086400000,
    ),
    AdminInvitation(
      id: 'inv0000002',
      email: 'late@gmail.com',
      role: 'admin',
      office: 'OSA',
      state: 'expired',
      createdByName: 'Boss',
      createdAt: 1600000000000,
      expiresAt: 1600086400000,
    ),
    AdminInvitation(
      id: 'inv0000003',
      email: 'staff@gmail.com',
      role: 'admin',
      office: 'USG',
      state: 'used',
      createdByName: 'Boss',
      createdAt: 1600000000000,
      expiresAt: 1600086400000,
      usedAt: 1600001000000,
    ),
  ],
);

void main() {
  group('Admin sign-up with an access code', () {
    testWidgets('has the five fields and no Office choice', (t) async {
      await _pump(t, const AdminAccessScreen());
      await t.tap(find.text('Sign up'));
      await t.pumpAndSettle();
      for (final l in [
        'Full name',
        'Invited email address',
        'Password',
        'Confirm Password',
        'Single-use access code',
      ]) {
        expect(find.text(l), findsOne, reason: l);
      }
      expect(find.text('Office'), findsNothing);
      expect(find.text('CK-XXXX-XXXX-XXXX'), findsOne);
    });

    testWidgets('checks every field before calling the server', (t) async {
      var calls = 0;
      await _pump(
        t,
        AdminAccessScreen(
          redeem: (_, _, _, _) async => calls++,
          login: (_, _) async {},
        ),
      );
      await t.tap(find.text('Sign up'));
      await t.pumpAndSettle();
      await _type(t, 'Full name', 'A');
      await _type(t, 'Invited email address', 'not-an-email');
      await _type(t, 'Password', 'abcdefgh');
      await _type(t, 'Confirm Password', 'abcdefgx');
      await _type(t, 'Single-use access code', 'KUYOG-OLD');
      await _tap(t, find.text('Create admin account'));
      await t.pumpAndSettle();
      expect(find.text('Enter your full name'), findsOne);
      expect(find.text('Enter a valid email address'), findsOne);
      expect(find.text('Passwords do not match'), findsOne);
      expect(find.text('Enter the code, e.g. CK-7KQM-X3PD-9WTR'), findsOne);
      expect(calls, 0);
    });

    testWidgets('redeems once, then logs in with the same email and password', (
      t,
    ) async {
      final redeemed = <List<String>>[];
      final logins = <List<String>>[];
      final gate = Completer<void>();
      await _pump(
        t,
        AdminAccessScreen(
          redeem: (n, e, p, c) async {
            redeemed.add([n, e, p, c]);
            await gate.future;
          },
          login: (e, p) async => logins.add([e, p]),
        ),
      );
      await t.tap(find.text('Sign up'));
      await t.pumpAndSettle();
      await _type(t, 'Full name', 'New Admin');
      await _type(t, 'Invited email address', 'new.admin@gmail.com');
      await _type(t, 'Password', 'Admin2026x');
      await _type(t, 'Confirm Password', 'Admin2026x');
      await _type(t, 'Single-use access code', 'ck-7kqm-x3pd-9wtr');
      await _tap(t, find.text('Create admin account'));
      await t.pump();
      // A second tap while the first is running does nothing.
      await t.tap(find.byType(FilledButton).last, warnIfMissed: false);
      await t.pump();
      gate.complete();
      await t.pumpAndSettle();
      expect(redeemed, [
        ['New Admin', 'new.admin@gmail.com', 'Admin2026x', 'ck-7kqm-x3pd-9wtr'],
      ]);
      expect(logins, [
        ['new.admin@gmail.com', 'Admin2026x'],
      ]);
    });

    testWidgets('shows the server reason when the code is refused', (t) async {
      await _pump(
        t,
        AdminAccessScreen(
          redeem: (_, _, _, _) async => throw StateError(
            'This access code has expired. Ask the Super Admin for a new invitation.',
          ),
          login: (_, _) async => fail('must not log in'),
        ),
      );
      await t.tap(find.text('Sign up'));
      await t.pumpAndSettle();
      await _type(t, 'Full name', 'New Admin');
      await _type(t, 'Invited email address', 'new.admin@gmail.com');
      await _type(t, 'Password', 'Admin2026x');
      await _type(t, 'Confirm Password', 'Admin2026x');
      await _type(t, 'Single-use access code', 'CK-7KQM-X3PD-9WTR');
      await _tap(t, find.text('Create admin account'));
      await t.pumpAndSettle();
      expect(find.textContaining('This access code has expired'), findsOne);
    });
  });

  group('Admin Management (Super Admin)', () {
    testWidgets(
      'lists administrators and invitations by state, without codes',
      (t) async {
        await _pump(
          t,
          AdminManagementPage(myUid: _me, load: () async => _sample()),
        );
        await t.pumpAndSettle();
        expect(find.text('Active administrators (2)'), findsOne);
        expect(find.text('Deactivated administrators (1)'), findsOne);
        expect(find.text('Pending invitations (1)'), findsOne);
        expect(find.text('Expired invitations (1)'), findsOne);
        expect(find.text('Used and revoked invitations (1)'), findsOne);
        expect(find.text('You'), findsOne);
        expect(find.text('Deactivate'), findsOne); // not on your own row
        expect(find.text('Activate'), findsOne);
        expect(find.text('Revoke'), findsOne); // pending only
        expect(find.textContaining('CK-'), findsNothing);
      },
    );

    testWidgets('creates an invitation and shows the code once with Copy', (
      t,
    ) async {
      final sent = <List<String>>[];
      String? copied;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String;
          }
          return null;
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await _pump(
        t,
        AdminManagementPage(
          myUid: _me,
          load: () async => _sample(),
          invite: (e, r, o) async {
            sent.add([e, r, o]);
            return NewInvitation(
              id: 'inv9',
              code: 'CK-7KQM-X3PD-9WTR',
              email: e,
              role: r,
              office: o,
              expiresAt: 1700086400000,
            );
          },
        ),
      );
      await t.pumpAndSettle();
      await _tap(t, find.text('Create invitation and access code'));
      await t.pumpAndSettle();
      expect(find.text('Required'), findsOne);
      expect(sent, isEmpty);
      await _type(t, 'Email of the new administrator', 'new.admin@gmail.com');
      await _tap(t, find.text('Create invitation and access code'));
      await t.pumpAndSettle();
      expect(sent, [
        ['new.admin@gmail.com', 'admin', 'USG'],
      ]);
      expect(find.text('Invitation created'), findsOne);
      expect(find.text('CK-7KQM-X3PD-9WTR'), findsOne);
      await t.tap(find.text('Copy code'));
      await t.pumpAndSettle();
      expect(copied, 'CK-7KQM-X3PD-9WTR');
      expect(find.text('Copied'), findsOne);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(
        find.text('CK-7KQM-X3PD-9WTR'),
        findsNothing,
        reason: 'shown once only',
      );
    });

    testWidgets('revoke and deactivate ask first, then call the server', (
      t,
    ) async {
      final revoked = <String>[];
      final status = <List<Object>>[];
      await _pump(
        t,
        AdminManagementPage(
          myUid: _me,
          load: () async => _sample(),
          revoke: (id) async => revoked.add(id),
          setStatus: (u, a) async => status.add([u, a]),
        ),
      );
      await t.pumpAndSettle();
      await _tap(t, find.text('Revoke'));
      await t.pumpAndSettle();
      expect(find.text('Revoke invitation?'), findsOne);
      await t.tap(find.widgetWithText(FilledButton, 'Revoke'));
      await t.pumpAndSettle();
      expect(revoked, ['inv0000001']);
      await _tap(t, find.text('Deactivate'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Deactivate'));
      await t.pumpAndSettle();
      await _tap(t, find.text('Activate'));
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(FilledButton, 'Activate'));
      await t.pumpAndSettle();
      expect(status, [
        ['plainadmin01', false],
        ['oldadmin0001', true],
      ]);
    });

    testWidgets('fits a small phone', (t) async {
      await _pump(
        t,
        AdminManagementPage(myUid: _me, load: () async => _sample()),
        size: const Size(320, 640),
      );
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  });
}
