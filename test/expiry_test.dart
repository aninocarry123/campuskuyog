// Expired errands: what counts as expired, the runner feed and accepting,
// and the requester's recovery options (renew, repost, cancel), against an
// in-memory Firestore. The same transitions are enforced server-side by
// firestore.rules (tool/rules_test.py) and the scheduled Netlify job
// (netlify/test/expire-core.test.js).
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/models/student_model.dart';
import 'package:my_app/screens/errands/expired_errand_card.dart';
import 'package:my_app/screens/student/post_errand_screen.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/utils/app_constants.dart';

const _min = 60000;
int get _now => DateTime.now().millisecondsSinceEpoch;

ErrandModel _errand({
  String id = 'e1',
  String status = AppConstants.statusPosted,
  String? runnerId,
  int? deadlineAt,
  int renewCount = 0,
  String? repostedAs,
}) => ErrandModel(
  id: id,
  number: 'E1012',
  requesterId: 'req',
  runnerId: runnerId,
  category: AppConstants.catFood,
  title: 'Pastil',
  details: '2 pastil, no spicy',
  pickup: 'Canteen',
  dropoff: 'Room ITB-205',
  instructions: 'Call when near',
  itemCost: 60,
  spendLimit: 80,
  serviceFee: 15,
  receiptRequired: true,
  urgency: AppConstants.urgencyNow,
  timeLimitMinutes: 30,
  deadlineAt: deadlineAt ?? _now - _min,
  status: status,
  createdAt: _now - 40 * _min,
  renewCount: renewCount,
  repostedAs: repostedAs,
);

const _student = StudentModel(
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
  });

  Future<void> seed(ErrandModel e) =>
      db.collection('errands').doc(e.id).set(e.toMap());
  Future<Map<String, dynamic>> doc(String id) async =>
      (await db.collection('errands').doc(id).get()).data()!;

  group('what counts as expired', () {
    test('an open errand past its deadline is expired, not open', () {
      final e = _errand();
      expect(e.isExpired, isTrue);
      expect(e.isOpen, isFalse);
      expect(e.displayStatus, AppConstants.statusExpired);
      expect(e.needsRecovery, isTrue);
    });

    test('an accepted or running errand never expires', () {
      for (final s in [
        AppConstants.statusAccepted,
        AppConstants.statusInProgress,
        AppConstants.statusAwaiting,
      ]) {
        final e = _errand(status: s, runnerId: 'run');
        expect(e.isExpired, isFalse, reason: s);
        expect(e.displayStatus, s);
      }
    });

    test('before the deadline it is open', () {
      final e = _errand(deadlineAt: _now + 10 * _min);
      expect(e.isOpen, isTrue);
      expect(e.isExpired, isFalse);
    });
  });

  group('runners', () {
    test('the feed leaves out expired errands', () async {
      await seed(_errand(id: 'late'));
      await seed(_errand(id: 'fresh', deadlineAt: _now + 10 * _min));
      await seed(_errand(id: 'marked', status: AppConstants.statusExpired));
      final feed = await fs.watchOpenErrands().first;
      expect(feed.map((e) => e.id), ['fresh']);
    });

    test('an expired errand cannot be accepted, even from an old screen', () async {
      await seed(_errand());
      expect(
        () => fs.acceptErrand('e1', 'run'),
        throwsA(
          isA<StateError>().having((e) => e.message, 'message', contains('expired')),
        ),
      );
      expect((await doc('e1'))['runnerId'], isNull);
    });

    test('a cancelled errand cannot be accepted', () async {
      await seed(_errand(status: AppConstants.statusCancelled));
      expect(() => fs.acceptErrand('e1', 'run'), throwsA(isA<StateError>()));
    });

    test('two runners: only the first gets it', () async {
      await seed(_errand(deadlineAt: _now + 10 * _min));
      await fs.acceptErrand('e1', 'run');
      expect(() => fs.acceptErrand('e1', 'run2'), throwsA(isA<StateError>()));
      expect((await doc('e1'))['runnerId'], 'run');
    });
  });

  group('requester recovery', () {
    test('mark expired keeps every original detail', () async {
      final e = _errand();
      await seed(e);
      await fs.markExpired(e);
      final d = await doc('e1');
      expect(d['status'], AppConstants.statusExpired);
      expect(d['expiredAt'], isA<int>());
      expect(d['number'], 'E1012');
      expect(d['details'], '2 pastil, no spicy');
      expect(d['deadlineAt'], e.deadlineAt);
    });

    test('renew reopens the same errand with a new deadline', () async {
      await seed(_errand(status: AppConstants.statusExpired));
      await fs.renewErrand('e1', minutes: 60);
      final d = await doc('e1');
      expect(d['status'], AppConstants.statusPosted);
      expect(d['number'], 'E1012', reason: 'same errand ID');
      expect(d['timeLimitMinutes'], 60);
      expect(d['renewCount'], 1);
      expect(d['deadlineAt'], d['renewedAt'] + 60 * _min);
      final feed = await fs.watchOpenErrands().first;
      expect(feed.map((e) => e.id), ['e1'], reason: 'back in the feed');
    });

    test('a second renew of the same expiry is refused (no duplicates)', () async {
      await seed(_errand(status: AppConstants.statusExpired));
      await fs.renewErrand('e1', minutes: 30);
      expect(
        () => fs.renewErrand('e1', minutes: 30),
        throwsA(isA<StateError>()),
      );
      expect((await doc('e1'))['renewCount'], 1);
    });

    test('renew limits: offered times only, 3 renewals, not after repost', () async {
      await seed(_errand(id: 'a', status: AppConstants.statusExpired));
      expect(() => fs.renewErrand('a', minutes: 999), throwsA(isA<StateError>()));
      await seed(
        _errand(id: 'b', status: AppConstants.statusExpired, renewCount: 3),
      );
      expect(() => fs.renewErrand('b', minutes: 30), throwsA(isA<StateError>()));
      await seed(
        _errand(id: 'c', status: AppConstants.statusExpired, repostedAs: 'x'),
      );
      expect(() => fs.renewErrand('c', minutes: 30), throwsA(isA<StateError>()));
      await seed(
        _errand(
          id: 'd',
          status: AppConstants.statusFulfilled,
          runnerId: 'run',
        ),
      );
      expect(() => fs.renewErrand('d', minutes: 30), throwsA(isA<StateError>()));
    });
  });

  group('expired errand card', () {
    Future<void> phone(WidgetTester t) async {
      t.view.physicalSize = const Size(390, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
    }

    Widget card(ErrandModel e) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ExpiredErrandCard(errand: e, student: _student),
        ),
      ),
    );

    testWidgets('explains the expiry and offers renew, repost and cancel', (
      t,
    ) async {
      await phone(t);
      final e = _errand();
      await seed(e);
      await t.pumpWidget(card(e));
      await t.pumpAndSettle();
      expect(find.text('This errand expired'), findsOne);
      expect(find.textContaining('Deadline passed'), findsOne);
      expect(find.text('Renew errand'), findsOne);
      expect(find.text('Repost as new errand'), findsOne);
      expect(find.text('Cancel errand'), findsOne);
      expect(find.textContaining('3 renewals left'), findsOne);
      // Opening it marks the late errand as expired.
      expect((await doc('e1'))['status'], AppConstants.statusExpired);
    });

    testWidgets('renew: pick a new time limit, errand reopens', (t) async {
      await phone(t);
      final e = _errand(status: AppConstants.statusExpired);
      await seed(e);
      await t.pumpWidget(card(e));
      await t.tap(find.text('Renew errand'));
      await t.pumpAndSettle();
      expect(find.text('Renew E1012?'), findsOne);
      await t.tap(find.text('1 hour'));
      await t.pumpAndSettle();
      await t.tap(find.text('Renew for 1 hour'));
      await t.pumpAndSettle();
      final d = await doc('e1');
      expect(d['status'], AppConstants.statusPosted);
      expect(d['timeLimitMinutes'], 60);
      expect(find.textContaining('open to runners again'), findsOne);
    });

    testWidgets('cancel asks first and keeps the record', (t) async {
      await phone(t);
      final e = _errand(status: AppConstants.statusExpired);
      await seed(e);
      await t.pumpWidget(card(e));
      await t.tap(find.text('Cancel errand'));
      await t.pumpAndSettle();
      await t.tap(find.text('Keep it'));
      await t.pumpAndSettle();
      expect((await doc('e1'))['status'], AppConstants.statusExpired);
      await t.tap(find.text('Cancel errand'));
      await t.pumpAndSettle();
      await t.tap(find.text('Cancel errand').last);
      await t.pumpAndSettle();
      final d = await doc('e1');
      expect(d['status'], AppConstants.statusCancelled);
      expect(d['number'], 'E1012', reason: 'history kept');
      expect(find.text('E1012 was cancelled.'), findsOne);
    });

    testWidgets('after 3 renewals only repost and cancel remain', (t) async {
      await phone(t);
      final e = _errand(status: AppConstants.statusExpired, renewCount: 3);
      await t.pumpWidget(card(e));
      await t.pump();
      expect(find.text('Renew errand'), findsNothing);
      expect(find.textContaining('renewed 3 times'), findsOne);
      expect(find.text('Repost as new errand'), findsOne);
    });

    testWidgets('a reposted errand links to the new one, no more actions', (
      t,
    ) async {
      await phone(t);
      final e = _errand(status: AppConstants.statusExpired, repostedAs: 'e9');
      await t.pumpWidget(card(e));
      await t.pump();
      expect(find.text('View the new errand'), findsOne);
      expect(find.text('Renew errand'), findsNothing);
      expect(find.text('Repost as new errand'), findsNothing);
    });

    testWidgets('repost opens the post form filled with the old details', (
      t,
    ) async {
      await phone(t);
      final e = _errand(status: AppConstants.statusExpired);
      await seed(e);
      await t.pumpWidget(card(e));
      await t.tap(find.text('Repost as new errand'));
      await t.pumpAndSettle();
      expect(find.byType(PostErrandScreen), findsOne);
      expect(find.text('Repost E1012'), findsOne);
      expect(find.widgetWithText(TextFormField, 'Pastil'), findsOne);
      expect(find.widgetWithText(TextFormField, 'Canteen'), findsOne);
    });
  });
}
