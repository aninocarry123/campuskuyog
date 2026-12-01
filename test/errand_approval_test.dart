// Admin errand approval + errand reporting, end to end against an in-memory
// Firestore: Student A (requester), Student B (runner / reporter), an admin.
//
// These cover the app's own checks and what it writes. The server-side
// guarantees (runners cannot read or approve pending errands, one report per
// student, admin-only moderation) live in firestore.rules and are tested by
// tool/rules_test.py.
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/models/social_models.dart';
import 'package:my_app/models/student_model.dart';
import 'package:my_app/screens/admin/admin_pages.dart';
import 'package:my_app/screens/admin/admin_tabs.dart';
import 'package:my_app/screens/ratings/rating_screens.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/services/social_service.dart';
import 'package:my_app/utils/app_constants.dart';
import 'package:my_app/widgets/errand_widgets.dart';

const _a = 'studentA';
const _b = 'studentB';
const _admin = 'admin1';

late FakeFirebaseFirestore db;
final fs = FirestoreService.instance;
final social = SocialService.instance;

Future<ErrandModel> _submit({String requester = _a, int limit = 30}) =>
    fs.createErrand(
      requesterId: requester,
      category: AppConstants.catFood,
      title: 'Adobo rice',
      details: '1 chicken adobo rice',
      pickup: 'Main Canteen',
      dropoff: 'Library 2F',
      itemCost: 95,
      urgency: AppConstants.urgencyNow,
      timeLimitMinutes: limit,
    );

Future<ErrandModel> _get(String id) async =>
    ErrandModel.fromMap((await db.collection('errands').doc(id).get()).data()!);

Future<List<String>> _feedIds() async =>
    (await fs.watchOpenErrands().first).map((e) => e.id).toList();

Future<List<Map<String, dynamic>>> _logs() async =>
    (await db.collection('adminLogs').get()).docs.map((d) => d.data()).toList();

Future<ReportModel> _report(String id) async =>
    ReportModel.fromMap((await db.collection('reports').doc(id).get()).data()!);

void main() {
  setUp(() async {
    db = FakeFirebaseFirestore();
    FirestoreService.testDb = db;
    SocialService.testDb = db;
    for (final uid in [_a, _b]) {
      await db.collection('students').doc(uid).set({
        'uid': uid,
        'studentId': uid == _a ? '2024000001' : '2024000002',
        'fullName': uid,
        'validationStatus': 'approved',
        'suspended': false,
        'points': 500,
      });
    }
  });

  group('1-5: submit, review queue, approval', () {
    test('a new errand is pending and not in the runner feed', () async {
      final e = await _submit();
      final saved = await _get(e.id);
      expect(saved.status, AppConstants.statusPendingReview);
      expect(saved.isPendingReview, isTrue);
      expect(saved.reviewedBy, isNull);
      expect(await _feedIds(), isEmpty);

      // It is what the admin review queue lists.
      final all = await fs.watchAllErrands().first;
      expect(all.where((x) => x.isPendingReview).map((x) => x.id), [e.id]);
    });

    test('approval opens it to runners and is recorded', () async {
      final e = await _submit();
      await fs.approveErrand(e.id, adminId: _admin);

      final saved = await _get(e.id);
      expect(saved.status, AppConstants.statusPosted);
      expect(saved.reviewedBy, _admin);
      expect(saved.reviewedAt, isNotNull);
      expect(await _feedIds(), [e.id]);

      final raw = (await db.collection('errands').doc(e.id).get()).data()!;
      final logs = await _logs();
      expect(logs, hasLength(1));
      expect(logs.single['action'], 'approve_errand');
      expect(logs.single['adminId'], _admin);
      expect(logs.single['targetId'], e.id);
      final logDoc = await db
          .collection('adminLogs')
          .doc(raw['reviewLogId'] as String)
          .get();
      expect(logDoc.exists, isTrue, reason: 'errand points at its audit entry');

      // Student B can now accept it; a second runner cannot.
      await fs.acceptErrand(e.id, _b);
      expect((await _get(e.id)).runnerId, _b);
      await expectLater(fs.acceptErrand(e.id, 'studentC'), throwsStateError);
    });

    test('one new errand per minute per student', () async {
      await _submit();
      await expectLater(
        _submit(),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message',
              contains('wait a minute')),
        ),
      );
      // Another student is not affected.
      await _submit(requester: _b);
      final a = (await db.collection('students').doc(_a).get()).data()!;
      expect(a['lastPostAt'], isA<Timestamp>());
      expect(a['points'], 500, reason: 'stamp merges, profile untouched');
      expect((await db.collection('errands').get()).docs, hasLength(2));
    });

    test('a pending errand cannot be accepted', () async {
      final e = await _submit();
      await expectLater(fs.acceptErrand(e.id, _b), throwsStateError);
    });

    test('an admin cannot approve their own request', () async {
      final e = await _submit(requester: _admin);
      await expectLater(
        fs.approveErrand(e.id, adminId: _admin),
        throwsA(isA<StateError>()),
      );
      expect((await _get(e.id)).isPendingReview, isTrue);
      expect(await _logs(), isEmpty);
    });

    test('an errand is only reviewed once', () async {
      final e = await _submit();
      await fs.approveErrand(e.id, adminId: _admin);
      await expectLater(
        fs.approveErrand(e.id, adminId: 'admin2'),
        throwsStateError,
      );
      await expectLater(
        fs.declineErrand(e.id, adminId: 'admin2', reason: 'late'),
        throwsStateError,
      );
    });

    test('approval after the time limit gives runners a fresh window', () async {
      final e = await _submit(limit: 15);
      // Pretend the review took longer than the requested 15 minutes.
      await db.collection('errands').doc(e.id).update({
        'deadlineAt': DateTime.now().millisecondsSinceEpoch - 60000,
      });
      await fs.approveErrand(e.id, adminId: _admin);
      final saved = await _get(e.id);
      expect(saved.deadline, greaterThan(DateTime.now().millisecondsSinceEpoch));
      expect(await _feedIds(), [e.id]);
    });
  });

  group('rejection', () {
    test('needs a reason, is shown to the requester, never to runners', () async {
      final e = await _submit();
      expect(
        () => fs.declineErrand(e.id, adminId: _admin, reason: '  '),
        throwsStateError,
      );
      await fs.declineErrand(
        e.id,
        adminId: _admin,
        reason: 'Pick-up location is off campus.',
      );
      final saved = await _get(e.id);
      expect(saved.status, AppConstants.statusDeclined);
      expect(saved.reviewNote, 'Pick-up location is off campus.');
      expect(await _feedIds(), isEmpty);
      expect((await _logs()).single['action'], 'decline_errand');
      // Declined requests are not "completed" (unlike rejected hours).
      expect(saved.isCompleted, isFalse);
    });

    test('the requester can still cancel while it awaits approval', () async {
      final e = await _submit();
      await fs.cancelErrand(e.id);
      expect((await _get(e.id)).status, AppConstants.statusCancelled);
    });
  });

  group('6-10: reports and moderation', () {
    late ErrandModel e;
    setUp(() async {
      e = await _submit();
      await fs.approveErrand(e.id, adminId: _admin);
      e = await _get(e.id);
    });

    test('a student reports an approved errand once', () async {
      await social.submitErrandReport(
        reporterId: _b,
        errand: e,
        reason: 'Fraud or scam attempt',
        details: 'Asks for payment up front via GCash.',
      );
      final id = SocialService.errandReportId(e.id, _b);
      final r = await _report(id);
      expect(r.type, AppConstants.reportTypeErrand);
      expect(r.status, AppConstants.reportOpen);
      expect(r.reporterId, _b);
      expect(r.reportedId, _a);
      expect(r.errandId, e.id);
      expect(r.createdAt, greaterThan(0));
      expect(await social.hasReportedErrand(e.id, _b), isTrue);

      await expectLater(
        social.submitErrandReport(
          reporterId: _b,
          errand: e,
          reason: 'Other',
          details: 'again',
        ),
        throwsA(
          isA<StateError>().having(
            (s) => s.message,
            'message',
            contains('already reported'),
          ),
        ),
      );
      expect((await db.collection('reports').get()).docs, hasLength(1));
    });

    test('requesters cannot report their own errand', () async {
      await expectLater(
        social.submitErrandReport(
          reporterId: _a,
          errand: e,
          reason: 'Other',
          details: 'testing',
        ),
        throwsStateError,
      );
    });

    test('reports never suspend anyone by themselves', () async {
      await social.submitErrandReport(
        reporterId: _b,
        errand: e,
        reason: 'Suspicious activity',
        details: '',
      );
      final a = (await db.collection('students').doc(_a).get()).data()!;
      expect(a['suspended'], isFalse);
      expect((await _get(e.id)).status, AppConstants.statusPosted);
    });

    test('admin reviews then dismisses a report', () async {
      await social.submitErrandReport(
        reporterId: _b,
        errand: e,
        reason: 'Incorrect or false information',
        details: 'Price looks wrong.',
      );
      final id = SocialService.errandReportId(e.id, _b);
      await social.markReportUnderReview(id, adminId: _admin);
      expect((await _report(id)).isUnderReview, isTrue);
      expect((await _report(id)).needsAction, isTrue);

      await social.resolveReport(
        id,
        AppConstants.reportDismissed,
        'Price matches the canteen menu.',
        adminId: _admin,
        actionTaken: 'dismissed',
      );
      final r = await _report(id);
      expect(r.status, AppConstants.reportDismissed);
      expect(r.needsAction, isFalse);
      expect(r.reviewedBy, _admin);
      expect(r.resolution, 'Price matches the canteen menu.');
      expect(
        (await _logs()).map((l) => l['action']),
        containsAll(['approve_errand', 'review_report', 'dismiss_report']),
      );
      // Dismissing does not touch the errand.
      expect(await _feedIds(), [e.id]);
    });

    test('removing a reported errand takes it out of the feed', () async {
      await fs.removeErrand(
        e.id,
        adminId: _admin,
        reason: 'Confirmed scam',
        reportId: 'r1',
      );
      final saved = await _get(e.id);
      expect(saved.status, AppConstants.statusRemoved);
      expect(saved.reviewNote, 'Confirmed scam');
      expect(await _feedIds(), isEmpty);
      final log = (await _logs()).firstWhere(
        (l) => l['action'] == 'remove_errand',
      );
      expect(log['reportId'], 'r1');
      expect(log['reason'], 'Confirmed scam');
      // Removed or pending errands cannot be removed again.
      await expectLater(
        fs.removeErrand(e.id, adminId: _admin, reason: 'x'),
        throwsStateError,
      );
    });

    test('suspending an account records the reason', () async {
      await fs.setSuspended(
        _a,
        true,
        adminId: _admin,
        reason: 'Repeated fake errands',
        reportId: 'r1',
      );
      final a = (await db.collection('students').doc(_a).get()).data()!;
      expect(a['suspended'], isTrue);
      expect(a['suspensionReason'], 'Repeated fake errands');
      final log = (await _logs()).firstWhere(
        (l) => l['action'] == 'suspend_account',
      );
      expect(log['targetId'], _a);
      expect(log['adminId'], _admin);
    });
  });

  group('UI', () {
    testWidgets('report screen submits once, then shows it was sent', (
      t,
    ) async {
      final e = await t.runAsync(() async {
        final x = await _submit();
        await fs.approveErrand(x.id, adminId: _admin);
        return _get(x.id);
      });
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);

      Future<void> open() async {
        await t.pumpWidget(
          MaterialApp(
            home: ReportErrandScreen(
              key: UniqueKey(), // a fresh visit each time
              errand: e!,
              reporterUid: _b,
            ),
          ),
        );
        await t.runAsync(() => Future<void>.delayed(Duration.zero));
        await t.pump();
      }

      await open();
      for (final r in AppConstants.errandReportReasons) {
        expect(find.text(r), findsOneWidget);
      }
      await t.tap(find.text('Fake or misleading errand'));
      await t.pump();
      await t.scrollUntilVisible(
        find.text('Submit report'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.runAsync(() async {
        await t.tap(find.text('Submit report'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await t.pump();
      expect(
        await t.runAsync(() => social.hasReportedErrand(e!.id, _b)),
        isTrue,
      );

      // Coming back shows "already reported" instead of the form.
      await open();
      expect(find.textContaining('You already reported'), findsOneWidget);
      expect(find.text('Submit report'), findsNothing);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5)); // let the snackbar expire
    });

    for (final size in const [Size(320, 640), Size(820, 1180), Size(1440, 900)]) {
      testWidgets('admin review queue at ${size.width.toInt()}px', (t) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final now = DateTime.now().millisecondsSinceEpoch;
        ErrandModel pendingErrand(String id, String requester) => ErrandModel(
          id: id,
          number: 'E$id',
          requesterId: requester,
          category: AppConstants.catPrint,
          title: 'Print 40 pages of my thesis chapter, double-sided, bound',
          details: 'Thesis chapter 2, 40 pages, double-sided, spiral bound',
          pickup: 'Engineering Building Copy Center, 1st Floor',
          dropoff: 'College of Information Technology Faculty Room',
          instructions: 'Ask for the file under my Student ID.',
          itemCost: 120,
          spendLimit: 150,
          serviceFee: 25,
          urgency: AppConstants.urgencyVery,
          timeLimitMinutes: 60,
          status: AppConstants.statusPendingReview,
          createdAt: now - 300000,
        );
        final data = AdminData(
          adminUid: _admin,
          errands: [pendingErrand('1001', _a), pendingErrand('1002', _admin)],
          students: {
            _a: StudentModel(
              uid: _a,
              studentId: '2024000001',
              fullName: 'Royce Alexander Dela Cruz Montemayor',
              program: 'BSIT',
              yearLevel: '3rd Year',
              validationStatus: AppConstants.validationApproved,
              createdAt: 0,
            ),
          },
          tx: const {},
        );
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(body: ErrandManagementPage(data: data)),
          ),
        );
        await t.pump();
        expect(t.takeException(), isNull);
        expect(find.text('Pending errand requests'), findsOneWidget);
        expect(find.text('2 waiting'), findsOneWidget);
        // Approve / Reject on Student A's request only; the admin's own
        // request explains that another admin must review it.
        expect(find.text('Approve'), findsOneWidget);
        expect(find.text('Reject'), findsOneWidget);
        expect(find.textContaining('another administrator'), findsOneWidget);
        expect(find.text('Royce Alexander Dela Cruz Montemayor'), findsOneWidget);
        expect(find.text('2024000001'), findsWidgets);
      });
    }

    testWidgets('feed cards offer a report button', (t) async {
      var tapped = false;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ErrandCard(
              errand: ErrandModel(
                id: 'e1',
                number: 'E1001',
                requesterId: _a,
                category: AppConstants.catFood,
                details: 'Adobo',
                itemCost: 95,
                serviceFee: 20,
                urgency: AppConstants.urgencyWait,
                timeLimitMinutes: 30,
                createdAt: DateTime.now().millisecondsSinceEpoch,
                deadlineAt: DateTime.now().millisecondsSinceEpoch + 600000,
              ),
              onAccept: () {},
              onReport: () => tapped = true,
            ),
          ),
        ),
      );
      await t.tap(find.byTooltip('Report errand'));
      expect(tapped, isTrue);
    });
  });
}
