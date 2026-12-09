// Post New Errand: the suggested runner reward defaults to ₱5, can be
// changed by the requester, and the saved amount is what everyone sees.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/models/student_model.dart';
import 'package:my_app/screens/student/post_errand_screen.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/utils/app_constants.dart';

const _me = StudentModel(
  uid: 'u1',
  studentId: '2024123456',
  fullName: 'Maya Santos',
  validationStatus: AppConstants.validationApproved,
  createdAt: 0,
);

Future<void> _open(WidgetTester t, {ErrandModel? repostOf}) async {
  t.view.physicalSize = const Size(390, 2400);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      home: PostErrandScreen(student: _me, repostOf: repostOf),
    ),
  );
}

Finder _rewardField() => find.byWidgetPredicate(
  (w) =>
      w is TextField &&
      w.decoration?.prefixIcon is Icon &&
      (w.decoration!.prefixIcon! as Icon).icon ==
          Icons.volunteer_activism_outlined,
);

String _reward(WidgetTester t) =>
    t.widget<TextField>(_rewardField()).controller!.text;

void main() {
  late FakeFirebaseFirestore db;
  setUp(() {
    db = FakeFirebaseFirestore();
    FirestoreService.testDb = db;
  });

  test('suggested reward: ₱5 base, urgency still adds on top', () {
    expect(AppConstants.baseFee, 5);
    expect(AppConstants.feeForUrgency(AppConstants.urgencyWait), 5);
    expect(AppConstants.feeForUrgency(AppConstants.urgencyNow), 10);
    expect(AppConstants.feeForUrgency(AppConstants.urgencyVery), 15);
    expect(AppConstants.maxReward, 500);
  });

  testWidgets('new errand form starts at ₱5 with "Suggested ₱5"', (t) async {
    await _open(t);
    expect(find.text('Suggested ₱5'), findsOne);
    expect(find.text('Suggested ₱10'), findsNothing);
    expect(_reward(t), '5');
  });

  testWidgets('requester can change it; limits still enforced', (t) async {
    await _open(t);
    await t.enterText(_rewardField(), '4');
    await t.pump();
    expect(find.text('Minimum ₱5'), findsOne);
    await t.enterText(_rewardField(), '501');
    await t.pump();
    expect(find.text('Max ₱500'), findsOne);
    await t.enterText(_rewardField(), '25');
    await t.pump();
    expect(find.text('Minimum ₱5'), findsNothing);
    expect(find.text('Max ₱500'), findsNothing);
    expect(_reward(t), '25');

    // A custom amount is kept when the urgency changes.
    await t.tap(find.text('Very urgent'));
    await t.pump();
    expect(_reward(t), '25');
  });

  testWidgets('untouched suggestion follows the urgency', (t) async {
    await _open(t);
    await t.tap(find.text('Very urgent'));
    await t.pump();
    expect(_reward(t), '15');
    expect(find.text('Suggested ₱15'), findsOne);
  });

  testWidgets('reposting keeps the old errand\'s saved reward', (t) async {
    await _open(
      t,
      repostOf: ErrandModel(
        id: 'old',
        number: 'E1001',
        requesterId: 'u1',
        category: AppConstants.catFood,
        title: 'Adobo rice',
        details: '1 rice meal',
        pickup: 'Main Canteen',
        dropoff: 'Library',
        itemCost: 95,
        spendLimit: 120,
        serviceFee: 10,
        urgency: AppConstants.urgencyWait,
        timeLimitMinutes: 30,
        status: AppConstants.statusExpired,
        createdAt: 0,
      ),
    );
    expect(_reward(t), '10');
  });

  testWidgets('publishing saves ₱5 to Firestore', (t) async {
    await _open(t);
    Future<void> type(String hint, String text) =>
        t.enterText(find.widgetWithText(TextFormField, hint), text);
    await type('Item details, quantities, name to claim under…', '1 meal');
    await type('Main Canteen, Stall 4', 'Main Canteen');
    await type('Library, 2nd Floor', 'Library');
    await type('100', '95');
    final title = find.byType(TextFormField).first;
    await t.enterText(title, 'Adobo rice');
    await t.pump();

    await t.tap(find.text('Review & publish'));
    await t.pumpAndSettle();
    expect(find.text('Publish this errand?'), findsOne);
    expect(find.textContaining('+ ₱5 reward'), findsOne);
    await t.tap(find.text('Publish'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
    // After saving, the app opens the errand page, which needs a real
    // Firebase Auth instance that tests don't have. The save is done by then.
    final after = t.takeException();
    expect(after, anyOf(isNull, isA<Exception>()));

    final docs = (await db.collection('errands').get()).docs;
    expect(docs.length, 1);
    final saved = ErrandModel.fromMap(docs.single.data());
    expect(saved.serviceFee, 5);
    expect(docs.single.data()['serviceFee'], isA<int>());
    expect(saved.status, AppConstants.statusPendingReview);
    expect(saved.title, 'Adobo rice');
    // One "Estimated cost" box: the spending limit is the same amount.
    expect(saved.itemCost, 95);
    expect(docs.single.data()['spendLimit'], 95);
  });

  test('createErrand without a reward uses the ₱5 suggestion', () async {
    final e = await FirestoreService.instance.createErrand(
      requesterId: 'u1',
      category: AppConstants.catDocs,
      details: 'Drop off form',
      itemCost: 0,
      urgency: AppConstants.urgencyWait,
      timeLimitMinutes: 30,
    );
    expect(e.serviceFee, 5);
    final d = await db.collection('errands').doc(e.id).get();
    expect(d.data()!['serviceFee'], 5);
  });

  test('existing errands keep their saved reward', () async {
    await db.collection('errands').doc('old').set({
      'id': 'old',
      'number': 'E1000',
      'requesterId': 'r',
      'category': AppConstants.catFood,
      'details': 'x',
      'itemCost': 50,
      'urgency': AppConstants.urgencyWait,
      'timeLimitMinutes': 15,
      'serviceFee': 10,
      'status': AppConstants.statusPosted,
      'createdAt': 1,
    });
    final e = ErrandModel.fromMap(
      (await db.collection('errands').doc('old').get()).data()!,
    );
    expect(e.serviceFee, 10);
  });
}
