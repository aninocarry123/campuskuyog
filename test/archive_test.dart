// Archiving finished errands and the archived-errand record, against an
// in-memory Firestore. The server-side rules for the same behaviour (only
// finished errands, only once, read-only afterwards) are in
// tool/rules_test.py.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/models/transaction_model.dart';
import 'package:my_app/screens/admin/admin_tabs.dart';
import 'package:my_app/screens/admin/archived_errand_screen.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/utils/app_constants.dart';

const _admin = 'admin1';
final _day = const Duration(days: 1).inMilliseconds;
final _now = DateTime.now().millisecondsSinceEpoch;

ErrandModel _errand(
  String id, {
  String status = AppConstants.statusFulfilled,
  bool archived = false,
  int? archivedAt,
  int? createdAt,
  String category = AppConstants.catFood,
  bool full = true,
}) => ErrandModel(
  id: id,
  number: 'E$id',
  requesterId: archived ? '' : 'studentA',
  runnerId: archived ? null : 'studentB',
  category: category,
  title: 'Jollibee',
  details: archived ? '' : 'Chickenjoy, call me at 0917',
  instructions: archived ? '' : 'Leave at gate',
  pickup: 'Canteen',
  dropoff: 'Library 2F',
  itemCost: 95,
  serviceFee: 20,
  receiptRequired: true,
  hasReceipt: full,
  actualCost: full ? 90 : null,
  urgency: AppConstants.urgencyNow,
  timeLimitMinutes: 30,
  status: status,
  archived: archived,
  archivedAt: archivedAt,
  archivedBy: archivedAt == null ? null : _admin,
  createdAt: createdAt ?? _now - 5 * _day,
  reviewedAt: full ? _now - 5 * _day + 60000 : null,
  acceptedAt: full ? _now - 5 * _day + 120000 : null,
  startedAt: full ? _now - 5 * _day + 180000 : null,
  deliveredAt: full ? _now - 5 * _day + 240000 : null,
  completedAt: full ? _now - 5 * _day + 300000 : null,
);

TransactionModel _tx(String errandId) => TransactionModel(
  id: errandId,
  errandId: errandId,
  requesterId: 'studentA',
  runnerId: 'studentB',
  itemCost: 90,
  serviceFee: 20,
  itemPayMethod: AppConstants.payCash,
  feePayMethod: AppConstants.payPoints,
  pointsToRunner: 20,
  hoursEarned: 0.5,
  createdAt: _now - 5 * _day + 360000,
);

late FakeFirebaseFirestore db;
final fs = FirestoreService.instance;

Future<void> _seed(List<ErrandModel> errands) async {
  for (final e in errands) {
    await db.collection('errands').doc(e.id).set(e.toMap());
  }
}

Future<Map<String, dynamic>> _doc(String id) async =>
    (await db.collection('errands').doc(id).get()).data()!;

void main() {
  setUp(() {
    db = FakeFirebaseFirestore();
    FirestoreService.testDb = db;
  });

  group('archiving', () {
    test('only finished, not-yet-archived errands are eligible', () {
      expect(FirestoreService.canArchive(_errand('1')), isTrue);
      for (final s in [
        AppConstants.statusApproved,
        AppConstants.statusRejected,
        AppConstants.statusCancelled,
        AppConstants.statusDeclined,
        AppConstants.statusRemoved,
      ]) {
        expect(FirestoreService.canArchive(_errand('1', status: s)), isTrue);
      }
      for (final s in [
        AppConstants.statusPendingReview,
        AppConstants.statusPosted,
        AppConstants.statusInProgress,
        AppConstants.statusHandedOff,
        AppConstants.statusPaid,
        AppConstants.statusHoursPending,
        AppConstants.statusDisputed,
      ]) {
        expect(
          FirestoreService.canArchive(_errand('1', status: s)),
          isFalse,
          reason: s,
        );
      }
      expect(
        FirestoreService.canArchive(_errand('1', archived: true)),
        isFalse,
      );
    });

    test('archive clears people and notes, keeps the rest, and logs it', () async {
      final e = _errand('1001');
      await _seed([e]);
      await db.collection('transactions').doc(e.id).set(_tx(e.id).toMap());

      await fs.archiveErrand(e, adminId: _admin);

      final d = await _doc(e.id);
      expect(d['archived'], isTrue);
      expect(d['archivedBy'], _admin);
      expect(d['archivedAt'], isA<int>());
      expect(d['requesterId'], '');
      expect(d['runnerId'], isNull);
      expect(d['details'], '');
      expect(d['instructions'], '');
      // Kept for records: same ID, status and history.
      expect(d['number'], 'E1001');
      expect(d['status'], AppConstants.statusFulfilled);
      expect(d['pickup'], 'Canteen');
      expect(d['completedAt'], e.completedAt);
      // The payment record is untouched (recognition hours stay correct).
      final t = (await db.collection('transactions').doc(e.id).get()).data()!;
      expect(t['runnerId'], 'studentB');
      expect(t['hoursEarned'], 0.5);

      final logs = (await db.collection('adminLogs').get()).docs;
      expect(logs, hasLength(1));
      expect(logs.single['action'], 'archive_errand');
      expect(logs.single['targetId'], e.id);
      expect(logs.single['adminId'], _admin);
      expect(logs.single['at'], d['archivedAt']);
    });

    test('running and already-archived errands are refused', () async {
      final running = _errand('2', status: AppConstants.statusInProgress);
      final done = _errand('3', archived: true, archivedAt: _now);
      await _seed([running, done]);
      expect(
        () => fs.archiveErrand(running, adminId: _admin),
        throwsA(isA<StateError>()),
      );
      expect(
        () => fs.archiveErrand(done, adminId: _admin),
        throwsA(isA<StateError>()),
      );
      expect((await _doc('2'))['archived'], isFalse);
      expect((await db.collection('adminLogs').get()).docs, isEmpty);
    });

    test('archive all skips ineligible and duplicate entries', () async {
      final a = _errand('10');
      final b = _errand('11', status: AppConstants.statusCancelled);
      final live = _errand('12', status: AppConstants.statusAccepted);
      final old = _errand('13', archived: true, archivedAt: _now - _day);
      await _seed([a, b, live, old]);

      final n = await fs.archiveMany([a, b, a, live, old], adminId: _admin);

      expect(n, 2);
      expect((await _doc('10'))['archived'], isTrue);
      expect((await _doc('11'))['archived'], isTrue);
      expect((await _doc('12'))['archived'], isFalse);
      expect((await _doc('13'))['archivedAt'], _now - _day, reason: 'unchanged');
      expect((await db.collection('adminLogs').get()).docs, hasLength(2));
    });
  });

  group('activity log', () {
    test('a full errand lists every recorded step in order', () {
      final e = _errand('1', status: AppConstants.statusApproved, archived: true, archivedAt: _now);
      final events = archiveTimeline(e, _tx('1'));
      expect(events.map((x) => x.title), [
        'Errand posted',
        'Approved by an admin',
        'Accepted by a runner',
        'Errand started',
        'Actual cost recorded',
        'Hand-off confirmed',
        'Payment recorded',
        'Recognition hours approved',
        'Archived',
      ]);
      final times = [for (final x in events) if (x.at != null) x.at!];
      expect(times, [...times]..sort(), reason: 'chronological');
    });

    test('nothing is invented for steps that never happened', () {
      final e = _errand(
        '2',
        status: AppConstants.statusCancelled,
        archived: true,
        full: false,
      );
      final events = archiveTimeline(e, null);
      expect(events.map((x) => x.title), [
        'Errand posted',
        'Errand cancelled',
        'Archived',
      ]);
      // Older archives have no archive date: shown as not recorded.
      expect(events.last.at, isNull);
      expect(events.last.detail, contains('before archive dates'));
    });
  });

  group('screens', () {
    Future<void> phone(WidgetTester t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
    }

    testWidgets('details screen shows the record but no personal data', (
      t,
    ) async {
      await phone(t);
      final e = _errand('1008', archived: true, archivedAt: _now);
      await t.pumpWidget(
        MaterialApp(
          home: ArchivedErrandScreen(
            errand: e,
            tx: _tx(e.id),
            archivedByName: 'you',
          ),
        ),
      );
      await t.pump();
      expect(find.text('E1008'), findsWidgets);
      expect(find.text('Removed when archived'), findsNWidgets(2));
      expect(find.text('Canteen'), findsOne);
      expect(find.textContaining('by you'), findsOne);
      // IDs still in the payment record are never shown.
      expect(find.textContaining('studentA'), findsNothing);
      expect(find.textContaining('studentB'), findsNothing);
      await t.scrollUntilVisible(find.text('Hand-off confirmed'), 300);
      expect(find.text('Hand-off confirmed'), findsOne);
      expect(t.takeException(), isNull);
    });

    Widget page(AdminData data) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(child: AdminDatabase(data: data)),
      ),
    );

    AdminData dataOf(List<ErrandModel> errands) => AdminData(
      errands: errands,
      students: const {},
      tx: {for (final e in errands) e.id: _tx(e.id)},
      adminUid: _admin,
    );

    testWidgets('empty archive shows an empty state', (t) async {
      await phone(t);
      await t.pumpWidget(page(dataOf([_errand('1')])));
      await t.pump();
      expect(find.text('Nothing archived'), findsOne);
      expect(find.text('Archive 1 finished errand'), findsOne);
    });

    testWidgets('search, filter, sort and open an archived errand', (t) async {
      await phone(t);
      final list = [
        _errand('1007', archived: true, archivedAt: _now - 3 * _day),
        _errand(
          '1008',
          archived: true,
          archivedAt: _now - _day,
          category: AppConstants.catPrint,
          status: AppConstants.statusCancelled,
        ),
        _errand('1001', archived: true), // archived before dates were saved
      ];
      await t.pumpWidget(page(dataOf(list)));
      await t.pump();
      expect(find.text('Archived (3)'), findsOne);

      List<String> order() => t
          .widgetList<Text>(find.textContaining(RegExp(r'^E10\d\d$')))
          .map((w) => w.data!)
          .toList();
      expect(order(), ['E1008', 'E1007', 'E1001'], reason: 'newest first');

      await t.enterText(find.byType(TextField), '1007');
      await t.pump();
      expect(order(), ['E1007']);
      expect(find.text('1 of 3 shown'), findsOne);
      await t.tap(find.text('Clear filters'));
      await t.pump();

      await t.ensureVisible(find.text('All categories'));
      await t.pumpAndSettle();
      await t.tap(find.text('All categories'));
      await t.pumpAndSettle();
      await t.tap(find.text(AppConstants.catPrint).last);
      await t.pumpAndSettle();
      expect(order(), ['E1008']);
      await t.tap(find.text('Clear filters'));
      await t.pump();

      await t.ensureVisible(find.text('Any date'));
      await t.pumpAndSettle();
      await t.tap(find.text('Any date'));
      await t.pumpAndSettle();
      await t.tap(find.text('Archived in the last 7 days'));
      await t.pumpAndSettle();
      expect(order(), ['E1008', 'E1007'], reason: 'undated excluded');
      await t.tap(find.text('Clear filters'));
      await t.pump();

      await t.ensureVisible(find.text('Newest first'));
      await t.pumpAndSettle();
      await t.tap(find.text('Newest first'));
      await t.pumpAndSettle();
      await t.tap(find.text('Oldest first').last);
      await t.pumpAndSettle();
      expect(order(), ['E1001', 'E1007', 'E1008']);

      await t.tap(find.text('E1007'));
      await t.pumpAndSettle();
      expect(find.byType(ArchivedErrandScreen), findsOne);
      expect(find.text('Archived errand'), findsOne);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.byType(ArchivedErrandScreen), findsNothing);
      expect(find.text('Archived (3)'), findsOne);
    });

    testWidgets('archive all asks first, shows the count and archives', (
      t,
    ) async {
      await phone(t);
      final a = _errand('20');
      final b = _errand('21', status: AppConstants.statusDeclined);
      final live = _errand('22', status: AppConstants.statusInProgress);
      await _seed([a, b, live]);
      await t.pumpWidget(page(dataOf([a, b, live])));
      await t.pump();

      await t.tap(find.text('Archive 2 finished errands'));
      await t.pumpAndSettle();
      expect(find.text('Archive 2 finished errands?'), findsOne);
      await t.tap(find.text('Cancel'));
      await t.pumpAndSettle();
      expect((await _doc('20'))['archived'], isFalse, reason: 'cancelled');

      await t.tap(find.text('Archive 2 finished errands'));
      await t.pumpAndSettle();
      await t.tap(find.text('Archive 2'));
      await t.pumpAndSettle();
      expect(find.text('Archived 2 errands.'), findsOne);
      expect((await _doc('20'))['archived'], isTrue);
      expect((await _doc('21'))['archived'], isTrue);
      expect((await _doc('22'))['archived'], isFalse);
    });
  });
}
