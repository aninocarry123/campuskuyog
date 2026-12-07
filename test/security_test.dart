// Security requirements that can be checked in-process: activity log,
// Student ID roster, access revocation, safe error messages, password
// policy, logout clearing protected screens, and feed filters.
//
// Server-side enforcement of the same rules is covered by
// tool/rules_test.py (Firebase Rules simulator).
import 'dart:async';
import 'dart:convert';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/models/student_model.dart';
import 'package:my_app/screens/admin/activity_log_page.dart';
import 'package:my_app/screens/admin/admin_pages.dart' show AnalyticsPage;
import 'package:my_app/screens/admin/admin_tabs.dart';
import 'package:my_app/screens/auth_gate.dart';
import 'package:my_app/screens/student/settings_screens.dart';
import 'package:my_app/screens/student/dashboard_tab.dart';
import 'package:my_app/services/admin_service.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/services/report_saver.dart';
import 'package:my_app/services/social_service.dart';
import 'package:my_app/utils/app_constants.dart';
import 'package:my_app/utils/app_routes.dart';
import 'package:my_app/utils/ui.dart';

late FakeFirebaseFirestore db;
final fs = FirestoreService.instance;

void main() {
  setUp(() {
    db = FakeFirebaseFirestore();
    FirestoreService.testDb = db;
    SocialService.testDb = db;
  });

  group('#11/#12 account activity log', () {
    test('records sign-ins per user, newest first', () async {
      await fs.recordActivity('u1', 'sign_in');
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await fs.recordActivity('u1', 'password_change');
      await fs.recordActivity('u2', 'sign_in');
      await fs.recordActivity('admin1', 'sign_in', role: 'admin');

      final mine = await fs.watchMyActivity('u1').first;
      expect(mine.map((a) => a['type']), ['password_change', 'sign_in']);
      expect(mine.every((a) => a['uid'] == 'u1'), isTrue);
      expect(mine.first['platform'], isNotEmpty);

      final all = await fs.watchAllActivity().first;
      expect(all, hasLength(4));
      expect(all.where((a) => a['role'] == 'admin'), hasLength(1));
    });

    test('only writes the fields the rules accept', () async {
      await fs.recordActivity('u1', 'sign_in');
      final doc = (await db.collection('activity').get()).docs.single.data();
      expect(doc.keys.toSet(), {'uid', 'type', 'role', 'platform', 'at'});
    });
  });

  group('A: Student ID roster', () {
    test('everyone is eligible while the roster is off', () async {
      expect(await fs.isEligible('2024999999'), isTrue);
    });

    test('import validates IDs, then only listed IDs are eligible', () async {
      final r = await fs.importRoster(
        '2024000001, Maya Santos, BSIT\n'
        '2024000002\n'
        '\n'
        'not-an-id\n'
        '12345\n'
        '2024000003;Juan Dela Cruz',
        adminId: 'admin1',
      );
      expect(r.added, 3);
      expect(r.invalid, ['not-an-id', '12345']);
      final maya = await db.collection('roster').doc('2024000001').get();
      expect(maya.data()!['fullName'], 'Maya Santos');
      expect(maya.data()!['program'], 'BSIT');

      await fs.setRosterRequired(true, adminId: 'admin1');
      expect(await fs.rosterRequired(), isTrue);
      expect(await fs.isEligible('2024000002'), isTrue);
      expect(await fs.isEligible('2024999999'), isFalse);

      final actions = (await db.collection('adminLogs').get()).docs
          .map((d) => d.data()['action'])
          .toList();
      expect(actions, containsAll(['roster_import', 'roster_required_on']));
    });
  });

  group('#20 administrator access is decided by the server', () {
    tearDown(() => AdminService.instance.postOverride = null);

    test('registering by code sends no role and no admin flag', () async {
      late Map<String, dynamic> sent;
      AdminService.instance.postOverride = (url, headers, body) async {
        sent = (jsonDecode(body) as Map).cast<String, dynamic>();
        expect(url.toString(), AppConstants.adminEndpoint);
        expect(headers.containsKey('Authorization'), isFalse);
        return http.Response('{"ok":true,"role":"admin"}', 200);
      };
      await AdminService.instance.redeem(
        fullName: ' New Admin ',
        email: ' n@x.com ',
        password: 'Admin2026x',
        code: ' CK-7KQM-X3PD-9WTR ',
      );
      expect(sent.keys.toSet(), {
        'action',
        'fullName',
        'email',
        'password',
        'code',
      });
      expect(sent['action'], 'redeem');
      expect(sent['code'], 'CK-7KQM-X3PD-9WTR');
    });

    test('a refused code shows the server message, nothing else', () async {
      AdminService.instance.postOverride = (_, _, _) async =>
          http.Response('{"error":"This access code was already used."}', 409);
      expect(
        () => AdminService.instance.redeem(
          fullName: 'A B C',
          email: 'n@x.com',
          password: 'Admin2026x',
          code: 'CK-7KQM-X3PD-9WTR',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'This access code was already used.',
          ),
        ),
      );
    });

    test('offline is reported plainly', () async {
      AdminService.instance.postOverride = (_, _, _) async =>
          throw Exception('SocketException: host lookup failed');
      expect(
        () => AdminService.instance.redeem(
          fullName: 'A B C',
          email: 'n@x.com',
          password: 'Admin2026x',
          code: 'CK-7KQM-X3PD-9WTR',
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('offline'),
          ),
        ),
      );
    });
  });

  group('#15 error messages', () {
    test('never expose backend details', () {
      final cases = <Object>[
        FirebaseException(
          plugin: 'cloud_firestore',
          code: 'internal',
          message: 'INTERNAL: projects/activity-57280/databases/(default) stack',
        ),
        FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Missing or insufficient permissions. firestore.rules:112',
        ),
        FirebaseAuthException(
          code: 'some-new-code',
          message: 'An internal error has occurred. [ API key ... ]',
        ),
        Exception('SocketException: Failed host lookup 10.0.0.1'),
        const FormatException('Unexpected character at offset 12'),
      ];
      for (final e in cases) {
        final m = errText(e);
        expect(m, isNot(contains('activity-57280')), reason: '$e');
        expect(m, isNot(contains('firestore.rules')), reason: '$e');
        expect(m, isNot(contains('API key')), reason: '$e');
        expect(m, isNot(contains('10.0.0.1')), reason: '$e');
        expect(m, isNot(contains('offset')), reason: '$e');
      }
    });

    test('login failures do not reveal whether an account exists', () {
      expect(
        errText(FirebaseAuthException(code: 'user-not-found')),
        errText(FirebaseAuthException(code: 'wrong-password')),
      );
    });

    test('server password policy failure gets the password rules message', () {
      expect(
        errText(
          FirebaseAuthException(code: 'password-does-not-meet-requirements'),
        ),
        errText(FirebaseAuthException(code: 'weak-password')),
      );
    });

    test('our own validation messages are shown as written', () {
      expect(
        errText(StateError('You already reported this errand.')),
        'You already reported this errand.',
      );
    });
  });

  test('#5 password policy matches registration', () {
    expect(strongPassword('short1'), isNotNull);
    expect(strongPassword('allletters'), isNotNull);
    expect(strongPassword('12345678'), isNotNull);
    expect(strongPassword('campus2026'), isNull);
  });

  group('#10 logout closes protected screens', () {
    testWidgets('protected screens close, sign-in screens stay', (t) async {
      final auth = StreamController<User?>();
      addTearDown(auth.close);
      final nav = GlobalKey<NavigatorState>();
      // The welcome screen floats forever, so step time instead of settling.
      Future<void> settle() async {
        for (var i = 0; i < 10; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      }

      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          onGenerateRoute: (s) => MaterialPageRoute(
            settings: s,
            builder: (_) => Scaffold(body: Text('route ${s.name}')),
          ),
          home: AuthGate(authChanges: auth.stream),
        ),
      );
      auth.add(null);
      await t.pump();

      // A protected screen (e.g. errand details) is open when the session
      // ends.
      nav.currentState!.push(
        MaterialPageRoute(
          builder: (_) => const Scaffold(body: Text('PRIVATE ERRAND')),
        ),
      );
      await settle();
      expect(find.text('PRIVATE ERRAND'), findsOneWidget);
      auth.add(null);
      await settle();
      expect(find.text('PRIVATE ERRAND'), findsNothing);

      // The login form survives (failed registration briefly signs in and
      // out again).
      nav.currentState!.pushNamed(AppRoutes.studentAuth);
      await settle();
      expect(find.text('route ${AppRoutes.studentAuth}'), findsOneWidget);
      auth.add(null);
      await settle();
      expect(find.text('route ${AppRoutes.studentAuth}'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('F: runner feed search and filters', () {
    const me = StudentModel(
      uid: 'u1',
      studentId: '2024000001',
      fullName: 'Maya Santos',
      program: 'BSIT',
      yearLevel: '3rd Year',
      validationStatus: AppConstants.validationApproved,
      createdAt: 0,
    );

    Future<void> seed() async {
      final now = DateTime.now().millisecondsSinceEpoch;
      var n = 0;
      Future<void> add(String title, String cat, String urgency,
          {String status = AppConstants.statusPosted}) {
        n++;
        final e = ErrandModel(
          id: 'e$n',
          number: 'E$n',
          requesterId: 'other',
          category: cat,
          title: title,
          details: title,
          pickup: 'Canteen',
          dropoff: 'Library',
          itemCost: 50,
          serviceFee: 15,
          urgency: urgency,
          timeLimitMinutes: 60,
          deadlineAt: now + 3600000,
          status: status,
          createdAt: now - n * 1000,
        );
        return db.collection('errands').doc(e.id).set(e.toMap());
      }

      await add('Adobo rice', AppConstants.catFood, AppConstants.urgencyVery);
      await add('Thesis prints', AppConstants.catPrint, AppConstants.urgencyWait);
      await add('Fetch my umbrella', AppConstants.catFetch, AppConstants.urgencyNow);
      await add('Form to OSA', AppConstants.catDocs, AppConstants.urgencyWait);
      await add('Unapproved', AppConstants.catFood, AppConstants.urgencyVery,
          status: AppConstants.statusPendingReview);
    }

    testWidgets('category, urgency and search narrow the feed', (t) async {
      t.view.physicalSize = const Size(420, 2400);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.runAsync(seed);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DashboardTab(
              student: me,
              runnerMode: true,
              onModeChanged: (_) {},
              onOpenTab: (_) {},
            ),
          ),
        ),
      );
      Future<void> settle() async {
        for (var i = 0; i < 5; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
      }

      await settle();
      final titles = ['Adobo rice', 'Thesis prints', 'Fetch my umbrella', 'Form to OSA'];
      for (final x in titles) {
        expect(find.text(x), findsOneWidget, reason: x);
      }
      expect(find.text('Unapproved'), findsNothing); // pending: never shown

      Future<void> tapChip(Type type, String label) async {
        final f = find.widgetWithText(type, label);
        await t.ensureVisible(f);
        await t.pump();
        await t.tap(f);
      }

      await tapChip(ChoiceChip, 'Fetching');
      await settle();
      expect(find.text('Fetch my umbrella'), findsOneWidget);
      expect(find.text('Adobo rice'), findsNothing);

      await tapChip(ChoiceChip, 'All');
      await tapChip(FilterChip, 'Can wait');
      await settle();
      expect(find.text('Thesis prints'), findsOneWidget);
      expect(find.text('Form to OSA'), findsOneWidget);
      expect(find.text('Adobo rice'), findsNothing);

      await t.enterText(find.byType(TextField).first, 'osa');
      await settle();
      expect(find.text('Form to OSA'), findsOneWidget);
      expect(find.text('Thesis prints'), findsNothing);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  });

  group('#12 #18 #19 security screens', () {
    Future<void> phone(WidgetTester t, [Size size = const Size(320, 640)]) async {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
    }

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('#12 admins see flagged activity', (t) async {
      await phone(t, const Size(1280, 1600));
      await t.runAsync(() async {
        await fs.recordActivity('sus', 'sign_in');
        await fs.recordActivity('u1', 'password_change');
        await db.collection('adminLogs').add(
          FirestoreService.adminLog(
            adminId: 'admin1',
            action: 'approve_errand',
            targetType: 'errand',
            targetId: 'e1',
          ),
        );
      });
      StudentModel st(String uid, String sid, {bool suspended = false}) =>
          StudentModel(
            uid: uid,
            studentId: sid,
            fullName: 'Student $uid',
            program: 'BSIT',
            yearLevel: '3rd Year',
            validationStatus: AppConstants.validationApproved,
            suspended: suspended,
            createdAt: 0,
          );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ActivityLogPage(
              data: AdminData(
                adminUid: 'admin1',
                errands: const [],
                students: {
                  'sus': st('sus', '2024000009', suspended: true),
                  'u1': st('u1', '2024000001'),
                  'u2': st('u2', '2024000001'), // same Student ID
                },
                tx: const {},
              ),
            ),
          ),
        ),
      );
      await settle(t);
      expect(find.text('Suspended account signed in'), findsOneWidget);
      expect(find.text('Password changed'), findsWidgets);
      expect(find.text('2 accounts share Student ID'), findsOneWidget);
      expect(find.text('Approved errand'), findsOneWidget); // audit log row
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('#18 students can report a security incident', (t) async {
      await phone(t, const Size(390, 1200));
      await t.pumpWidget(
        const MaterialApp(home: SecurityReportScreen(uid: 'u1')),
      );
      await t.tap(find.text('A sign-in I do not recognise'));
      await t.enterText(
        find.byType(TextField),
        'Signed in from a device I do not own last night.',
      );
      await t.runAsync(() async {
        await t.tap(find.text('Send report'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pump();
      final r = (await t.runAsync(
        () => db.collection('reports').get(),
      ))!.docs.single.data();
      expect(r['type'], AppConstants.reportTypeSecurity);
      expect(r['reporterId'], 'u1');
      expect(r['status'], 'open');
      expect(r['reason'], 'A sign-in I do not recognise');
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
    });

    testWidgets('#19 security & privacy page fits a small phone', (t) async {
      await phone(t);
      await t.runAsync(() => fs.recordActivity('u1', 'sign_in'));
      await t.pumpWidget(
        const MaterialApp(home: SecurityPrivacyScreen(uid: 'u1')),
      );
      await settle(t);
      expect(find.text('Keep your password to yourself'), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Signed in'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Signed in'), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  });

  testWidgets('Reports: admin summaries and CSV errand report', (t) async {
    t.view.physicalSize = const Size(1280, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    FirestoreService.testDb = FakeFirebaseFirestore();
    String? saved;
    ReportSaver.debugSave = (name, bytes) async {
      saved = utf8.decode(bytes.sublist(3)); // after the UTF-8 BOM
      return SavedTo.browser;
    };
    addTearDown(() => ReportSaver.debugSave = null);
    final now = DateTime.now().millisecondsSinceEpoch;
    ErrandModel e(String id, String status) => ErrandModel(
      id: id,
      number: 'E$id',
      requesterId: 'u1',
      runnerId: status == AppConstants.statusPosted ? null : 'u2',
      category: AppConstants.catFood,
      details: 'Adobo',
      itemCost: 95,
      serviceFee: 20,
      urgency: AppConstants.urgencyWait,
      timeLimitMinutes: 30,
      status: status,
      createdAt: now,
    );
    const st = StudentModel(
      uid: 'u1',
      studentId: '2024000001',
      fullName: 'Maya',
      program: 'BSIT',
      yearLevel: '3rd Year',
      validationStatus: AppConstants.validationApproved,
      createdAt: 0,
    );
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AnalyticsPage(
            data: AdminData(
              errands: [
                e('1001', AppConstants.statusFulfilled),
                e('1002', AppConstants.statusPosted),
              ],
              students: const {'u1': st},
              tx: const {},
            ),
          ),
        ),
      ),
    );
    expect(find.text('Total errands'), findsOneWidget);
    expect(find.text('50%'), findsOneWidget); // 1 of 2 completed
    expect(find.text('Copy errand report (CSV)'), findsNothing);
    await t.tap(find.text('Download CSV'));
    await t.pumpAndSettle();
    final lines = saved!.trim().split('\r\n');
    expect(lines.first, startsWith('Errand ID,Record ID,Title'));
    expect(lines, hasLength(3));
    expect(lines.any((l) => l.startsWith('E1001,')), isTrue);
    expect(saved, contains('2024000001'));
    expect(find.textContaining('2 errands exported'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
