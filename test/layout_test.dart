// Renders the main student screens against an in-memory Firestore at many
// window sizes and fails on any RenderFlex overflow or other build error.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/models/student_model.dart';
import 'package:my_app/screens/auth/password_screens.dart';
import 'package:my_app/screens/student/dashboard_tab.dart';
import 'package:my_app/screens/student/post_errand_screen.dart';
import 'package:my_app/screens/student/student_auth_screen.dart';
import 'package:my_app/screens/welcome_screen.dart';
import 'package:my_app/screens/student/my_errands_tab.dart';
import 'package:my_app/screens/student/profile_tab.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/services/social_service.dart';
import 'package:my_app/utils/app_constants.dart';
import 'package:my_app/widgets/adaptive_nav.dart';

const _sizes = [
  Size(320, 568), // small phone
  Size(390, 844), // phone
  Size(700, 480), // small window / landscape phone
  Size(820, 1180), // tablet
  Size(1024, 600), // small laptop
  Size(1366, 640), // laptop with browser chrome (user's screenshot)
  Size(1366, 480), // short laptop window
  Size(1920, 1080), // desktop
];

/// Every size at the default font, plus a small phone with a large system
/// font size: 1.3 is "Largest" on most Android phones, 2.0 the Android 14
/// maximum.
final _cases = [
  for (final s in _sizes) (s, 1.0),
  (Size(360, 640), 1.3),
  (Size(360, 640), 2.0),
];

const _me = StudentModel(
  uid: 'u1',
  studentId: '2024123456',
  fullName: 'Royce Alexander Dela Cruz Montemayor',
  program: 'BSIT',
  yearLevel: '3rd Year',
  validationStatus: AppConstants.validationApproved,
  createdAt: 0,
);

Future<void> _seed(FakeFirebaseFirestore db) async {
  final now = DateTime.now().millisecondsSinceEpoch;
  var n = 1000;
  Future<void> add(String status, {required bool mine, String? runner}) {
    n++;
    final e = ErrandModel(
      id: 'e$n',
      number: 'E$n',
      requesterId: mine ? 'u1' : 'other',
      runnerId: runner,
      category: [
        AppConstants.catFood,
        AppConstants.catPrint,
        AppConstants.catDocs,
      ][n % 3],
      title:
          'Chicken adobo rice with extra egg and a large iced tea from the '
          'main canteen stall number four',
      details: 'Details',
      pickup: 'Main Canteen, Stall 4, Ground Floor, Student Center Building',
      dropoff: 'Engineering Hall, Room 305, Third Floor, near the stairs',
      itemCost: 95,
      spendLimit: 120,
      serviceFee: 125,
      receiptRequired: n.isEven,
      actualCost: status == AppConstants.statusAwaiting ? 110 : null,
      urgency: AppConstants.urgencyVery,
      timeLimitMinutes: 60,
      deadlineAt: now + 3600000,
      status: status,
      createdAt: now - n * 1000,
    );
    return db.collection('errands').doc(e.id).set(e.toMap());
  }

  for (final s in AppConstants.allStatuses) {
    await add(
      s,
      mine: true,
      runner: s == AppConstants.statusPosted ? null : 'r',
    );
    await add(
      s,
      mine: false,
      runner: s == AppConstants.statusPosted ? null : 'u1',
    );
  }
  for (var i = 0; i < 4; i++) {
    await add(AppConstants.statusPosted, mine: false);
  }
  await db.collection('ratingStats').doc('u1').set({
    'sum': 9,
    'count': 2,
    'runnerSum': 9,
    'runnerCount': 2,
    'requesterSum': 0,
    'requesterCount': 0,
  });
}

Widget _shell(Widget body, String title) => MaterialApp(
  theme: ThemeData(useMaterial3: true),
  home: AdaptiveNavScaffold(
    title: title,
    selectedIndex: 1,
    onSelect: (_) {},
    raisedIndex: 2,
    showMobileAppBar: title != 'Feed',
    topActions: const [Icon(Icons.notifications_none_rounded)],
    items: const [
      NavItem(Icons.bolt_outlined, Icons.bolt, 'Feed'),
      NavItem(Icons.checklist, Icons.checklist, 'Errands'),
      NavItem(Icons.qr_code_scanner, Icons.qr_code_scanner, 'Scan'),
      NavItem(Icons.chat_bubble_outline, Icons.chat_bubble, 'Inbox'),
      NavItem(Icons.person_outline, Icons.person, 'Profile'),
    ],
    body: body,
  ),
);

/// Fails with the full Flutter diagnostic (widget + source line).
/// `flutter test --dart-define=VERBOSE=true` leaves errors for Flutter to
/// report with full detail instead.
const _verbose = bool.fromEnvironment('VERBOSE');

void _noErrors(WidgetTester t, String where) {
  if (_verbose) return;
  final e = t.takeException();
  if (e != null) {
    fail('$where: ${e is FlutterError ? e.toStringDeep() : e}');
  }
}

/// With VERBOSE, prints one line per layout error with its source lines.
void _verboseHook() {
  if (!_verbose) return;
  final prev = FlutterError.onError;
  FlutterError.onError = (d) {
    final where = RegExp(r'my_app1/(lib/[^\s)]+)')
        .allMatches(d.toString())
        .map((m) => m.group(1))
        .toSet()
        .join(', ');
    final first = d.exceptionAsString().split('\n').first;
    debugPrint('>>> $first @ $where');
    prev?.call(d);
  };
  addTearDown(() => FlutterError.onError = prev);
}

void main() {
  late FakeFirebaseFirestore db;

  setUp(() async {
    db = FakeFirebaseFirestore();
    FirestoreService.testDb = db;
    SocialService.testDb = db;
    await _seed(db);
  });

  final screens = <String, Widget Function()>{
    'Errands (runner)': () =>
        const MyErrandsTab(student: _me, runnerMode: true),
    'Errands (requester)': () =>
        const MyErrandsTab(student: _me, runnerMode: false),
    'Feed (runner)': () => DashboardTab(
      student: _me,
      runnerMode: true,
      onModeChanged: (_) {},
      onOpenTab: (_) {},
    ),
    'Feed (requester)': () => DashboardTab(
      student: _me,
      runnerMode: false,
      onModeChanged: (_) {},
      onOpenTab: (_) {},
    ),
    'Profile': () => const ProfileTab(student: _me),
  };

  for (final entry in screens.entries) {
    for (final (size, font) in _cases) {
      testWidgets('${entry.key} at ${size.width.toInt()}x${size.height.toInt()}'
          '${font == 1.0 ? '' : ', font x$font'}', (t) async {
        _verboseHook();
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        t.platformDispatcher.textScaleFactorTestValue = font;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

        await t.pumpWidget(_shell(entry.value(), entry.key.split(' ').first));
        // Let the fake streams deliver data, then lay out again.
        for (var i = 0; i < 5; i++) {
          await t.pump(const Duration(milliseconds: 100));
        }
        _noErrors(t, 'initial');

        // Visit every Errands tab, since each one shows different cards.
        if (entry.key.startsWith('Errands')) {
          final tabs = find.byType(Tab);
          for (var i = 0; i < tabs.evaluate().length; i++) {
            await t.tap(tabs.at(i), warnIfMissed: false);
            await t.pump(const Duration(milliseconds: 400));
            _noErrors(t, 'tab $i');
          }
        }

        // Unmount so periodic timers and animations stop.
        await t.pumpWidget(const SizedBox());
      });
    }
  }

  // Full-screen pages every new user meets, on small phones and with a
  // large system font size.
  final pages = <String, Widget Function()>{
    'Welcome': () => const WelcomeScreen(),
    'Sign in': () => const StudentAuthScreen(),
    'Register': () => const StudentAuthScreen(startOnRegister: true),
    'Post errand': () => const PostErrandScreen(student: _me),
    'Forgot password': () => const ForgotPasswordScreen(),
    'Reset password': () => const ResetPasswordScreen(),
    'Add email (older account)': () => const LinkEmailScreen(),
  };
  const pageCases = [
    (Size(320, 568), 1.0),
    (Size(360, 640), 1.3),
    (Size(360, 640), 2.0),
    (Size(640, 360), 1.0), // landscape phone
  ];
  for (final entry in pages.entries) {
    for (final (size, font) in pageCases) {
      testWidgets('${entry.key} at ${size.width.toInt()}x${size.height.toInt()}'
          '${font == 1.0 ? '' : ', font x$font'}', (t) async {
        _verboseHook();
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        t.platformDispatcher.textScaleFactorTestValue = font;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);

        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData(useMaterial3: true),
            home: entry.value(),
          ),
        );
        for (var i = 0; i < 5; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        _noErrors(t, 'initial');
        await t.pumpWidget(const SizedBox());
      });
    }
  }

  group('Profile photo', () {
    Future<void> pumpProfile(WidgetTester t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(_shell(const ProfileTab(student: _me), 'Profile'));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    testWidgets('prompts students without a photo to upload one', (t) async {
      await pumpProfile(t);
      expect(find.text('Add a profile photo'), findsOneWidget);
      expect(find.text('Upload photo'), findsOneWidget);
      final menuItem = find.text('Profile photo');
      await t.scrollUntilVisible(
        menuItem,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(menuItem, findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });

    testWidgets('hides the prompt once a photo is uploaded', (t) async {
      // 1x1 PNG
      await db.collection('avatars').doc('u1').set({
        'image': 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
        'updatedAt': 1,
      });
      await pumpProfile(t);
      expect(find.text('Add a profile photo'), findsNothing);
      expect(find.byType(Image), findsWidgets);
      await t.pumpWidget(const SizedBox());
    });
  });
}
