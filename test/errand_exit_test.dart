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
  int? cancelRequestedAt,
  int? cancelEscalatedAt,
  String? cancelEscalation,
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
  cancelRequestedAt:
      cancelRequestedAt ?? (cancelRequestedBy == null ? null : _now),
  cancelEscalatedAt: cancelEscalatedAt,
  cancelEscalation: cancelEscalation,
  cancelEscalatedBy: cancelEscalatedAt == null ? null : 'system',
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

  // toMap() leaves out the fields only their own steps write.
  Future<void> seed(ErrandModel e) => db.collection('errands').doc(e.id).set({
    ...e.toMap(),
    'cancelEscalatedAt': e.cancelEscalatedAt,
    'cancelEscalation': e.cancelEscalation,
    'cancelEscalatedBy': e.cancelEscalatedBy,
  });
  Future<List<Map<String, dynamic>>> logs() async =>
      (await db.collection('adminLogs').get()).docs
          .map((d) => d.data())
          .toList();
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
    test('ask, no duplicates, other side approves (nothing bought)', () async {
      await seed(_errand(status: AppConstants.statusInProgress));
      await fs.requestCancel('e1', 'req', 'Changed my mind');
      var e = await get('e1');
      expect(e.cancelRequestedBy, 'req');
      expect(e.cancelReplyBy, e.cancelRequestedAt! + 30 * _min);
      expect(() => fs.requestCancel('e1', 'req', 'x'), throwsStateError);
      expect(() => fs.requestCancel('e1', 'run', 'x'), throwsStateError);
      expect(
        () => fs.answerCancel('e1', 'req', approve: true),
        throwsStateError,
        reason: 'cannot approve your own request',
      );
      expect(
        await fs.answerCancel('e1', 'run', approve: true),
        CancelAnswer.cancelled,
      );
      e = await get('e1');
      expect(e.status, AppConstants.statusCancelled);
      expect(e.cancelReason, 'Cancelled by agreement: Changed my mind');
      expect(e.cancelledBy, 'run');
      expect(e.isRunning, isFalse, reason: 'runner is free right away');
    });

    test('money spent: agreeing cancels the delivery; expense pending; '
        'the same runner accepts a new errand', () async {
      // The E1023 case: accepted, overdue, ₱100 spent, requester asks.
      await seed(
        _errand(
          status: AppConstants.statusPosted,
          runnerId: null,
          deadlineAt: _now + 30 * _min,
        ),
      );
      await fs.acceptErrand('e1', 'run');
      await db.collection('errands').doc('e1').update({
        'status': AppConstants.statusAwaiting,
        'hasReceipt': true,
        'actualCost': 100,
        'deadlineAt': _now - 60 * _min,
      });
      await fs.requestCancel('e1', 'req', 'dfxf');
      // Blocked while it is genuinely running.
      await seed(
        _errand(id: 'e2', status: AppConstants.statusPosted, runnerId: null),
      );
      expect(() => fs.acceptErrand('e2', 'run'), throwsStateError);
      expect((await get('e2')).runnerId, isNull);

      expect(
        await fs.answerCancel('e1', 'run', approve: true),
        CancelAnswer.cancelledExpensePending,
      );
      final e = await get('e1');
      expect(e.status, AppConstants.statusCancelled);
      expect(e.isRunning, isFalse);
      expect(e.settlementPending, isTrue);
      expect(e.cancelReason, 'Cancelled by agreement: dfxf');
      expect(e.actualCost, 100, reason: 'expense kept');
      expect(e.hasReceipt, isTrue, reason: 'receipt kept');
      expect(e.runnerId, 'run', reason: 'history keeps the runner');

      // Same runner, straight away, no other change needed.
      await fs.acceptErrand('e2', 'run');
      final e2 = await get('e2');
      expect(e2.runnerId, 'run');
      expect(e2.status, AppConstants.statusAccepted);
      final lock = (await db.collection('runnerActive').doc('run').get())
          .data()!;
      expect(lock['errandId'], 'e2');

      // USG/OSA settle the expense later; the delivery stays cancelled.
      await fs.settleExpense(
        'e1',
        adminId: 'admin1',
        note: 'Requester pays the runner P100 in cash',
      );
      final s = await get('e1');
      expect(s.settlementStatus, 'settled');
      expect(s.status, AppConstants.statusCancelled);
      expect(s.actualCost, 100);
      expect((await logs()).single['action'], 'settle_expense');
      expect(
        () => fs.settleExpense('e1', adminId: 'admin1', note: 'again'),
        throwsStateError,
      );
    });

    test(
      'older agreed case (sent to USG/OSA) can be finished by either',
      () async {
        await seed(
          _errand(
            status: AppConstants.statusAwaiting,
            hasReceipt: true,
            actualCost: 100,
            cancelRequestedBy: 'req',
            cancelRequestReason: 'dfxf',
            cancelEscalatedAt: _now - 30 * _min,
            cancelEscalation: 'agreed_after_purchase',
          ),
        );
        await db.collection('errands').doc('e1').update({
          'cancelAgreedBy': 'run',
        });
        expect((await get('e1')).agreedAwaitingFinish, isTrue);
        expect(() => fs.finishAgreedCancel('e1', 'eve'), throwsStateError);
        await fs.finishAgreedCancel('e1', 'run');
        final e = await get('e1');
        expect(e.status, AppConstants.statusCancelled);
        expect(e.settlementPending, isTrue);
      },
    );

    test('no-answer case is not cancelled by finishing', () async {
      await seed(
        _errand(
          status: AppConstants.statusAwaiting,
          hasReceipt: true,
          actualCost: 100,
          cancelRequestedBy: 'run',
          cancelRequestReason: 'x',
          cancelEscalatedAt: _now,
          cancelEscalation: 'no_response',
        ),
      );
      expect(() => fs.finishAgreedCancel('e1', 'run'), throwsStateError);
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

  group('one errand at a time (server lock)', () {
    Future<void> open(String id) => seed(
      _errand(id: id, status: AppConstants.statusPosted, runnerId: null),
    );

    test('two runners, one errand: only the first wins', () async {
      await open('e1');
      await fs.acceptErrand('e1', 'run');
      expect(() => fs.acceptErrand('e1', 'run2'), throwsStateError);
      expect((await get('e1')).runnerId, 'run');
    });

    test('accept with a time limit: normal accept goes through', () async {
      await open('e1');
      await fs.acceptErrandOrTimeout('e1', 'run');
      expect((await get('e1')).runnerId, 'run');
      expect(
        (await db.collection('runnerActive').doc('run').get())
            .data()?['errandId'],
        'e1',
      );
    });

    test('time limit hit: the server state decides, never a spinner', () async {
      await open('e1');
      // Zero wait: whether or not the limit fires first, the errand ends up
      // accepted and the call reports success.
      await fs.acceptErrandOrTimeout('e1', 'run', wait: Duration.zero);
      expect((await get('e1')).runnerId, 'run');
      // Someone else already has it: a clear error, not a hang.
      await expectLater(
        fs.acceptErrandOrTimeout('e1', 'run2', wait: Duration.zero),
        throwsStateError,
      );
      expect((await get('e1')).runnerId, 'run');
    });

    test('a double tap does not accept twice', () async {
      await open('e1');
      await fs.acceptErrand('e1', 'run');
      expect(() => fs.acceptErrand('e1', 'run'), throwsStateError);
    });

    test('an old lock never blocks: completed, released, deleted', () async {
      for (final end in ['handed_off', 'cancelled', 'deleted']) {
        await open('a');
        await open('b');
        await fs.acceptErrand('a', 'run');
        if (end == 'deleted') {
          await db.collection('errands').doc('a').delete();
        } else {
          await db.collection('errands').doc('a').update({'status': end});
        }
        await fs.acceptErrand('b', 'run');
        expect((await get('b')).runnerId, 'run', reason: end);
        await db.collection('errands').doc('b').delete();
      }
    });

    test('a running errand still blocks, with a clear message', () async {
      await open('a');
      await open('b');
      await fs.acceptErrand('a', 'run');
      await expectLater(
        fs.acceptErrand('b', 'run'),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Finish or cancel EA'.substring(0, 16)),
          ),
        ),
      );
    });
  });

  group('no answer within 30 minutes: USG/OSA', () {
    ErrandModel stuck({int askedMinAgo = 31, int? escalatedAt}) => _errand(
      status: AppConstants.statusAwaiting,
      hasReceipt: true,
      actualCost: 12,
      deadlineAt: _now - 60 * _min,
      cancelRequestedBy: 'run',
      cancelRequestReason: 'ass',
      cancelRequestedAt: _now - askedMinAgo * _min,
      cancelEscalatedAt: escalatedAt,
      cancelEscalation: escalatedAt == null ? null : 'no_response',
    );

    test('not before the reply deadline', () async {
      await seed(stuck(askedMinAgo: 10));
      expect(() => fs.escalateCancel('e1', 'run'), throwsStateError);
      expect((await get('e1')).isEscalated, isFalse);
    });

    test('either side sends it after 30 minutes; outsiders cannot', () async {
      await seed(stuck());
      expect(() => fs.escalateCancel('e1', 'eve'), throwsStateError);
      await fs.escalateCancel('e1', 'run');
      final e = await get('e1');
      expect(e.isEscalated, isTrue);
      expect(e.cancelEscalatedBy, 'run');
      expect(e.cancelEscalation, 'no_response');
      expect(e.status, AppConstants.statusAwaiting, reason: 'not cancelled');
      expect(() => fs.escalateCancel('e1', 'req'), throwsStateError);
    });

    test('once escalated the silent side cannot just decline', () async {
      await seed(stuck(escalatedAt: _now));
      expect(
        () => fs.answerCancel('e1', 'req', approve: false),
        throwsStateError,
      );
      expect((await get('e1')).isEscalated, isTrue);
    });

    test('the asker can still withdraw; escalation is cleared', () async {
      await seed(stuck(escalatedAt: _now));
      expect(
        await fs.answerCancel('e1', 'run', approve: false),
        CancelAnswer.withdrawn,
      );
      final e = await get('e1');
      expect(e.cancelRequestedBy, isNull);
      expect(e.cancelEscalatedAt, isNull);
      expect(e.status, AppConstants.statusAwaiting);
    });

    test('admin cancels: runner freed, requester can repost, logged', () async {
      await seed(stuck(escalatedAt: _now));
      await fs.resolveCancel(
        'e1',
        adminId: 'admin1',
        outcome: 'cancelled',
        note: 'Requester pays P12 for the items',
      );
      final e = await get('e1');
      expect(e.status, AppConstants.statusCancelled);
      expect(e.cancelledByAdmin, isTrue);
      expect(
        e.cancelReason,
        'Cancelled by USG/OSA: Requester pays P12 for the items',
      );
      expect(e.isRunning, isFalse, reason: 'runner can accept again');
      expect(e.actualCost, 12);
      expect(e.hasReceipt, isTrue);
      expect(e.runnerId, 'run');
      expect(e.cancelRequestReason, 'ass', reason: 'history kept');
      final log = (await logs()).single;
      expect(log['action'], 'resolve_cancel');
      expect(log['adminId'], 'admin1');
      expect(log['targetId'], 'e1');
      expect(
        (await db.collection('errands').doc('e1').get())
            .data()!['cancelResolutionLogId'],
        isNotEmpty,
      );

      // The runner takes another errand right away.
      await seed(
        _errand(id: 'e2', status: AppConstants.statusPosted, runnerId: null),
      );
      await fs.acceptErrand('e2', 'run');
      expect((await get('e2')).runnerId, 'run');
    });

    test('admin lets it continue: request closed', () async {
      await seed(stuck(escalatedAt: _now));
      await fs.resolveCancel(
        'e1',
        adminId: 'admin1',
        outcome: 'continue',
        note: 'Runner will deliver today',
      );
      final e = await get('e1');
      expect(e.status, AppConstants.statusAwaiting);
      expect(e.cancelRequestedBy, isNull);
      expect(e.isEscalated, isFalse);
      expect(e.cancelResolution, 'continue');
    });

    test('admin marks it completed: requester then pays', () async {
      await seed(stuck(escalatedAt: _now));
      await fs.resolveCancel(
        'e1',
        adminId: 'admin1',
        outcome: 'completed',
        note: 'Items were delivered',
      );
      expect((await get('e1')).status, AppConstants.statusHandedOff);
    });

    test('admin cannot settle a request that was not sent to them', () async {
      await seed(stuck(askedMinAgo: 5));
      expect(
        () => fs.resolveCancel(
          'e1',
          adminId: 'admin1',
          outcome: 'cancelled',
          note: 'x',
        ),
        throwsStateError,
      );
      expect(
        () => fs.resolveCancel(
          'e1',
          adminId: 'admin1',
          outcome: 'cancelled',
          note: ' ',
        ),
        throwsStateError,
      );
      expect((await logs()), isEmpty);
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
      expect(find.textContaining('USG/OSA settle the expense'), findsOne);
    });

    testWidgets('other side sees the request and approves it', (t) async {
      await phone(t);
      final e = _errand(
        cancelRequestedBy: 'run',
        cancelRequestReason: 'Shop closed',
      );
      await seed(e);
      await t.pumpWidget(host(RunningErrandExitCard(errand: e, uid: 'req')));
      expect(find.textContaining('asked to cancel: "Shop closed"'), findsOne);
      expect(find.textContaining('Please answer by'), findsOne);
      await t.tap(find.text('Approve cancellation'));
      await t.pumpAndSettle();
      await t.tap(inDialog('Approve cancellation'));
      await t.pumpAndSettle();
      expect((await get('e1')).status, AppConstants.statusCancelled);
      expect((await notifs()).single['toUid'], 'run');
    });

    testWidgets('money spent: agreeing cancels now, expense to settle', (
      t,
    ) async {
      await phone(t);
      final e = _errand(
        status: AppConstants.statusAwaiting,
        hasReceipt: true,
        actualCost: 110,
        cancelRequestedBy: 'run',
        cancelRequestReason: 'Shop closed',
      );
      await seed(e);
      await t.pumpWidget(host(RunningErrandExitCard(errand: e, uid: 'req')));
      expect(find.text('Approve cancellation'), findsNothing);
      await t.tap(find.text('Agree to cancel'));
      await t.pumpAndSettle();
      expect(find.textContaining('runner is free'), findsOne);
      await t.tap(inDialog('Agree to cancel'));
      await t.pumpAndSettle();
      final after = await get('e1');
      expect(after.status, AppConstants.statusCancelled);
      expect(after.settlementPending, isTrue);
      expect(find.textContaining('USG/OSA will settle'), findsOne);
      expect((await notifs()).single['toUid'], 'run');

      // Both see the cancellation with the expense still to settle.
      await t.pumpWidget(host(CancelledErrandCard(errand: after, uid: 'run')));
      expect(find.textContaining('Expense ₱110'), findsOne);
      expect(find.text('Back to runner feed'), findsOne);
    });

    testWidgets('older agreed case: "Finish cancellation"', (t) async {
      await phone(t);
      final e = _errand(
        status: AppConstants.statusAwaiting,
        hasReceipt: true,
        actualCost: 100,
        cancelRequestedBy: 'req',
        cancelRequestReason: 'dfxf',
        cancelEscalatedAt: _now - 30 * _min,
        cancelEscalation: 'agreed_after_purchase',
      );
      await seed(e);
      await t.pumpWidget(host(RunningErrandExitCard(errand: e, uid: 'req')));
      await t.tap(find.text('Finish cancellation'));
      await t.pumpAndSettle();
      expect((await get('e1')).status, AppConstants.statusCancelled);
    });

    testWidgets('admin records the expense settlement', (t) async {
      await phone(t);
      await seed(
        _errand(
          status: AppConstants.statusAwaiting,
          hasReceipt: true,
          actualCost: 100,
          cancelRequestedBy: 'req',
          cancelRequestReason: 'dfxf',
        ),
      );
      await fs.answerCancel('e1', 'run', approve: true);
      final e = await get('e1');
      await t.pumpWidget(
        host(AdminSettlementCard(errand: e, adminUid: 'admin1')),
      );
      expect(find.text('₱100'), findsOne);
      await t.tap(find.text('Record settlement'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Requester pays P100 cash');
      await t.tap(inDialog('Record settlement'));
      await t.pumpAndSettle();
      expect((await get('e1')).settlementStatus, 'settled');
      final to = (await notifs())
          .where((n) => n['title'].toString().startsWith('Expense settled'))
          .map((n) => n['toUid'])
          .toSet();
      expect(to, {'req', 'run'});
    });

    testWidgets('no answer in 30 min: the asker sends it to USG/OSA', (
      t,
    ) async {
      await phone(t);
      final e = _errand(
        status: AppConstants.statusAwaiting,
        hasReceipt: true,
        actualCost: 12,
        deadlineAt: _now - 60 * _min,
        cancelRequestedBy: 'run',
        cancelRequestReason: 'ass',
        cancelRequestedAt: _now - 31 * _min,
      );
      await seed(e);
      await t.pumpWidget(host(RunningErrandExitCard(errand: e, uid: 'run')));
      expect(find.textContaining('No answer by'), findsOne);
      await t.tap(find.text('Send to USG/OSA'));
      await t.pumpAndSettle();
      expect((await get('e1')).isEscalated, isTrue);
      final n = (await notifs()).single;
      expect(n['toUid'], 'req');
      expect(n['title'], contains('USG/OSA'));
    });

    testWidgets('escalated: review notice; silent side cannot decline', (
      t,
    ) async {
      await phone(t);
      final e = _errand(
        status: AppConstants.statusAwaiting,
        hasReceipt: true,
        actualCost: 12,
        cancelRequestedBy: 'run',
        cancelRequestReason: 'ass',
        cancelRequestedAt: _now - 40 * _min,
        cancelEscalatedAt: _now - 5 * _min,
        cancelEscalation: 'no_response',
      );
      await t.pumpWidget(host(RunningErrandExitCard(errand: e, uid: 'req')));
      expect(find.textContaining('USG/OSA is reviewing it'), findsOne);
      expect(find.text('Decline, keep the errand'), findsNothing);
      expect(find.text('Approve cancellation'), findsNothing);
      await t.pumpWidget(host(RunningErrandExitCard(errand: e, uid: 'run')));
      expect(find.text('Withdraw request'), findsOne);
    });

    testWidgets('admin settles an escalated case; both are told', (t) async {
      await phone(t);
      final e = _errand(
        status: AppConstants.statusAwaiting,
        hasReceipt: true,
        actualCost: 12,
        cancelRequestedBy: 'run',
        cancelRequestReason: 'ass',
        cancelRequestedAt: _now - 40 * _min,
        cancelEscalatedAt: _now - 5 * _min,
        cancelEscalation: 'no_response',
      );
      await seed(e);
      await t.pumpWidget(
        host(AdminCancelReviewCard(errand: e, adminUid: 'admin1')),
      );
      expect(find.text('₱12'), findsOne);
      expect(find.textContaining('Uploaded'), findsOne);
      await t.tap(find.text('Cancel errand'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), 'Requester pays P12');
      await t.tap(inDialog('Cancel errand'));
      await t.pumpAndSettle();
      final after = await get('e1');
      expect(after.status, AppConstants.statusCancelled);
      expect(after.cancelledByAdmin, isTrue);
      final to = (await notifs()).map((n) => n['toUid']).toSet();
      expect(to, {'req', 'run'});

      // Both students then see who cancelled it and what to do next.
      await t.pumpWidget(
        host(
          CancelledErrandCard(errand: after, uid: 'req', student: _requester),
        ),
      );
      expect(find.textContaining('Cancelled by USG/OSA'), findsWidgets);
      expect(find.text('Repost errand'), findsOne);
      await t.pumpWidget(host(CancelledErrandCard(errand: after, uid: 'run')));
      expect(find.text('Back to runner feed'), findsOne);
    });

    testWidgets('admin: not sent yet, no decision buttons', (t) async {
      await phone(t);
      final e = _errand(cancelRequestedBy: 'run', cancelRequestReason: 'x');
      await t.pumpWidget(
        host(AdminCancelReviewCard(errand: e, adminUid: 'admin1')),
      );
      expect(find.text('Cancel errand'), findsNothing);
      expect(find.textContaining('Waiting for the other student'), findsOne);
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
