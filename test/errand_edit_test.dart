// A requester edits their own errand before any runner takes it: when it
// is allowed, what the service writes (back to USG/OSA review), what it
// refuses, and the edit form. The same limits are enforced server-side by
// firestore.rules (tool/rules_test.py, "edit:" cases).
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/models/student_model.dart';
import 'package:my_app/screens/student/post_errand_screen.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/utils/app_constants.dart';
import 'package:my_app/utils/ui.dart';

const _min = 60000;
int get _now => DateTime.now().millisecondsSinceEpoch;

ErrandModel _errand({
  String status = AppConstants.statusPosted,
  String? runnerId,
  int? deadlineAt,
  int editCount = 0,
  bool archived = false,
}) => ErrandModel(
  id: 'e1',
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
  deadlineAt: deadlineAt ?? _now + 30 * _min,
  status: status,
  createdAt: _now - 5 * _min,
  editCount: editCount,
  archived: archived,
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
  Future<Map<String, dynamic>> doc() async =>
      (await db.collection('errands').doc('e1').get()).data()!;

  Future<void> edit({String by = 'req', int deadlineAt = 0}) =>
      fs.editOwnErrand(
        'e1',
        requesterId: by,
        title: 'Pancit + iced tea',
        details: '2 meals',
        pickup: 'Stall 2',
        dropoff: 'Gym',
        instructions: '',
        itemCost: 150,
        spendLimit: 180,
        reward: 25,
        receiptRequired: false,
        urgency: AppConstants.urgencyWait,
        timeLimitMinutes: 60,
        deadlineAt: deadlineAt == 0 ? _now + 60 * _min : deadlineAt,
      );

  group('when an errand can be edited', () {
    test('waiting for approval, or approved and not yet taken', () {
      expect(_errand(status: AppConstants.statusPendingReview).canEdit, isTrue);
      expect(_errand().canEdit, isTrue);
    });

    test('not once a runner took it, or after it ended', () {
      expect(
        _errand(status: AppConstants.statusAccepted, runnerId: 'run').canEdit,
        isFalse,
      );
      expect(_errand(deadlineAt: _now - _min).canEdit, isFalse); // expired
      expect(_errand(status: AppConstants.statusDeclined).canEdit, isFalse);
      expect(_errand(status: AppConstants.statusCancelled).canEdit, isFalse);
      expect(_errand(archived: true).canEdit, isFalse);
    });

    test('at most ${AppConstants.maxEdits} edits', () {
      expect(_errand(editCount: AppConstants.maxEdits - 1).canEdit, isTrue);
      expect(_errand(editCount: AppConstants.maxEdits).canEdit, isFalse);
    });
  });

  group('saving an edit', () {
    test(
      'changes the details and sends an approved errand back to review',
      () async {
        await seed(_errand());
        await edit();
        final d = await doc();
        expect(d['status'], AppConstants.statusPendingReview);
        expect(d['title'], 'Pancit + iced tea');
        expect(d['pickup'], 'Stall 2');
        expect(d['dropoff'], 'Gym');
        expect(d['itemCost'], 150);
        expect(d['spendLimit'], 180);
        expect(d['serviceFee'], 25);
        expect(d['receiptRequired'], false);
        expect(d['editCount'], 1);
        expect(d['editedAt'], isA<int>());
        // Kept: number, category, requester, no runner.
        expect(d['number'], 'E1012');
        expect(d['category'], AppConstants.catFood);
        expect(d['requesterId'], 'req');
        expect(d['runnerId'], isNull);
      },
    );

    test('a pending errand stays pending and counts each edit', () async {
      await seed(_errand(status: AppConstants.statusPendingReview));
      await edit();
      await edit();
      final d = await doc();
      expect(d['status'], AppConstants.statusPendingReview);
      expect(d['editCount'], 2);
    });

    test('someone else cannot edit it', () async {
      await seed(_errand());
      await expectLater(edit(by: 'run'), throwsA(isA<StateError>()));
      expect((await doc())['title'], 'Pastil');
    });

    test('refused once a runner accepted it (the accept wins)', () async {
      await seed(_errand(status: AppConstants.statusAccepted, runnerId: 'run'));
      await expectLater(
        edit(),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('runner already accepted'),
          ),
        ),
      );
      expect((await doc())['status'], AppConstants.statusAccepted);
    });

    test('refused after ${AppConstants.maxEdits} edits', () async {
      await seed(_errand(editCount: AppConstants.maxEdits));
      await expectLater(edit(), throwsA(isA<StateError>()));
    });

    test('refused for an expired errand', () async {
      await seed(_errand(deadlineAt: _now - _min));
      await expectLater(edit(), throwsA(isA<StateError>()));
    });
  });

  group('edit form', () {
    Future<void> phone(WidgetTester t) async {
      t.view.physicalSize = const Size(390, 900);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
    }

    Widget launcher(ErrandModel e) => MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => PostErrandScreen(student: _student, editOf: e),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );

    testWidgets('is filled with the errand and saves it back to review', (
      t,
    ) async {
      await phone(t);
      final e = _errand();
      await seed(e);
      await t.pumpWidget(launcher(e));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();

      expect(find.text('Edit E1012'), findsOne);
      expect(find.widgetWithText(TextFormField, 'Pastil'), findsOne);
      expect(find.widgetWithText(TextFormField, 'Canteen'), findsOne);
      expect(find.textContaining('category cannot be changed'), findsOne);

      await t.enterText(
        find.widgetWithText(TextFormField, 'Pastil'),
        'Pastil and juice',
      );
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      final save = find.text('Review & save changes');
      await t.ensureVisible(save);
      await t.pumpAndSettle();
      await t.tap(save);
      await t.pumpAndSettle();

      expect(find.text('Save changes to E1012?'), findsOne);
      expect(find.textContaining('hidden from runners'), findsOne);
      await t.tap(find.text('Save changes'));
      await t.pumpAndSettle();

      final d = await doc();
      expect(d['title'], 'Pastil and juice');
      expect(d['status'], AppConstants.statusPendingReview);
      expect(d['editCount'], 1);
      // Same "deliver by" time as before (it was still well ahead).
      expect(d['deadlineAt'], e.deadlineAt);
      expect(find.byType(PostErrandScreen), findsNothing);
    });

    testWidgets('the category cannot be switched while editing', (t) async {
      await phone(t);
      final e = _errand(status: AppConstants.statusPendingReview);
      await seed(e);
      await t.pumpWidget(launcher(e));
      await t.tap(find.text('open'));
      await t.pumpAndSettle();
      await t.tap(find.text(categoryLong(AppConstants.catDocs)));
      await t.pumpAndSettle();
      final save = find.text('Review & save changes');
      await t.ensureVisible(save);
      await t.pumpAndSettle();
      await t.tap(save);
      await t.pumpAndSettle();
      await t.tap(find.text('Save changes'));
      await t.pumpAndSettle();
      expect((await doc())['category'], AppConstants.catFood);
    });
  });
}
