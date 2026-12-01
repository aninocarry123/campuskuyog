import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/models/social_models.dart';
import 'package:my_app/models/student_model.dart';
import 'package:my_app/screens/student/dashboard_tab.dart';
import 'package:my_app/screens/student/post_errand_screen.dart';
import 'package:my_app/screens/welcome_screen.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/utils/app_constants.dart';
import 'package:my_app/widgets/adaptive_nav.dart';
import 'package:my_app/widgets/errand_widgets.dart';

const _phone = Size(390, 844);
const _tablet = Size(820, 1180);
const _desktop = Size(1440, 900);

Future<void> _setSize(WidgetTester t, Size s) async {
  t.view.physicalSize = s;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
}

Widget _app(Widget child) =>
    MaterialApp(theme: ThemeData(useMaterial3: true), home: child);

ErrandModel _errand({
  String status = AppConstants.statusPosted,
  String category = AppConstants.catFood,
  bool receipt = true,
  int spend = 120,
}) => ErrandModel(
  id: 'e1',
  number: 'E1001',
  requesterId: 'req',
  runnerId: status == AppConstants.statusPosted ? null : 'run',
  category: category,
  title:
      'Chicken adobo rice + iced tea with a very long title to test overflow',
  details: '1 rice meal',
  pickup: 'Main Canteen, Stall 4',
  dropoff: 'Library, 2nd Floor',
  itemCost: 95,
  spendLimit: spend,
  serviceFee: 20,
  receiptRequired: receipt,
  urgency: AppConstants.urgencyNow,
  timeLimitMinutes: 30,
  status: status,
  createdAt: DateTime.now().millisecondsSinceEpoch - 60000,
);

const _student = StudentModel(
  uid: 'u1',
  studentId: '2024123456',
  fullName: 'Maya Santos',
  program: 'BSIT',
  yearLevel: '3rd Year',
  validationStatus: AppConstants.validationApproved,
  createdAt: 0,
);

void main() {
  group('Welcome screen', () {
    for (final size in [
      _phone,
      _desktop,
      const Size(1280, 480), // short desktop window
      const Size(740, 420), // small window, wide layout
    ]) {
      testWidgets('shows auth actions at $size without overflow', (t) async {
        await _setSize(t, size);
        await t.pumpWidget(_app(const WelcomeScreen()));
        expect(find.text('Log in'), findsOneWidget);
        expect(find.text('Create student account'), findsOneWidget);
        expect(find.text('USG / OSA administrator access'), findsOneWidget);
      });
    }

    for (final (size, scale) in [
      (const Size(320, 568), 1.0),
      (const Size(360, 640), 1.3),
      (_phone, 1.0),
    ]) {
      testWidgets('animates in without overflow at $size, text x$scale', (
        t,
      ) async {
        await _setSize(t, size);
        await t.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
            ),
            child: _app(const WelcomeScreen()),
          ),
        );
        // The intro runs once; the ambient float loops forever, so step
        // the clock instead of pumpAndSettle.
        for (var i = 0; i < 20; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        expect(t.takeException(), isNull);
        expect(find.text('Food'), findsOneWidget);
        expect(find.text('Printing'), findsOneWidget);
        expect(find.text('Errands'), findsOneWidget);
      });
    }
  });

  group('Adaptive navigation', () {
    Widget shell() => AdaptiveNavScaffold(
      title: 'Feed',
      selectedIndex: 0,
      onSelect: (_) {},
      raisedIndex: 2,
      items: const [
        NavItem(Icons.bolt_outlined, Icons.bolt, 'Feed'),
        NavItem(Icons.checklist, Icons.checklist, 'Errands'),
        NavItem(Icons.qr_code_scanner, Icons.qr_code_scanner, 'Scan'),
        NavItem(
          Icons.chat_bubble_outline,
          Icons.chat_bubble,
          'Inbox',
          badge: 2,
        ),
        NavItem(Icons.person_outline, Icons.person, 'Profile'),
      ],
      body: const Center(child: Text('BODY')),
    );

    testWidgets('phone uses bottom bar', (t) async {
      await _setSize(t, _phone);
      await t.pumpWidget(_app(shell()));
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.text('Scan'), findsOneWidget);
      expect(find.text('BODY'), findsOneWidget);
    });

    testWidgets('tablet uses navigation rail', (t) async {
      await _setSize(t, _tablet);
      await t.pumpWidget(_app(shell()));
      expect(find.byType(NavigationRail), findsOneWidget);
    });

    testWidgets('desktop uses sidebar + top bar', (t) async {
      await _setSize(t, _desktop);
      await t.pumpWidget(_app(shell()));
      expect(find.byType(NavigationRail), findsNothing);
      expect(find.text('CampusKuyog'), findsOneWidget);
      expect(find.text('Profile'), findsOneWidget);
    });
  });

  group('Errand widgets render without overflow', () {
    for (final size in [const Size(320, 700), _phone, _desktop]) {
      testWidgets('ErrandCard at ${size.width}px', (t) async {
        await _setSize(t, size);
        await t.pumpWidget(
          _app(
            Scaffold(
              body: ListView(
                children: [
                  ErrandCard(errand: _errand(), onAccept: () {}),
                  ErrandCard(
                    errand: _errand(
                      category: AppConstants.catDocs,
                      receipt: false,
                      spend: 0,
                    ).copyForTest(itemCost: 0),
                    showStatus: true,
                  ),
                  const CategoryFilterBar(selected: null, onChanged: _noop),
                  StatusTimeline(_errand(status: AppConstants.statusAwaiting)),
                  ModeToggle(runnerMode: true, onChanged: (_) {}),
                ],
              ),
            ),
          ),
        );
        expect(t.takeException(), isNull);
        expect(find.text('Accept'), findsOneWidget);
        expect(find.text('No purchase · QR confirm'), findsOneWidget);
      });
    }
  });

  group('Post errand form', () {
    for (final size in [_phone, _desktop]) {
      testWidgets('validates required fields at ${size.width}px', (t) async {
        await _setSize(t, size);
        await t.pumpWidget(_app(const PostErrandScreen(student: _student)));
        expect(t.takeException(), isNull);
        final submit = find.text('Review & publish');
        await t.scrollUntilVisible(
          submit,
          300,
          scrollable: find.byType(Scrollable).first,
        );
        await t.tap(submit);
        await t.pump();
        expect(find.text('Give a short, clear title'), findsOneWidget);
        expect(find.text('Required'), findsWidgets);
        // No confirmation dialog when the form is invalid.
        expect(find.text('Publish this errand?'), findsNothing);
      });
    }
  });

  _ratingStatsTests();

  group('Hand-off codes', () {
    test('QR payload round-trips and rejects foreign codes', () {
      final raw = FirestoreService.qrPayload('abc123', '654321');
      final parsed = FirestoreService.parseQr(raw);
      expect(parsed?.errandId, 'abc123');
      expect(parsed?.pin, '654321');
      expect(FirestoreService.parseQr('https://example.com'), isNull);
      expect(FirestoreService.parseQr('ck:only-two'), isNull);
    });
  });

  group('ErrandModel compatibility', () {
    test('legacy documents parse with safe defaults', () {
      final e = ErrandModel.fromMap({
        'id': 'x',
        'number': 'E1000',
        'requesterId': 'r',
        'category': AppConstants.catFood,
        'details': 'Old style errand\nsecond line',
        'itemCost': 50,
        'urgency': 'can_wait',
        'timeLimitMinutes': 15,
        'serviceFee': 10,
        'status': 'accepted',
        'createdAt': 1000,
      });
      expect(e.spendLimit, 50); // defaults to item cost
      expect(e.receiptRequired, isFalse);
      expect(e.displayTitle, 'Old style errand');
      expect(e.deadline, 1000 + 15 * 60000);
      expect(e.readyForHandoff, isTrue); // legacy flow: PIN right away
    });

    test('receipt-required errands need awaiting_delivery before hand-off', () {
      expect(
        _errand(status: AppConstants.statusInProgress).readyForHandoff,
        isFalse,
      );
      expect(
        _errand(status: AppConstants.statusAwaiting).readyForHandoff,
        isTrue,
      );
    });
  });
}

void _ratingStatsTests() {
  RatingModel r(String role, int stars) => RatingModel(
    id: 'e_x',
    errandId: 'e',
    raterId: 'x',
    rateeId: 'u',
    role: role,
    stars: stars,
    feedback: '',
    createdAt: 0,
  );

  group('Rating totals (must match ratingStats rule)', () {
    test('first runner rating', () {
      final m = RatingStats.empty.plus(r('runner', 4));
      expect(m, {
        'sum': 4,
        'count': 1,
        'runnerSum': 4,
        'runnerCount': 1,
        'requesterSum': 0,
        'requesterCount': 0,
        'lastRatingId': 'e_x',
      });
    });

    test('adds requester rating to existing totals', () {
      final cur = RatingStats.fromMap({
        'sum': 9,
        'count': 2,
        'runnerSum': 9,
        'runnerCount': 2,
      });
      final next = RatingStats.fromMap(cur.plus(r('requester', 3)));
      expect(next.count, 3);
      expect(next.all.average, 4);
      expect(next.asRunner.average, 4.5);
      expect(next.asRequester.count, 1);
      expect(RatingStats.empty.all.label, '—');
    });
  });
}

void _noop(String? _) {}

extension on ErrandModel {
  ErrandModel copyForTest({int? itemCost}) =>
      ErrandModel.fromMap({...toMap(), 'itemCost': itemCost ?? this.itemCost});
}
