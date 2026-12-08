// Points to community service hours, against an in-memory Firestore:
// the runner's Points & hours screen and submission, the USG/OSA decision
// (approve adds hours, reject refunds the requester, never twice), the
// admin Community Service page, and the Rewards history fixes (archived
// errands still count, only approved hours are shown as approved).
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/models/hours_conversion.dart';
import 'package:my_app/models/hours_submission.dart';
import 'package:my_app/models/student_model.dart';
import 'package:my_app/models/transaction_model.dart';
import 'package:my_app/screens/admin/admin_tabs.dart';
import 'package:my_app/screens/admin/community_service_page.dart';
import 'package:my_app/screens/ratings/rating_screens.dart';
import 'package:my_app/screens/student/points_hours_screen.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/services/push_service.dart';
import 'package:my_app/services/social_service.dart';
import 'package:my_app/utils/app_constants.dart';

const _me = 'runner1';
final _now = DateTime.now().millisecondsSinceEpoch;

ErrandModel _errand(
  String id,
  String status, {
  bool archived = false,
  String? submission,
}) => ErrandModel(
  id: id,
  number: 'E$id',
  requesterId: archived ? '' : 'req1',
  runnerId: archived ? null : _me,
  category: AppConstants.catFood,
  title: 'Errand $id',
  details: '',
  instructions: '',
  pickup: 'Canteen',
  dropoff: 'Library',
  itemCost: 10,
  serviceFee: 10,
  receiptRequired: false,
  hasReceipt: false,
  urgency: AppConstants.urgencyNow,
  timeLimitMinutes: 30,
  status: status,
  archived: archived,
  createdAt: _now - int.parse(id) * 1000,
  hoursSubmissionId: submission,
);

TransactionModel _tx(String id, int points) => TransactionModel(
  id: id,
  errandId: id,
  requesterId: 'req1',
  runnerId: _me,
  itemCost: 10,
  serviceFee: 10,
  itemPayMethod: AppConstants.payPoints,
  feePayMethod: AppConstants.payPoints,
  pointsToRunner: points,
  hoursEarned: points / 200,
  createdAt: _now - int.parse(id) * 1000,
);

late FakeFirebaseFirestore db;

Future<void> _seed() async {
  await db.collection('students').doc('req1').set({
    'uid': 'req1',
    'fullName': 'Requester One',
    'studentId': '2024000002',
    'points': 400,
  });
  await db.collection('students').doc(_me).set({
    'uid': _me,
    'fullName': 'Runner One',
    'studentId': '2024000001',
    'points': 490,
    'serviceHours': 0.2,
  });
  final rows = [
    (_errand('1', AppConstants.statusApproved, archived: true), 20),
    (_errand('2', AppConstants.statusHoursPending), 20),
    (_errand('3', AppConstants.statusRejected, archived: true), 10),
    (_errand('4', AppConstants.statusPaid), 30),
  ];
  for (final (e, pts) in rows) {
    await db.collection('errands').doc(e.id).set(e.toMap());
    await db.collection('transactions').doc(e.id).set(_tx(e.id, pts).toMap());
  }
}

Future<void> _open(WidgetTester t, Widget screen) async {
  t.view.physicalSize = const Size(900, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(home: screen));
  for (var i = 0; i < 6; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() async {
    db = FakeFirebaseFirestore();
    FirestoreService.testDb = db;
    SocialService.testDb = db;
    PushService.debugSend = (_) async {};
    await _seed();
  });

  test('100 points = 30 minutes', () {
    expect(pointsToHours(100), 0.5);
    expect(pointsToHours(200), 1);
    expect(pointsToHours(500), 2.5);
    expect(pointsToHours(490), 2.45);
    expect(pointsToHours(5), 0.025);
  });

  test('submissions group errands sent together; only paid points count', () {
    final errands = [
      _errand('1', AppConstants.statusHoursPending, submission: 'S1'),
      _errand('2', AppConstants.statusHoursPending, submission: 'S1'),
      _errand('3', AppConstants.statusApproved), // older: no submission id
      _errand('4', AppConstants.statusPaid),
      _errand('5', AppConstants.statusPaid), // paid in cash
      _errand('6', AppConstants.statusHandedOff),
    ];
    final tx = {
      for (final id in ['1', '2', '3', '4', '6']) id: _tx(id, 100),
      '5': _tx('5', 0),
    };
    final subs = HoursSubmission.group(errands, tx);
    expect(subs.length, 2);
    final s1 = subs.firstWhere((x) => x.id == 'S1');
    expect(s1.points, 200);
    expect(s1.hours, 1.0);
    expect(s1.status, SubmissionStatus.pending);
    expect(s1.runnerId, _me);
    expect(
      subs.firstWhere((x) => x.id == '3').status,
      SubmissionStatus.approved,
    );
    final eligible = HoursSubmission.eligible(errands, tx);
    expect([for (final (e, _) in eligible) e.id], ['4']);
  });

  test(
    'approve adds the hours once; reject needs a reason and refunds once',
    () async {
      final fs = FirestoreService.instance;
      Future<Map<String, dynamic>> doc(String c, String id) async =>
          (await db.collection(c).doc(id).get()).data()!;

      // Errand 2 (20 points = 0.1 hours) is pending.
      expect(
        await fs.decideHours(errandId: '2', adminId: 'admin1', approve: true),
        isTrue,
      );
      expect((await doc('students', _me))['serviceHours'], closeTo(0.3, 1e-9));
      final e2 = await doc('errands', '2');
      expect(e2['status'], AppConstants.statusApproved);
      expect(e2['hoursReviewedBy'], 'admin1');
      expect(e2['hoursReviewedAt'], isA<int>());
      final logs = await db.collection('adminLogs').get();
      expect(logs.docs.single.data()['action'], 'approve_hours');
      expect(logs.docs.single.id, e2['hoursLogId']);
      // A second approval (double click, another admin) changes nothing.
      expect(
        await fs.decideHours(errandId: '2', adminId: 'admin2', approve: true),
        isFalse,
      );
      expect((await doc('students', _me))['serviceHours'], closeTo(0.3, 1e-9));
      // Already approved: cannot be rejected afterwards either.
      expect(
        await fs.decideHours(
          errandId: '2',
          adminId: 'admin1',
          approve: false,
          remarks: 'late',
        ),
        isFalse,
      );
      expect((await doc('students', 'req1'))['points'], 400);

      // Errand 4 submitted, then rejected.
      await fs.submitHours('4');
      expect(
        () => fs.decideHours(errandId: '4', adminId: 'admin1', approve: false),
        throwsA(isA<StateError>()),
        reason: 'a reason is required',
      );
      final n = await fs.decideSubmission(
        errandIds: ['4'],
        adminId: 'admin1',
        approve: false,
        remarks: 'Not a community service activity',
      );
      expect(n, 1);
      expect(
        (await doc('students', 'req1'))['points'],
        430,
        reason: 'refunded',
      );
      final e4 = await doc('errands', '4');
      expect(e4['status'], AppConstants.statusRejected);
      expect(e4['hoursRemarks'], 'Not a community service activity');
      // Retrying refunds nothing more.
      expect(
        await fs.decideSubmission(
          errandIds: ['4'],
          adminId: 'admin1',
          approve: false,
          remarks: 'again',
        ),
        0,
      );
      expect((await doc('students', 'req1'))['points'], 430);
      expect((await doc('students', _me))['serviceHours'], closeTo(0.3, 1e-9));
    },
  );

  test('a submitted errand cannot be submitted again', () async {
    final fs = FirestoreService.instance;
    await fs.submitHoursBatch(['4']);
    final e = (await db.collection('errands').doc('4').get()).data()!;
    expect(e['status'], AppConstants.statusHoursPending);
    expect(e['hoursSubmissionId'], isA<String>());
    // The screen offers only paid errands; the rules refuse the rest (see
    // tool/rules_test.py). Here: nothing is eligible any more.
    final tx = {'4': _tx('4', 30)};
    expect(HoursSubmission.eligible([ErrandModel.fromMap(e)], tx), isEmpty);
  });

  testWidgets('Points & hours: earned points credited, then converted', (
    t,
  ) async {
    await _open(t, const PointsHoursScreen(uid: _me));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('490 points'), findsOneWidget);
    expect(find.text('= 2.45 hours of community service'), findsOneWidget);
    // Approved (official total 0.2), pending (errand 2: 0.10), rejected 0.05.
    expect(find.text('0.20'), findsWidgets);
    expect(find.text('0.10'), findsWidgets);
    expect(find.text('0.05'), findsWidgets);
    // Errand 4 (paid, 30 points) went to the earned balance by itself,
    // once; nothing was converted into hours by itself.
    final e4 = (await db.collection('errands').doc('4').get()).data()!;
    expect(e4['pointsCredited'], true);
    expect(e4['status'], AppConstants.statusPaid);
    var me = (await db.collection('students').doc(_me).get()).data()!;
    expect(me['earnedPoints'], 30);
    expect(me['serviceHours'], 0.2);
    expect((await db.collection('hoursConversions').get()).docs, isEmpty);
    expect(find.text('Accumulated points'), findsOneWidget);
    expect(find.text('30'), findsWidgets);
    expect(find.text('0.15'), findsWidgets);
    expect(find.text('Earned points history'), findsOneWidget);
    expect(find.text('+30'), findsOneWidget);
    // Older submissions are still listed.
    expect(find.text('Earlier submissions'), findsOneWidget);
    expect(find.text('Rejected · points refunded'), findsOneWidget);

    // Convert part of it: 20 of 30 points.
    await t.ensureVisible(
      find.text('Convert Points to Community Service Hours'),
    );
    await t.tap(find.text('Convert Points to Community Service Hours'));
    await t.pumpAndSettle();
    expect(find.text('Current accumulated points'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('convertPoints')), '40');
    await t.pump();
    expect(find.text('You only have 30 points.'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('convertPoints')), '20');
    await t.pump();
    expect(find.text('0.10 hours'), findsOneWidget);
    await t.tap(find.text('Continue'));
    await t.pumpAndSettle();
    expect(
      find.text(
        'Are you sure you want to convert these points into community '
        'service hours and submit them to USG/OSA for validation?',
      ),
      findsOneWidget,
    );
    await t.tap(find.text('Confirm Conversion'));
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    me = (await db.collection('students').doc(_me).get()).data()!;
    expect(me['earnedPoints'], 10);
    final c = (await db.collection('hoursConversions').get()).docs.single;
    expect(c.data()['points'], 20);
    expect(c.data()['hours'], 0.1);
    expect(c.data()['status'], 'pending');
    expect(c.data()['uid'], _me);
    final n = await db.collection('notifications').get();
    expect(n.docs.single.data()['toUid'], _me, reason: 'receipt to runner');
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Conversion history'), findsOneWidget);
    expect(find.text('Converted and sent to USG/OSA'), findsOneWidget);
  });

  test(
    'earned points: credited once, converted once, never below zero',
    () async {
      final fs = FirestoreService.instance;
      expect(await fs.creditEarnedPoints(errandId: '4', uid: _me), isTrue);
      expect(
        await fs.creditEarnedPoints(errandId: '4', uid: _me),
        isFalse,
        reason: 'never credited twice',
      );
      expect(
        await fs.creditEarnedPoints(errandId: '2', uid: _me),
        isFalse,
        reason: 'already submitted the old way',
      );
      expect(
        await fs.creditEarnedPoints(errandId: '4', uid: 'someoneElse'),
        isFalse,
      );
      final e4 = ErrandModel.fromMap(
        (await db.collection('errands').doc('4').get()).data()!,
      );
      expect(HoursSubmission.eligible([e4], {'4': _tx('4', 30)}), isEmpty);
      expect(
        () => fs.convertPoints(uid: _me, points: 31),
        throwsA(isA<StateError>()),
      );
      expect(
        () => fs.convertPoints(uid: _me, points: 0),
        throwsA(isA<StateError>()),
      );
      await fs.convertPoints(uid: _me, points: 30);
      final me = (await db.collection('students').doc(_me).get()).data()!;
      expect(me['earnedPoints'], 0);
      expect(me['points'], 490, reason: 'spending points untouched');
      expect(
        () => fs.convertPoints(uid: _me, points: 30),
        throwsA(isA<StateError>()),
        reason: 'the same points cannot be converted twice',
      );
    },
  );

  test('conversion decisions: approve adds hours, reject returns points '
      'to the runner, each once, with an audit entry', () async {
    final fs = FirestoreService.instance;
    await fs.creditEarnedPoints(errandId: '4', uid: _me);
    final a = await fs.convertPoints(uid: _me, points: 20);
    final b = await fs.convertPoints(uid: _me, points: 10);
    expect(
      () => fs.decideConversion(id: b, adminId: 'admin1', approve: false),
      throwsA(isA<StateError>()),
      reason: 'reason required',
    );
    expect(
      await fs.decideConversion(id: a, adminId: 'admin1', approve: true),
      isTrue,
    );
    expect(
      await fs.decideConversion(
        id: a,
        adminId: 'admin1',
        approve: false,
        remarks: 'x',
      ),
      isFalse,
      reason: 'never decided twice',
    );
    expect(
      await fs.decideConversion(
        id: b,
        adminId: 'admin1',
        approve: false,
        remarks: 'Not community service',
      ),
      isTrue,
    );
    final me = (await db.collection('students').doc(_me).get()).data()!;
    expect(me['serviceHours'], closeTo(0.3, 1e-9));
    expect(me['earnedPoints'], 10, reason: 'rejected points returned');
    final req = (await db.collection('students').doc('req1').get()).data()!;
    expect(req['points'], 400, reason: 'requester is not refunded');
    final ca = (await db.collection('hoursConversions').doc(a).get()).data()!;
    expect(ca['status'], 'approved');
    expect(ca['reviewedBy'], 'admin1');
    final cb = (await db.collection('hoursConversions').doc(b).get()).data()!;
    expect(cb['status'], 'rejected');
    expect(cb['remarks'], 'Not community service');
    // Settled only when approved, once.
    expect(
      () => fs.settleConversion(id: b, adminId: 'admin1'),
      throwsA(isA<StateError>()),
    );
    expect(await fs.settleConversion(id: a, adminId: 'admin1'), isTrue);
    expect(await fs.settleConversion(id: a, adminId: 'admin1'), isFalse);
    final logs = await db.collection('adminLogs').get();
    expect(logs.docs.map((d) => d.data()['action']).toList()..sort(), [
      'approve_conversion',
      'reject_conversion',
      'settle_conversion',
    ]);
  });

  testWidgets('admin reviews a conversion and rejects it with a reason', (
    t,
  ) async {
    final fs = FirestoreService.instance;
    await fs.creditEarnedPoints(errandId: '4', uid: _me);
    final id = await fs.convertPoints(uid: _me, points: 30);
    final conv = HoursConversion.fromMap(
      (await db.collection('hoursConversions').doc(id).get()).data()!,
    );
    final errands = (await fs.errandsByIds(['4'])).values.toList();
    final data = AdminData(
      errands: errands,
      students: {
        _me: StudentModel.fromMap({
          'uid': _me,
          'fullName': 'Runner One',
          'studentId': '2024000001',
          'shareDetails': true,
        }),
      },
      tx: {'4': _tx('4', 30)},
      conversions: [conv],
      adminUid: 'admin1',
    );
    t.view.physicalSize = const Size(1400, 2000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CommunityServicePage(data: data)),
      ),
    );
    await t.pump();
    expect(find.text('Pending requests'), findsOneWidget);
    expect(find.text('Transaction ID'), findsOneWidget);
    expect(find.text(conv.reference), findsOneWidget);
    await t.tap(find.text('Review').last);
    await t.pumpAndSettle();
    expect(find.text('Review conversion'), findsOneWidget);
    expect(
      find.text("Where the runner's earned points came from"),
      findsOneWidget,
    );
    expect(find.text('E4 · Errand 4'), findsOneWidget);
    await t.tap(find.text('Reject'));
    await t.pumpAndSettle();
    expect(find.textContaining("runner's earned points"), findsWidgets);
    await t.enterText(find.byType(TextField).last, 'Not eligible');
    await t.tap(find.text('Reject').last);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final c = (await db.collection('hoursConversions').doc(id).get()).data()!;
    expect(c['status'], 'rejected');
    expect(c['remarks'], 'Not eligible');
    final me = (await db.collection('students').doc(_me).get()).data()!;
    expect(me['earnedPoints'], 30);
  });

  testWidgets('Community Service page lists pending submissions', (t) async {
    final errands = [
      _errand('2', AppConstants.statusHoursPending, submission: 'S1'),
      _errand('3', AppConstants.statusRejected),
      _errand('4', AppConstants.statusPaid),
    ];
    final data = AdminData(
      errands: errands,
      students: {
        _me: StudentModel.fromMap({
          'uid': _me,
          'fullName': 'Runner One',
          'studentId': '2024000001',
          'shareDetails': true,
        }),
      },
      tx: {
        for (final id in ['2', '3', '4']) id: _tx(id, 40),
      },
      adminUid: 'admin1',
    );
    t.view.physicalSize = const Size(1400, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(body: CommunityServicePage(data: data)),
      ),
    );
    await t.pump();
    expect(find.text('Pending requests'), findsOneWidget);
    expect(find.text('Rejected requests'), findsOneWidget);
    expect(find.text('Runners awaiting'), findsOneWidget);
    expect(find.text('Runner One'), findsOneWidget);
    expect(find.text('2024000001'), findsOneWidget);
    expect(find.text('Review'), findsNWidgets(2)); // header and row
    await t.tap(find.text('Review').last);
    await t.pumpAndSettle();
    expect(find.text('Related errands'), findsOneWidget);
    expect(find.text('Approve'), findsOneWidget);
  });

  testWidgets('Rewards history lists archived runs and counts only approved', (
    t,
  ) async {
    await _open(t, const TransactionHistoryScreen(uid: _me, initialFilter: 2));
    for (final id in ['1', '2', '3', '4']) {
      expect(find.text('Errand $id'), findsOneWidget);
    }
    expect(find.text('Approved hours'), findsOneWidget);
    expect(
      find.text('0.10'),
      findsOneWidget,
      reason: 'rejected 0.10 not counted',
    );
    expect(find.textContaining('See your points & hours'), findsOneWidget);
  });

  test('settled only after approval, once, with an audit entry', () async {
    final fs = FirestoreService.instance;
    Future<Map<String, dynamic>> doc(String c, String id) async =>
        (await db.collection(c).doc(id).get()).data()!;

    // Errand 2 is pending: cannot be settled before approval.
    expect(
      () => fs.settleHours(errandId: '2', adminId: 'admin1'),
      throwsA(isA<StateError>()),
    );
    // Errand 3 was rejected: cannot be settled.
    expect(
      () => fs.settleHours(errandId: '3', adminId: 'admin1'),
      throwsA(isA<StateError>()),
    );
    await fs.decideHours(errandId: '2', adminId: 'admin1', approve: true);
    final hours = (await doc('students', _me))['serviceHours'];
    final points = (await doc('students', 'req1'))['points'];
    expect(
      await fs.settleSubmission(
        errandIds: ['2'],
        adminId: 'admin1',
        remark: 'Recorded by OSA',
      ),
      1,
    );
    final e = await doc('errands', '2');
    expect(e['status'], AppConstants.statusApproved, reason: 'stays approved');
    expect(e['hoursSettledBy'], 'admin1');
    expect(e['hoursSettledAt'], isA<int>());
    expect(e['hoursSettlementRemark'], 'Recorded by OSA');
    final log = await doc('adminLogs', e['hoursSettleLogId']);
    expect(log['action'], 'settle_hours');
    // Settling moves no hours or points, and only happens once.
    expect((await doc('students', _me))['serviceHours'], hours);
    expect((await doc('students', 'req1'))['points'], points);
    expect(
      await fs.settleHours(errandId: '2', adminId: 'admin2', remark: 'x'),
      isFalse,
    );
    expect((await doc('errands', '2'))['hoursSettledBy'], 'admin1');
    // The expense-settlement fields of cancelled errands are untouched.
    expect(e.containsKey('settlementStatus'), isFalse);
  });

  test('a submission is settled when all its approved errands are', () {
    ErrandModel settled(ErrandModel e) => ErrandModel.fromMap({
      ...e.toMap(),
      'hoursSubmissionId': e.hoursSubmissionId,
      'hoursSettledAt': _now,
    });
    final a = _errand('1', AppConstants.statusApproved, submission: 'S');
    final b = _errand('2', AppConstants.statusApproved, submission: 'S');
    final tx = {'1': _tx('1', 100), '2': _tx('2', 100)};
    HoursSubmission one(List<ErrandModel> l) =>
        HoursSubmission.group(l, tx).single;
    expect(one([a, b]).status, SubmissionStatus.approved);
    expect(one([settled(a), b]).status, SubmissionStatus.approved);
    expect(one([settled(a), b]).unsettledApprovedIds, ['2']);
    expect(one([settled(a), settled(b)]).status, SubmissionStatus.settled);
    expect(one([settled(a), settled(b)]).countsAsApproved, isTrue);
  });

  testWidgets('student sees Settled with its processing history', (t) async {
    await db.collection('errands').doc('1').update({
      'hoursSettledBy': 'admin1',
      'hoursSettledAt': _now,
      'hoursSettlementRemark': 'Recorded in the school system',
    });
    await _open(t, const PointsHoursScreen(uid: _me));
    expect(find.text('Settled'), findsOneWidget);
    expect(
      find.text('Settled: official school processing completed'),
      findsOneWidget,
    );
    expect(
      find.textContaining('Recorded in the school system'),
      findsOneWidget,
    );
    expect(find.textContaining('Officially settled: 0.10'), findsOneWidget);
  });

  testWidgets('admin marks an approved submission as settled', (t) async {
    final fs = FirestoreService.instance;
    await fs.decideHours(errandId: '2', adminId: 'admin1', approve: true);
    final errands = (await fs.errandsByIds(['1', '2', '3', '4'])).values;
    final data = AdminData(
      errands: errands.toList(),
      students: {
        _me: StudentModel.fromMap({
          'uid': _me,
          'fullName': 'Runner One',
          'studentId': '2024000001',
          'shareDetails': true,
        }),
      },
      tx: {
        for (final id in ['1', '2', '3', '4']) id: _tx(id, 20),
      },
      adminUid: 'admin1',
    );
    final sub = HoursSubmission.group(
      data.errands,
      data.tx,
    ).firstWhere((x) => x.id == '2');
    expect(sub.status, SubmissionStatus.approved);
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => Navigator.push(
                  c,
                  MaterialPageRoute(
                    builder: (_) => SubmissionReviewScreen(
                      submission: HoursItem.submission(sub),
                      data: data,
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.text('Processing history'), findsOneWidget);
    expect(find.text('Approve'), findsNothing, reason: 'already decided');
    await t.tap(find.text('Mark as settled'));
    await t.pumpAndSettle();
    expect(find.textContaining('officially settled?'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'Recorded by OSA');
    await t.tap(find.text('Mark as settled').last);
    for (var i = 0; i < 10; i++) {
      await t.pump(const Duration(milliseconds: 100));
    }
    final e = (await db.collection('errands').doc('2').get()).data()!;
    expect(e['hoursSettledBy'], 'admin1');
    expect(e['hoursSettlementRemark'], 'Recorded by OSA');
    final n = await db.collection('notifications').get();
    expect(
      n.docs.map((d) => d.data()['title']),
      contains('Community service hours settled'),
    );
  });

  testWidgets('a rejected submission offers no settle action', (t) async {
    final errands = (await FirestoreService.instance.errandsByIds(['3'])).values
        .toList();
    final data = AdminData(
      errands: errands,
      students: const {},
      tx: {'3': _tx('3', 10)},
      adminUid: 'admin1',
    );
    final sub = HoursSubmission.group(data.errands, data.tx).single;
    t.view.physicalSize = const Size(1200, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        home: SubmissionReviewScreen(
          submission: HoursItem.submission(sub),
          data: data,
        ),
      ),
    );
    await t.pump();
    expect(find.text('Rejected'), findsWidgets);
    expect(find.text('Mark as settled'), findsNothing);
    expect(find.text('Approve'), findsNothing);
  });

  test('abuse flags: repeated payer, paying each other, own errand', () {
    TransactionModel tx(String id, String req, String run, int pts) =>
        TransactionModel(
          id: id,
          errandId: id,
          requesterId: req,
          runnerId: run,
          itemCost: 0,
          serviceFee: pts,
          itemPayMethod: AppConstants.payPoints,
          feePayMethod: AppConstants.payPoints,
          pointsToRunner: pts,
          hoursEarned: pts / 200,
          createdAt: _now,
        );
    HoursSubmission sub(TransactionModel t) => HoursSubmission(
      t.errandId,
      t.runnerId,
      [(_errand(t.errandId, AppConstants.statusHoursPending), t)],
    );
    final clean = tx('1', 'reqA', _me, 20);
    expect(sub(clean).abuseFlags([clean]), isEmpty);
    final repeated = [
      for (final i in [1, 2, 3]) tx('$i', 'reqA', _me, 20),
    ];
    expect(
      sub(repeated.first).abuseFlags(repeated).single,
      contains('3 times'),
    );
    final mutual = [clean, tx('9', _me, 'reqA', 20)];
    expect(sub(clean).abuseFlags(mutual).single, contains('each other'));
    final cash = [clean, tx('8', _me, 'reqA', 0)];
    expect(sub(clean).abuseFlags(cash), isEmpty, reason: 'cash ignored');
  });

  testWidgets('approve all skips flagged; settle all settles approved', (
    t,
  ) async {
    final fs = FirestoreService.instance;
    // Errand 4 (paid by req1) and errand 5 (runner and requester pay each
    // other: flagged) are submitted.
    await db
        .collection('errands')
        .doc('5')
        .set(_errand('5', AppConstants.statusPaid).toMap());
    final t5 = TransactionModel(
      id: '5',
      errandId: '5',
      requesterId: 'req2',
      runnerId: _me,
      itemCost: 10,
      serviceFee: 10,
      itemPayMethod: AppConstants.payPoints,
      feePayMethod: AppConstants.payPoints,
      pointsToRunner: 20,
      hoursEarned: 0.1,
      createdAt: _now,
    );
    final back = TransactionModel(
      id: '6',
      errandId: '6',
      requesterId: _me,
      runnerId: 'req2',
      itemCost: 10,
      serviceFee: 10,
      itemPayMethod: AppConstants.payPoints,
      feePayMethod: AppConstants.payPoints,
      pointsToRunner: 20,
      hoursEarned: 0.1,
      createdAt: _now,
    );
    await db.collection('transactions').doc('5').set(t5.toMap());
    await fs.submitHours('4');
    await fs.submitHours('5');
    Future<AdminData> load() async => AdminData(
      errands: (await fs.errandsByIds(['1', '2', '3', '4', '5'])).values
          .toList(),
      students: const {},
      tx: {
        // A different requester for each, so only errand 5 is flagged.
        for (final (id, pts) in [('1', 20), ('2', 20), ('3', 10), ('4', 30)])
          id: TransactionModel.fromMap({
            ..._tx(id, pts).toMap(),
            'requesterId': 'r$id',
          }),
        '5': t5,
        '6': back,
      },
      adminUid: 'admin1',
    );
    t.view.physicalSize = const Size(1400, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    Future<void> show() async {
      final data = await t.runAsync(load);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: CommunityServicePage(data: data!)),
        ),
      );
      await t.pump();
    }

    await show();
    // Pending: 2 (old submission) + 4 clean; 5 flagged.
    expect(find.text('Approve all unflagged (2)'), findsOneWidget);
    expect(find.text('1 flagged: review one by one'), findsOneWidget);
    await t.tap(find.text('Approve all unflagged (2)'));
    await t.pumpAndSettle();
    await t.tap(find.text('Approve all'));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }
    Future<String> status(String id) async =>
        (await db.collection('errands').doc(id).get()).data()!['status'];
    expect(await status('2'), AppConstants.statusApproved);
    expect(await status('4'), AppConstants.statusApproved);
    expect(
      await status('5'),
      AppConstants.statusHoursPending,
      reason: 'flagged submission left for manual review',
    );

    await show();
    // Approved and not settled: 1 (seeded), 2 and 4.
    expect(find.text('Settle all approved (3)'), findsOneWidget);
    await t.tap(find.text('Settle all approved (3)'));
    await t.pumpAndSettle();
    expect(find.textContaining('these 3 community service'), findsOneWidget);
    await t.tap(find.text('Mark as settled'));
    for (var i = 0; i < 20; i++) {
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }
    for (final id in ['1', '2', '4']) {
      final e = (await db.collection('errands').doc(id).get()).data()!;
      expect(e['hoursSettledBy'], 'admin1', reason: 'errand $id settled');
    }
    expect(
      (await db.collection('errands').doc('5').get()).data()!['hoursSettledAt'],
      isNull,
    );
  });
}
