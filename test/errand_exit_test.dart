// Leaving accepted / overdue errands and archiving finished ones, against
// an in-memory Firestore. The same conditions are enforced server-side by
// firestore.rules (tool/rules_test.py, "leaving an accepted / overdue
// errand" and "hide" cases).
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/models/student_model.dart';
import 'package:my_app/screens/errands/errand_exit_cards.dart';
import 'package:my_app/screens/student/my_errands_tab.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/services/push_service.dart';
import 'package:my_app/services/social_service.dart';
import 'package:my_app/utils/app_constants.dart';

const _min = 60000;
int get _now => DateTime.now().millisecondsSinceEpoch;

ErrandModel _errand({
  String id = 'e1',
  String status = AppConstants.statusAccepted,
  String? runnerId = 'run',
  int? deadlineAt,
  bool hasReceipt = false,
  int? actualCost,
  String? cancelRequestedBy,
  String cancelRequestReason = '',
  List<String> hiddenBy = const [],
  String cancelReason = '',
  String? cancelledBy,
}) => ErrandModel(
  id: id,
  number: 'E1011',
  requesterId: 'req',
  runnerId: runnerId,
  category: AppConstants.catFood,
  title: 'chimken',
  details: '1 chicken meal',
  pickup: 'Canteen',
  dropoff: 'Library',
  itemCost: 100,
  spendLimit: 500,
  serviceFee: 10,
  receiptRequired: true,
  hasReceipt: hasReceipt,
  actualCost: actualCost,
  urgency: AppConstants.urgencyNow,
  timeLimitMinutes: 30,
  deadlineAt: deadlineAt ?? _now + 30 * _min,
  status: status,
  createdAt: _now - 60 * _min,
  cancelRequestedBy: cancelRequestedBy,
  cancelRequestReason: cancelRequestReason,
  hiddenBy: hiddenBy,
  cancelReason: cancelReason,
  cancelledBy: cancelledBy,
);

const _requester = StudentModel(
  uid: 'req',
  studentId: '2024123456',
  fullName: 'Maya Santos',
  program: 'BSIT',
  yearLevel: '3rd Year',
  validationStatus: AppConstants.validationApproved,
  createdAt: 0,
);

void main() {
  late FakeFirebaseFirestore db;
  final fs = FirestoreService.instance;

  setUp(() {
    db = FakeFirebaseFirestore();
    FirestoreService.testDb = db;
    SocialService.testDb = db;
    PushService.debugSend = (_) async {};
  });

  Future<void> seed(ErrandModel e) =>
      db.collection('errands').doc(e.id).set(e.toMap());
  Future<ErrandModel> get(String id) async => ErrandModel.fromMap({
    ...(await db.collection('errands').doc(id).get()).data()!,
    'id': id,
  });
  Future<List<Map<String, dynamic>>> notifs() async =>
      (await db.collection('notifications').get()).docs
          .map((d) => d.data())
          .toList();

  group('runner releases an errand', () {
    test('before buying: cancelled, kept, runner is free again', () async {
      await seed(_errand(status: AppConstants.statusInProgress));
      await fs.releaseErrand('e1', 'run', 'Got sick');
      final e = await get('e1');
      expect(e.status, AppConstants.statusCancelled);
      expect(e.cancelledBy, 'run');
      expect(e.cancelReason, 'Runner released the errand: Got sick');
      expect(e.runnerId, 'run', reason: 'history keeps who ran it');
      expect(e.isRunning, isFalse, reason: 'no longer blocks accepting');
    });

    test('not after a purchase was recorded', () async {
      await seed(_errand(hasReceipt: true));
      expect(
        () => fs.releaseErrand('e1', 'run', 'x'),
        throwsA(isA<StateError>()),
      );
      expect((await get('e1')).status, AppConstants.statusAccepted);
    });

    test('only the assigned runner, and a reason is required', () async {
      await seed(_errand());
      expect(() => fs.releaseErrand('e1', 'req', 'x'), throwsStateError);
      expect(() => fs.releaseErrand('e1', 'run', '  '), throwsStateError);
    });

    test('a second release (stale screen) gets a clear message', () async {
      await seed(_errand());
      await fs.releaseErrand('e1', 'run', 'x');
      await expectLater(
        fs.releaseErrand('e1', 'run', 'x'),
        throwsA(predicate((e) => '$e'.contains('already cancelled'))),
      );
    });
  });

  group('requester cancels an overdue errand', () {
    test('not before the grace period', () async {
      await seed(_errand(deadlineAt: _now - 5 * _min));
      expect((await get('e1')).isOverdue, isTrue);
      expect(() => fs.cancelOverdue('e1', 'req', 'Late'), throwsStateError);
    });

    test('after the grace period, nothing bought: cancelled', () async {
      await seed(_errand(deadlineAt: _now - 20 * _min));
      await fs.cancelOverdue('e1', 'req', 'Runner not answering');
      final e = await get('e1');
      expect(e.status, AppConstants.statusCancelled);
      expect(e.cancelledBy, 'req');
    });

    test('not after the runner bought items', () async {
      await seed(
        _errand(
          status: AppConstants.statusAwaiting,
          deadlineAt: _now - 60 * _min,
          hasReceipt: true,
          actualCost: 110,
        ),
      );
      expect(() => fs.cancelOverdue('e1', 'req', 'x'), throwsStateError);
    });
  });

  group('cancellation by agreement', () {
    test('ask, no duplicates, other side approves', () async {
      await seed(
        _errand(status: AppConstants.statusAwaiting, hasReceipt: true),
      );
      await fs.requestCancel('e1', 'run', 'Shop closed');
      var e = await get('e1');
      expect(e.cancelRequestedBy, 'run');
      expect(e.status, AppConstants.statusAwaiting);
      expect(() => fs.requestCancel('e1', 'req', 'x'), throwsStateError);
      expect(() => fs.requestCancel('e1', 'run', 'x'), throwsStateError);
      expect(
        () => fs.answerCancel('e1', 'run', approve: true),
        throwsStateError,
        reason: 'cannot approve your own request',
      );
      await fs.answerCancel('e1', 'req', approve: true);
      e = await get('e1');
      expect(e.status, AppConstants.statusCancelled);
      expect(e.cancelReason, 'Cancelled by agreement: Shop closed');
      expect(e.cancelledBy, 'req');
    });

    test('decline keeps the errand going', () async {
      await seed(_errand(cancelRequestedBy: 'req', cancelRequestReason: 'x'));
      await fs.answerCancel('e1', 'run', approve: false);
      final e = await get('e1');
      expect(e.cancelRequestedBy, isNull);
      expect(e.status, AppConstants.statusAccepted);
    });

    test('outsiders cannot ask or answer', () async {
      await seed(_errand(cancelRequestedBy: 'req', cancelRequestReason: 'x'));
      expect(
        () => fs.answerCancel('e1', 'eve', approve: true),
        throwsStateError,
      );
      expect(() => fs.requestCancel('e1', 'eve', 'x'), throwsStateError);
    });

    test('a cancelled errand cannot be accepted', () async {
      await seed(_errand(status: AppConstants.statusCancelled, runnerId: null));
      expect(() => fs.acceptErrand('e1', 'run2'), throwsStateError);
      expect((await get('e1')).isOpen, isFalse);
    });
  });

  group('remove from my list (archive)', () {
    test('hide and restore only change this person', () async {
      await seed(_errand(status: AppConstants.statusCancelled));
      await fs.setHidden('e1', 'req', hidden: true);
      await fs.setHidden('e1', 'run', hidden: true);
      var e = await get('e1');
      expect(e.hiddenBy, unorderedEquals(['req', 'run']));
      await fs.setHidden('e1', 'req', hidden: false);
      e = await get('e1');
      expect(e.hiddenBy, ['run']);
      expect(e.status, AppConstants.statusCancelled, reason: 'record kept');
    });

    test('archived expired errand no longer needs recovery', () async {
      final e = _errand(
        status: AppConstants.statusExpired,
        runnerId: null,
        deadlineAt: _now - _min,
        hiddenBy: ['req'],
      );
      expect(e.needsRecovery, isFalse);
      expect(e.canHide, isTrue);
    });

    test('transactions stay when a completed errand is archived', () async {
      await seed(_errand(status: AppConstants.statusFulfilled));
      await db.collection('transactions').doc('e1').set({'errandId': 'e1'});
      await fs.setHidden('e1', 'req', hidden: true);
      expect(
        (await db.collection('transactions').doc('e1').get()).exists,
        isTrue,
      );
      expect((await db.collection('errands').doc('e1').get()).exists, isTrue);
    });
  });

  group('screens', () {
    Future<void> phone(WidgetTester t) async {
      t.view.physicalSize = const Size(390, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
    }

    Widget host(Widget child) => MaterialApp(
      home: Scaffold(body: SingleChildScrollView(child: child)),
    );

    Finder inDialog(String text) => find.descendant(
      of: find.byType(AlertDialog),
      matching: find.text(text),
    );

    testWidgets('runner releases from the card; requester is notified', (
      t,
    ) async {
      await phone(t);
      final e = _errand(
        status: AppConstants.statusInProgress,
        deadlineAt: _now - 2 * _min,
      );
      await seed(e);
      await t.pumpWidget(host(RunningErrandExitCard(errand: e, uid: 'run')));
      expect(find.textContaining('Overdue'), findsOne);
      await t.tap(find.text('Release errand'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Canteen closed');
      await t.tap(inDialog('Release errand'));
      await t.pumpAndSettle();
      expect((await get('e1')).status, AppConstants.statusCancelled);
      final n = await notifs();
      expect(n.single['toUid'], 'req');
      expect(n.single['title'], 'Your runner released E1011');
      expect(find.textContaining('accept another errand now'), findsOne);
    });

    testWidgets('requester, overdue within grace: request, not cancel', (
      t,
    ) async {
      await phone(t);
      final e = _errand(deadlineAt: _now - 5 * _min);
      await t.pumpWidget(host(RunningErrandExitCard(errand: e, uid: 'req')));
      expect(find.text('Cancel overdue errand'), findsNothing);
      expect(find.text('Request cancellation'), findsOne);
      expect(find.textContaining('cancel on your own after'), findsOne);
    });

    testWidgets('requester, past grace: cancels the overdue errand', (t) async {
      await phone(t);
      final e = _errand(deadlineAt: _now - 30 * _min);
      await seed(e);
      await t.pumpWidget(host(RunningErrandExitCard(errand: e, uid: 'req')));
      await t.tap(find.text('Cancel overdue errand'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Runner not answering');
      await t.tap(inDialog('Cancel errand'));
      await t.pumpAndSettle();
      expect((await get('e1')).status, AppConstants.statusCancelled);
      expect((await notifs()).single['toUid'], 'run');
    });

    testWidgets('items bought: only a request is offered', (t) async {
      await phone(t);
      final e = _errand(status: AppConstants.statusAwaiting, hasReceipt: true);
      await t.pumpWidget(host(RunningErrandExitCard(errand: e, uid: 'run')));
      expect(find.text('Release errand'), findsNothing);
      expect(find.textContaining('both of you to agree'), findsOne);
    });

    testWidgets('other side sees the request and approves it', (t) async {
      await phone(t);
      final e = _errand(
        status: AppConstants.statusAwaiting,
        hasReceipt: true,
        cancelRequestedBy: 'run',
        cancelRequestReason: 'Shop closed',
      );
      await seed(e);
      await t.pumpWidget(host(RunningErrandExitCard(errand: e, uid: 'req')));
      expect(find.textContaining('asked to cancel: "Shop closed"'), findsOne);
      await t.tap(find.text('Approve cancellation'));
      await t.pumpAndSettle();
      await t.tap(inDialog('Approve cancellation'));
      await t.pumpAndSettle();
      expect((await get('e1')).status, AppConstants.statusCancelled);
    });

    testWidgets('the asker sees only "Withdraw request"', (t) async {
      await phone(t);
      final e = _errand(cancelRequestedBy: 'run', cancelRequestReason: 'x');
      await t.pumpWidget(host(RunningErrandExitCard(errand: e, uid: 'run')));
      expect(find.text('Withdraw request'), findsOne);
      expect(find.text('Approve cancellation'), findsNothing);
    });

    testWidgets('cancelled: requester can repost, runner goes back', (t) async {
      await phone(t);
      final e = _errand(
        status: AppConstants.statusCancelled,
        cancelReason: 'Runner released the errand: sick',
        cancelledBy: 'run',
      );
      await t.pumpWidget(
        host(CancelledErrandCard(errand: e, uid: 'req', student: _requester)),
      );
      expect(find.textContaining('Cancelled by the runner'), findsOne);
      expect(find.text('Repost errand'), findsOne);
      await t.pumpWidget(host(CancelledErrandCard(errand: e, uid: 'run')));
      expect(find.text('Back to runner feed'), findsOne);
      expect(find.text('Repost errand'), findsNothing);
    });

    testWidgets('remove from my list asks first, then archives', (t) async {
      await phone(t);
      final e = _errand(status: AppConstants.statusCancelled);
      await seed(e);
      await t.pumpWidget(host(HideErrandTile(errand: e, uid: 'req')));
      await t.tap(find.text('Remove from my list'));
      await t.pumpAndSettle();
      expect(find.text('Remove E1011 from your list?'), findsOne);
      await t.tap(inDialog('Remove from list'));
      await t.pumpAndSettle();
      expect((await get('e1')).hiddenBy, ['req']);
    });

    testWidgets('My Errands: archived errands only under Archived', (t) async {
      t.view.physicalSize = const Size(1200, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await seed(
        _errand(
          id: 'a',
          status: AppConstants.statusCancelled,
          hiddenBy: ['req'],
        ),
      );
      await seed(_errand(id: 'b', status: AppConstants.statusCancelled));
      await t.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: MyErrandsTab(student: _requester, runnerMode: false),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Cancelled (1)'), findsOne);
      expect(find.text('Archived (1)'), findsOne);
    });
  });
}
