import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/screens/qr/handoff.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/utils/app_constants.dart';

/// Stands in for the camera: records start/stop calls in a shared log so
/// tests can check the order across two scanners.
class FakeCam extends MobileScannerController {
  FakeCam(this.log, this.name, {this.startError}) : super(autoStart: false);
  final List<String> log;
  final String name;
  MobileScannerException? startError;
  final _codes = StreamController<BarcodeCapture>.broadcast();

  @override
  Stream<BarcodeCapture> get barcodes => _codes.stream;

  void show(String raw) =>
      _codes.add(BarcodeCapture(barcodes: [Barcode(rawValue: raw)]));

  @override
  Future<void> start({
    CameraFacing? cameraDirection,
    CameraLensType? cameraLensType,
  }) async {
    log.add('$name start');
    value = value.copyWith(
      isInitialized: true,
      isRunning: startError == null,
      error: startError,
    );
  }

  @override
  Future<void> stop() async {
    log.add('$name stop');
    value = value.copyWith(isInitialized: true, isRunning: false);
  }

  @override
  // The real dispose talks to the camera plugin, which tests do not have.
  // ignore: must_call_super
  Future<void> dispose() async => log.add('$name dispose');
}

ErrandModel _errand({String id = 'e1', String number = 'E1009'}) => ErrandModel(
  id: id,
  number: number,
  requesterId: 'req',
  runnerId: 'run',
  category: AppConstants.catFood,
  title: 'Jollibee',
  details: '1 meal',
  pickup: 'Canteen',
  dropoff: 'Library',
  itemCost: 95,
  spendLimit: 120,
  serviceFee: 20,
  receiptRequired: false,
  urgency: AppConstants.urgencyNow,
  timeLimitMinutes: 30,
  status: AppConstants.statusInProgress,
  createdAt: 0,
);

String _qr(String errandId, String pin) =>
    FirestoreService.qrPayload(errandId, pin);

void main() {
  late List<String> log;
  setUp(() {
    log = [];
    HandoffScanner.resetCameraQueue();
  });

  Future<void> phone(WidgetTester t) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  Widget scanner(
    FakeCam cam, {
    Future<void> Function(ErrandModel, String)? verify,
    VoidCallback? onDone,
    List<ErrandModel>? candidates,
  }) => HandoffScanner(
    candidates: candidates ?? [_errand()],
    runnerUid: 'run',
    controller: cam,
    verify: verify ?? (_, _) async {},
    onDone: onDone,
  );

  Widget app(Widget home) => MaterialApp(home: Scaffold(body: home));

  group('camera lifecycle', () {
    testWidgets('starts once when shown and survives rebuilds', (t) async {
      await phone(t);
      final cam = FakeCam(log, 'a');
      await t.pumpWidget(app(scanner(cam)));
      await t.pump();
      expect(log, ['a start']);
      // Rebuilding with new widget instances must not restart the camera.
      for (var i = 0; i < 3; i++) {
        await t.pumpWidget(app(scanner(cam)));
        await t.pump();
      }
      expect(log, ['a start']);
      expect(find.text('Position the QR code inside the frame.'), findsOne);
    });

    testWidgets('does not run while its tab is hidden', (t) async {
      await phone(t);
      final cam = FakeCam(log, 'tab');
      var index = 0;
      late StateSetter set;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (c, s) {
                set = s;
                return IndexedStack(
                  index: index,
                  children: [const Text('feed'), scanner(cam)],
                );
              },
            ),
          ),
        ),
      );
      await t.pump();
      expect(log, isEmpty, reason: 'hidden scan tab must not use the camera');

      set(() => index = 1);
      await t.pump();
      await t.pump();
      expect(log, ['tab start']);

      set(() => index = 0);
      await t.pump();
      expect(log, ['tab start', 'tab stop']);
    });

    testWidgets(
      'the Scan tab lets go of the camera before a pushed scanner takes it '
      '(the "already running" bug)',
      (t) async {
        await phone(t);
        final tab = FakeCam(log, 'tab');
        final screen = FakeCam(log, 'screen');
        final nav = GlobalKey<NavigatorState>();
        await t.pumpWidget(
          MaterialApp(navigatorKey: nav, home: Scaffold(body: scanner(tab))),
        );
        await t.pump();
        expect(log, ['tab start']);

        nav.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(body: scanner(screen)),
          ),
        );
        await t.pumpAndSettle();
        expect(log, ['tab start', 'tab stop', 'screen start']);

        nav.currentState!.pop();
        await t.pumpAndSettle();
        // The closing screen stops its camera before the tab restarts.
        expect(log.sublist(0, 5), [
          'tab start',
          'tab stop',
          'screen start',
          'screen stop',
          'tab start',
        ]);
        expect(log, contains('screen dispose'));
      },
    );

    testWidgets('camera off/on stops and restarts it', (t) async {
      await phone(t);
      final cam = FakeCam(log, 'a');
      await t.pumpWidget(app(scanner(cam)));
      await t.pump();
      await t.tap(find.text('Turn camera off'));
      await t.pump();
      expect(log, ['a start', 'a stop']);
      expect(find.text('Camera is off'), findsOne);

      // The button inside the camera area turns it back on.
      await t.tap(find.widgetWithText(OutlinedButton, 'Turn camera on'));
      await t.pump();
      await t.pump();
      expect(log, ['a start', 'a stop', 'a start']);
    });

    testWidgets('stops in the background and restarts on return', (t) async {
      await phone(t);
      final cam = FakeCam(log, 'a');
      await t.pumpWidget(app(scanner(cam)));
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(log, ['a start'], reason: 'permission dialogs report inactive');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump();
      expect(log, ['a start', 'a stop']);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      await t.pump();
      expect(log, ['a start', 'a stop', 'a start']);
    });

    testWidgets('disposes the camera when the screen closes', (t) async {
      await phone(t);
      final cam = FakeCam(log, 'a');
      await t.pumpWidget(app(scanner(cam)));
      await t.pump();
      await t.pumpWidget(app(const SizedBox()));
      await t.pump();
      expect(log.last, 'a dispose');
    });

    testWidgets('permission denied shows a plain message and retry', (
      t,
    ) async {
      await phone(t);
      final cam = FakeCam(
        log,
        'a',
        startError: const MobileScannerException(
          errorCode: MobileScannerErrorCode.permissionDenied,
          errorDetails: MobileScannerErrorDetails(message: 'RAW_PLATFORM_TEXT'),
        ),
      );
      await t.pumpWidget(app(scanner(cam)));
      await t.pump();
      expect(find.text('Camera access is blocked'), findsOne);
      expect(find.textContaining('RAW_PLATFORM_TEXT'), findsNothing);

      cam.startError = null;
      await t.tap(find.text('Try again'));
      await t.pump();
      await t.pump();
      expect(find.text('Camera access is blocked'), findsNothing);
      expect(log.where((l) => l == 'a start'), hasLength(2));
    });

    testWidgets('other camera errors never show technical details', (
      t,
    ) async {
      await phone(t);
      final cam = FakeCam(
        log,
        'a',
        startError: const MobileScannerException(
          errorCode: MobileScannerErrorCode.genericError,
          errorDetails: MobileScannerErrorDetails(message: 'CameraX failure'),
        ),
      );
      await t.pumpWidget(app(scanner(cam)));
      await t.pump();
      expect(find.text('The camera could not start'), findsOne);
      expect(find.textContaining('CameraX'), findsNothing);
    });
  });

  group('QR scanning', () {
    testWidgets('a code seen many times is verified only once', (t) async {
      await phone(t);
      final cam = FakeCam(log, 'a');
      final calls = <String>[];
      final done = Completer<void>();
      await t.pumpWidget(
        app(
          scanner(
            cam,
            verify: (e, pin) {
              calls.add('${e.id}:$pin');
              return done.future;
            },
          ),
        ),
      );
      await t.pump();
      for (var i = 0; i < 5; i++) {
        cam.show(_qr('e1', '123456'));
        await t.pump();
      }
      expect(calls, ['e1:123456']);
      expect(find.text('Checking code…'), findsOne);
      done.complete();
      await t.pumpAndSettle();
      expect(find.text('QR code verified'), findsOne);
    });

    testWidgets('foreign and other-errand codes are rejected locally', (
      t,
    ) async {
      await phone(t);
      final cam = FakeCam(log, 'a');
      var calls = 0;
      await t.pumpWidget(
        app(scanner(cam, verify: (_, _) async => calls++)),
      );
      await t.pump();
      cam.show('https://example.com');
      await t.pump();
      expect(find.textContaining('not a CampusKuyog hand-off code'), findsOne);
      cam.show(_qr('other', '123456'));
      await t.pump();
      expect(find.text('This QR code is for a different errand.'), findsOne);
      expect(calls, 0);
    });

    testWidgets('after a rejected code, scanning waits for "Scan again" and '
        'the same code is not resent', (t) async {
      await phone(t);
      final cam = FakeCam(log, 'a');
      var calls = 0;
      await t.pumpWidget(
        app(
          scanner(
            cam,
            verify: (_, _) async {
              calls++;
              throw StateError(
                'Invalid, expired or already used code. 4 attempts left.',
              );
            },
          ),
        ),
      );
      await t.pump();
      cam.show(_qr('e1', '111111'));
      await t.pump();
      await t.pump();
      expect(find.textContaining('4 attempts left'), findsOne);

      cam.show(_qr('e1', '111111'));
      await t.pump();
      expect(calls, 1, reason: 'paused until Scan again');

      await t.tap(find.text('Scan again'));
      await t.pump();
      cam.show(_qr('e1', '111111'));
      await t.pump();
      expect(calls, 1, reason: 'the same rejected code costs no attempt');
      expect(find.textContaining('already rejected'), findsOne);

      cam.show(_qr('e1', '222222')); // refreshed code
      await t.pump();
      await t.pump();
      expect(calls, 2);
    });
  });

  group('PIN entry', () {
    Future<void> enter(WidgetTester t, String s) async {
      await t.enterText(find.byType(TextField), s);
      await t.pump();
    }

    testWidgets('success is shown even though the completed errand leaves '
        'the list at once (live Scan tab behaviour)', (t) async {
      await phone(t);
      final list = ValueNotifier<List<ErrandModel>>([_errand()]);
      final cam = FakeCam(log, 'a');
      await t.pumpWidget(
        app(
          ValueListenableBuilder<List<ErrandModel>>(
            valueListenable: list,
            builder: (_, c, _) => scanner(
              cam,
              candidates: c,
              // Firestore shows the completed errand locally before the
              // write call returns: the list empties first.
              verify: (_, _) async {
                list.value = [];
                await Future<void>.delayed(const Duration(milliseconds: 50));
              },
            ),
          ),
        ),
      );
      await t.pump();
      await enter(t, '123456');
      await t.ensureVisible(find.text('Confirm PIN'));
      await t.tap(find.text('Confirm PIN'));
      await t.pump(const Duration(milliseconds: 100));
      await t.pumpAndSettle();
      expect(find.text('PIN verified'), findsOne);
    });

    testWidgets('empty and incomplete PINs are not sent', (t) async {
      await phone(t);
      var calls = 0;
      await t.pumpWidget(
        app(scanner(FakeCam(log, 'a'), verify: (_, _) async => calls++)),
      );
      await t.pump();
      await t.ensureVisible(find.text('Confirm PIN'));
      await t.tap(find.text('Confirm PIN'));
      await t.pump();
      expect(find.text('Enter the 6-digit PIN.'), findsOne);

      await enter(t, '123');
      await t.tap(find.text('Confirm PIN'));
      await t.pump();
      expect(find.text('The PIN has 6 digits. You entered 3.'), findsOne);
      expect(calls, 0);
    });

    testWidgets('only digits are kept and a pasted code fills all boxes', (
      t,
    ) async {
      await phone(t);
      await t.pumpWidget(app(scanner(FakeCam(log, 'a'))));
      await t.pump();
      await enter(t, '12a 3-456789');
      final field = t.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, '123456');
      for (final d in ['1', '2', '3', '4', '5', '6']) {
        expect(find.text(d), findsOne);
      }
    });

    testWidgets('a wrong PIN shows the backend reason and clears the boxes', (
      t,
    ) async {
      await phone(t);
      await t.pumpWidget(
        app(
          scanner(
            FakeCam(log, 'a'),
            verify: (_, _) async => throw StateError(
              'Invalid, expired or already used code. 3 attempts left.',
            ),
          ),
        ),
      );
      await t.pump();
      await enter(t, '654321');
      await t.ensureVisible(find.text('Confirm PIN'));
      await t.tap(find.text('Confirm PIN'));
      await t.pump();
      await t.pump();
      expect(find.textContaining('3 attempts left'), findsOne);
      final field = t.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, isEmpty);
    });

    testWidgets('repeated taps send one request; success closes the screen', (
      t,
    ) async {
      await phone(t);
      final done = Completer<void>();
      var calls = 0;
      var closed = false;
      await t.pumpWidget(
        app(
          scanner(
            FakeCam(log, 'a'),
            verify: (_, _) {
              calls++;
              return done.future;
            },
            onDone: () => closed = true,
          ),
        ),
      );
      await t.pump();
      await enter(t, '123456');
      await t.ensureVisible(find.text('Confirm PIN'));
      await t.tap(find.text('Confirm PIN'));
      await t.pump();
      // The button shows a spinner and ignores taps while checking.
      expect(find.byType(CircularProgressIndicator), findsOne);
      await t.tap(find.byType(FilledButton).last, warnIfMissed: false);
      await t.testTextInput.receiveAction(TextInputAction.done);
      await t.pump();
      expect(calls, 1);

      done.complete();
      await t.pumpAndSettle();
      expect(find.text('PIN verified'), findsOne);
      await t.tap(find.text('Done'));
      await t.pumpAndSettle();
      expect(closed, isTrue);
    });

    testWidgets('no answer from the server shows a network message', (
      t,
    ) async {
      await phone(t);
      await t.pumpWidget(
        app(
          scanner(
            FakeCam(log, 'a'),
            verify: (_, _) => Completer<void>().future,
          ),
        ),
      );
      await t.pump();
      await enter(t, '123456');
      await t.ensureVisible(find.text('Confirm PIN'));
      await t.tap(find.text('Confirm PIN'));
      await t.pump(const Duration(seconds: 21));
      expect(find.textContaining('Could not reach the server'), findsOne);
      expect(find.text('Confirm PIN'), findsOne);
    });
  });

  testWidgets('fits small and large screens without overflow', (t) async {
    for (final size in const [Size(320, 568), Size(390, 844), Size(820, 1180)]) {
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      await t.pumpWidget(app(scanner(FakeCam(log, 'a'))));
      await t.pump();
      expect(t.takeException(), isNull, reason: 'overflow at $size');
    }
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
  });
}
