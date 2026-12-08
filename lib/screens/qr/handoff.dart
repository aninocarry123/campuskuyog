import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../models/errand_model.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/pin_code_field.dart';

// ------------------------------------------------------------ requester side

/// Shows a short-lived, single-use QR code + 6-digit PIN for hand-off.
class HandoffCodeCard extends StatefulWidget {
  final ErrandModel errand;
  const HandoffCodeCard({super.key, required this.errand});
  @override
  State<HandoffCodeCard> createState() => _HandoffCodeCardState();
}

class _HandoffCodeCardState extends State<HandoffCodeCard> {
  String? _pin;
  DateTime? _expires;
  Object? _error;
  bool _loading = true;
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _load();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {});
      // Silently rotate an expired code while the card is on screen.
      if (_expires != null && !_loading && DateTime.now().isAfter(_expires!)) {
        _load(forceNew: true);
      }
    });
  }

  Future<void> _load({bool forceNew = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await FirestoreService.instance.freshPin(
        widget.errand.id,
        forceNew: forceNew,
      );
      if (!mounted) return;
      setState(() {
        _pin = r.pin;
        _expires = r.expiresAt;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  String get _left {
    if (_expires == null) return 'No expiry';
    final s = _expires!.difference(DateTime.now()).inSeconds;
    if (s <= 0) return 'Refreshing…';
    return 'Expires in ${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return CardBox(
      padding: const EdgeInsets.all(20),
      child: Column(
        children: [
          Row(
            children: [
              const IconBadge(Icons.qr_code_2_rounded, size: 40),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hand-off code',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      'Show this to the runner when you receive your errand.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Generate a new code',
                onPressed: _loading ? null : () => _load(forceNew: true),
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_error != null)
            Text(
              errText(_error!),
              style: const TextStyle(color: AppColors.danger),
            )
          else if (_pin == null)
            const Padding(padding: EdgeInsets.all(40), child: Loading())
          else ...[
            AnimatedOpacity(
              duration: const Duration(milliseconds: 200),
              opacity: _loading ? 0.3 : 1,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.border),
                ),
                child: QrImageView(
                  data: FirestoreService.qrPayload(widget.errand.id, _pin!),
                  size: 200,
                  eyeStyle: const QrEyeStyle(
                    eyeShape: QrEyeShape.square,
                    color: AppColors.primaryDark,
                  ),
                  dataModuleStyle: const QrDataModuleStyle(
                    dataModuleShape: QrDataModuleShape.square,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Text(
              'Or read out your 6-digit PIN',
              style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
            const SizedBox(height: 8),
            FittedBox(
              child: Row(
                children: [
                  for (final ch in _pin!.split(''))
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: 40,
                      height: 52,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: AppColors.primaryLight,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        ch,
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.timer_outlined,
                  size: 15,
                  color: AppColors.textMuted,
                ),
                const SizedBox(width: 4),
                Text(
                  '$_left · single use',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
            _AttemptsInfo(errandId: widget.errand.id),
          ],
        ],
      ),
    );
  }
}

/// Shows wrong-guess count to the requester and lets them reset a lock-out.
class _AttemptsInfo extends StatelessWidget {
  final String errandId;
  const _AttemptsInfo({required this.errandId});

  @override
  Widget build(BuildContext context) => StreamBuilder<int>(
    stream: FirestoreService.instance.watchPinAttempts(errandId),
    builder: (context, snap) {
      final used = snap.data ?? 0;
      if (used == 0) return const SizedBox.shrink();
      const max = FirestoreService.maxPinAttempts;
      final locked = used >= max;
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: InfoBox(
          tone: locked ? InfoTone.danger : InfoTone.warning,
          icon: locked
              ? Icons.lock_outline_rounded
              : Icons.info_outline_rounded,
          child: Row(
            children: [
              Expanded(
                child: Text(
                  locked
                      ? 'The runner used all $max PIN attempts. If they are '
                            'with you, reset to let them try again.'
                      : 'The runner has entered $used wrong code'
                            '${used == 1 ? '' : 's'} ($max allowed).',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
              TextButton(
                onPressed: () async {
                  final ok = await confirmDialog(
                    context,
                    title: 'Reset PIN attempts?',
                    message:
                        'Only do this if the runner is in front of you and '
                        'mistyped the code.',
                    confirm: 'Reset',
                  );
                  if (!ok || !context.mounted) return;
                  await runWithProgress(
                    context,
                    () => FirestoreService.instance.resetPinAttempts(errandId),
                    success: 'PIN attempts reset. The runner can try again.',
                  );
                },
                child: const Text('Reset attempts'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

// --------------------------------------------------------------- runner side

/// Sends the code to the backend and tells the requester. The Firestore
/// rules are what actually verify it: the caller must be this errand's
/// runner, the guess must be one of at most 5 recorded attempts, and it must
/// match the private, unexpired, single-use PIN.
Future<void> _firestoreVerify(
  ErrandModel errand,
  String runnerUid,
  String pin,
) async {
  await FirestoreService.instance.confirmHandoff(
    errand.id,
    pin,
    runnerUid: runnerUid,
  );
  SocialService.instance.notify(
    toUid: errand.requesterId,
    fromUid: runnerUid,
    type: 'completed',
    title: 'Completion confirmed',
    body:
        '${errand.number}: hand-off confirmed. Please settle payment with '
        'your runner.',
    errandId: errand.id,
  );
}

/// Full-screen scanner for one errand awaiting hand-off.
class HandoffScanScreen extends StatelessWidget {
  final List<ErrandModel> candidates;
  final String runnerUid;
  const HandoffScanScreen({
    super.key,
    required this.candidates,
    required this.runnerUid,
  });

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Scan hand-off code',
    showBack: true,
    maxWidth: 640,
    body: HandoffScanner(
      candidates: candidates,
      runnerUid: runnerUid,
      onDone: () => Navigator.pop(context, true),
    ),
  );
}

/// Camera scanner + manual PIN entry. Used by the Scan tab and the screen
/// above.
///
/// Only one camera session can exist at a time, and the Scan tab stays
/// built (hidden) while other tabs and screens are shown. So the camera runs
/// only while this scanner is actually on screen: its tab is selected, no
/// other screen is on top, the app is in the foreground and the camera is
/// switched on. Stopping happens at once; starting waits for the end of the
/// frame, so a scanner that is leaving always releases the camera before
/// the one that is arriving asks for it.
class HandoffScanner extends StatefulWidget {
  final List<ErrandModel> candidates;
  final String runnerUid;
  final VoidCallback? onDone;

  /// Replaces the real camera controller in tests.
  @visibleForTesting
  final MobileScannerController? controller;

  /// Replaces the backend call in tests. Throws when the code is rejected.
  @visibleForTesting
  final Future<void> Function(ErrandModel errand, String pin)? verify;

  const HandoffScanner({
    super.key,
    required this.candidates,
    required this.runnerUid,
    this.onDone,
    this.controller,
    this.verify,
  });

  /// Clears the shared camera queue. Each widget test runs in its own fake
  /// clock, so a queue left over from an earlier test would never move.
  @visibleForTesting
  static void resetCameraQueue() => _HandoffScannerState._resetQueue();

  @override
  State<HandoffScanner> createState() => _HandoffScannerState();
}

enum _Source { qr, pin }

class _HandoffScannerState extends State<HandoffScanner>
    with WidgetsBindingObserver {
  static const _timeout = Duration(seconds: 20);

  final _pin = TextEditingController();
  final _pinFocus = FocusNode();
  late final MobileScannerController _cam =
      widget.controller ??
      MobileScannerController(
        autoStart: false, // started and stopped by _syncCamera
        // The back camera faces the requester's phone; on a laptop with one
        // camera the browser uses whichever exists.
        facing: CameraFacing.back,
        formats: const [BarcodeFormat.qrCode],
        // Repeats are filtered here instead (see _onDetect), so the same
        // code can be scanned again after "Scan again".
        detectionSpeed: DetectionSpeed.normal,
      );

  String? _selected;
  bool _camOn = true;
  bool _visible = false;
  bool _routeCurrent = true;
  bool _appActive = true;
  bool _startScheduled = false;
  Object? _startError;
  StreamSubscription<BarcodeCapture>? _codes;

  /// Only one camera session can exist at a time. Every scanner's start and
  /// stop runs through this one queue, and [_owner] is the scanner whose
  /// camera is running. A scanner that starts takes the camera from the
  /// owner first, so two can never run at once, whatever order Flutter
  /// tells them they are shown or hidden in.
  static final _ops = <Future<void> Function()>[];
  static bool _draining = false;
  static _HandoffScannerState? _owner;

  static void _resetQueue() {
    _ops.clear();
    _draining = false;
    _owner = null;
  }

  /// Set when another scanner took the camera. This scanner then waits
  /// until it has been hidden and shown again before taking it back.
  bool _preempted = false;

  bool _busy = false;
  _Source? _busySource;

  /// Set after a QR attempt: scanning waits until the user taps
  /// "Scan again", so one bad code cannot use up all PIN attempts.
  String? _qrMessage;
  bool _qrPaused = false;
  final _rejected = <String>{};
  String? _pinError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.candidates.isNotEmpty) _selected = widget.candidates.first.id;
    // Listen to the controller directly (one subscription for the life of
    // this screen) rather than through the preview widget.
    _codes = _cam.barcodes.listen(_onDetect);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = Visibility.of(context) && TickerMode.valuesOf(context).enabled;
    _routeCurrent = ModalRoute.isCurrentOf(context) ?? true;
    _syncCamera();
  }

  @override
  void didUpdateWidget(covariant HandoffScanner old) {
    super.didUpdateWidget(old);
    if (!widget.candidates.any((e) => e.id == _selected)) {
      _selected = widget.candidates.isEmpty ? null : widget.candidates.first.id;
    }
    _syncCamera();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // `inactive` is ignored: Android reports it while the camera permission
    // dialog or the notification shade is open.
    final active = switch (state) {
      AppLifecycleState.resumed => true,
      AppLifecycleState.inactive => _appActive,
      _ => false,
    };
    if (active == _appActive) return;
    _appActive = active;
    _syncCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_codes?.cancel());
    _pin.dispose();
    _pinFocus.dispose();
    // Releases the camera session, also when a start is still pending.
    _enqueue(() async {
      if (identical(_owner, this)) _owner = null;
      await _cam.dispose();
    });
    super.dispose();
  }

  // ------------------------------------------------------------- camera

  bool get _wantCamera =>
      mounted &&
      _camOn &&
      _visible &&
      _routeCurrent &&
      _appActive &&
      widget.candidates.isNotEmpty;

  /// Runs camera operations one after another, never two at once. When the
  /// queue is idle the operation starts right away (synchronously).
  static void _enqueue(Future<void> Function() op) {
    _ops.add(op);
    if (!_draining) unawaited(_drain());
  }

  static Future<void> _drain() async {
    _draining = true;
    while (_ops.isNotEmpty) {
      final op = _ops.removeAt(0);
      try {
        await op();
      } catch (_) {
        // Start errors are shown through the controller state; a failed
        // stop or dispose must not block the operations after it.
      }
    }
    _draining = false;
  }

  Future<void> _stop() async {
    if (identical(_owner, this)) _owner = null;
    if (_cam.value.isRunning) await _cam.stop();
  }

  void _syncCamera() {
    if (!_wantCamera) {
      _preempted = false;
      _enqueue(_stop);
      return;
    }
    if (_startScheduled) return;
    _startScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _startScheduled = false;
      if (_wantCamera) _enqueue(_start);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  Future<void> _start() async {
    if (!_wantCamera || _preempted) return;
    if (_cam.value.isRunning || _cam.value.isStarting) return;
    final other = _owner;
    if (other != null && !identical(other, this)) {
      other._preempted = true;
      await other._stop();
    }
    _owner = this;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await _cam.start();
        if (mounted && _startError != null) {
          setState(() => _startError = null);
        }
      } catch (e) {
        if (mounted) setState(() => _startError = e);
        return;
      }
      // Another scanner may still be letting go of the camera; it frees it
      // within a moment, so try once more before showing an error.
      final busy =
          _cam.value.error?.errorCode ==
          MobileScannerErrorCode.controllerAlreadyInitialized;
      if (!busy || !_wantCamera) break;
      await Future<void>.delayed(const Duration(milliseconds: 400));
    }
    // The scanner may have been hidden while the camera was starting.
    if (!_wantCamera) await _stop();
  }

  void _retryCamera() {
    _preempted = false;
    setState(() => _startError = null);
    _enqueue(_stop);
    _syncCamera();
  }

  void _toggleCamera() {
    setState(() {
      _camOn = !_camOn;
      _startError = null;
    });
    _syncCamera();
  }

  // -------------------------------------------------------- verification

  ErrandModel? _byId(String? id) =>
      widget.candidates.where((e) => e.id == id).firstOrNull;

  void _onDetect(BarcodeCapture capture) {
    if (_busy || _qrPaused || !_camOn) return;
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null) return;
    final parsed = FirestoreService.parseQr(raw);
    final String? problem;
    if (parsed == null) {
      problem =
          'This is not a CampusKuyog hand-off code. Scan the QR code on the '
          'requester\'s Scan tab.';
    } else if (_byId(parsed.errandId) == null) {
      problem = 'This QR code is for a different errand.';
    } else if (_rejected.contains(raw)) {
      problem =
          'This code was already rejected. Ask the requester to tap refresh '
          'on their hand-off code, then scan the new one.';
    } else {
      problem = null;
    }
    if (problem != null) {
      // Checked on the phone only; nothing is sent and no attempt is used.
      if (_qrMessage != problem) setState(() => _qrMessage = problem);
      return;
    }
    _verify(_byId(parsed!.errandId)!, parsed.pin, _Source.qr, raw: raw);
  }

  void _submitPin() {
    if (_busy) return;
    final pin = _pin.text;
    final String? problem = pin.isEmpty
        ? 'Enter the 6-digit PIN.'
        : pin.length < 6
        ? 'The PIN has 6 digits. You entered ${pin.length}.'
        : !RegExp(r'^\d{6}$').hasMatch(pin)
        ? 'The PIN can only contain numbers.'
        : null;
    if (problem != null) {
      setState(() => _pinError = problem);
      _pinFocus.requestFocus();
      return;
    }
    final errand = _byId(_selected);
    if (errand == null) {
      setState(() => _pinError = 'Choose the errand you are delivering.');
      return;
    }
    _verify(errand, pin, _Source.pin);
  }

  Future<void> _verify(
    ErrandModel errand,
    String pin,
    _Source source, {
    String? raw,
  }) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    // Once the server completes the errand, the list of errands awaiting
    // hand-off updates and this scanner leaves the screen. The navigator
    // stays, so the confirmation is shown through it.
    final nav = Navigator.of(context);
    setState(() {
      _busy = true;
      _busySource = source;
      _qrMessage = null;
      _pinError = null;
    });
    // Success is set only after the server accepted the code. (A plain
    // `String? failure;` read back as a stray value in release web builds,
    // so every variable here starts with an explicit value.)
    var verified = false;
    var failure = '';
    try {
      final verify =
          widget.verify ?? (e, p) => _firestoreVerify(e, widget.runnerUid, p);
      await verify(errand, pin).timeout(_timeout);
      verified = true;
    } on TimeoutException {
      failure =
          'Could not reach the server. Check your connection. If the errand '
          'shows as completed later, there is no need to try again.';
    } catch (e) {
      failure = errText(e);
      if (raw != null) _rejected.add(raw);
    }
    if (verified) {
      if (mounted) {
        setState(() {
          _busy = false;
          _busySource = null;
          _pin.clear();
        });
      }
      final ctx = nav.context;
      if (ctx.mounted) await _showSuccess(ctx, errand, source);
      if (mounted) widget.onDone?.call();
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _busySource = null;
      if (source == _Source.qr) {
        _qrMessage = failure;
        _qrPaused = true;
      } else {
        _pinError = failure;
        _pin.clear();
      }
    });
  }

  static Future<void> _showSuccess(
    BuildContext context,
    ErrandModel errand,
    _Source source,
  ) => showDialog<void>(
    context: context,
    builder: (c) => AlertDialog(
      icon: const Icon(
        Icons.check_circle_rounded,
        color: AppColors.success,
        size: 56,
      ),
      title: Text(
        source == _Source.qr ? 'QR code verified' : 'PIN verified',
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
      content: Text(
        'Hand-off confirmed. ${errand.number} was completed at '
        '${fmtTime(DateTime.now().millisecondsSinceEpoch)}. '
        'The requester will now settle payment.',
        textAlign: TextAlign.center,
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(c),
          child: const Text('Done'),
        ),
      ],
    ),
  );

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    if (widget.candidates.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(20),
        children: const [
          CardBox(
            child: EmptyState(
              icon: Icons.qr_code_scanner_rounded,
              title: 'Nothing to scan yet',
              message:
                  'When you are at the drop-off for an accepted errand, scan '
                  'the requester\'s QR code here to confirm completion.',
            ),
          ),
        ],
      );
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
        _errandPicker(),
        const SizedBox(height: 18),
        const _Heading(
          'Scan the requester\'s QR code',
          'Position the QR code inside the frame.',
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, c) {
            final side = math.min(c.maxWidth, 420.0);
            return Center(
              child: SizedBox.square(
                dimension: side,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: ColoredBox(
                    color: AppColors.primaryDark,
                    child: _camOn ? _cameraView() : _cameraOff(),
                  ),
                ),
              ),
            );
          },
        ),
        ValueListenableBuilder<MobileScannerState>(
          valueListenable: _cam,
          builder: (context, state, _) {
            final running = _camOn && state.isRunning;
            final torch = running && state.torchState != TorchState.unavailable;
            final canSwitch = running && (state.availableCameras ?? 0) > 1;
            return Row(
              children: [
                if (torch)
                  IconButton(
                    tooltip: state.torchState == TorchState.on
                        ? 'Turn flashlight off'
                        : 'Turn flashlight on',
                    onPressed: () => _cam.toggleTorch(),
                    icon: Icon(
                      state.torchState == TorchState.on
                          ? Icons.flash_on_rounded
                          : Icons.flash_off_rounded,
                      color: AppColors.primary,
                    ),
                  ),
                if (canSwitch)
                  IconButton(
                    tooltip: 'Switch camera',
                    onPressed: () => _cam.switchCamera(),
                    icon: const Icon(
                      Icons.cameraswitch_outlined,
                      color: AppColors.primary,
                    ),
                  ),
                const Spacer(),
                TextButton.icon(
                  onPressed: _busySource == _Source.qr ? null : _toggleCamera,
                  icon: Icon(
                    _camOn
                        ? Icons.videocam_off_outlined
                        : Icons.videocam_outlined,
                  ),
                  label: Text(_camOn ? 'Turn camera off' : 'Turn camera on'),
                ),
              ],
            );
          },
        ),
        if (_qrMessage != null)
          InfoBox(
            tone: InfoTone.danger,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _qrMessage!,
                    style: const TextStyle(fontSize: 13, height: 1.45),
                  ),
                ),
                if (_qrPaused)
                  TextButton(
                    onPressed: () => setState(() {
                      _qrPaused = false;
                      _qrMessage = null;
                    }),
                    child: const Text('Scan again'),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 10),
        const _OrDivider(),
        const SizedBox(height: 14),
        const _Heading(
          'Enter 6-digit PIN',
          'Ask the requester to read out the PIN under their QR code.',
        ),
        const SizedBox(height: 14),
        CardBox(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PinCodeField(
                controller: _pin,
                focusNode: _pinFocus,
                enabled: !_busy,
                hasError: _pinError != null,
                onChanged: (_) {
                  if (_pinError != null) setState(() => _pinError = null);
                },
                onSubmitted: (_) => _submitPin(),
              ),
              if (_pinError != null) ...[
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: AppColors.danger,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _pinError!,
                        style: const TextStyle(
                          color: AppColors.danger,
                          fontSize: 13,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
              CustomButton(
                label: 'Confirm PIN',
                icon: Icons.check_rounded,
                isLoading: _busySource == _Source.pin,
                onPressed: _busy ? null : _submitPin,
              ),
            ],
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(top: 4),
          child: Text(
            'Codes are single-use and expire after 10 minutes. You have 5 '
            'attempts per errand.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
        ),
      ],
    );
  }

  Widget _errandPicker() {
    if (widget.candidates.length > 1) {
      return DropdownButtonFormField<String>(
        isExpanded: true,
        initialValue: _selected,
        decoration: const InputDecoration(labelText: 'Errand'),
        items: [
          for (final e in widget.candidates)
            DropdownMenuItem(
              value: e.id,
              child: Text(
                '${e.number} · ${e.displayTitle}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: _busy ? null : (v) => setState(() => _selected = v),
      );
    }
    final e = widget.candidates.first;
    return Row(
      children: [
        const Icon(
          Icons.assignment_turned_in_outlined,
          size: 18,
          color: AppColors.textMuted,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                const TextSpan(text: 'Confirming '),
                TextSpan(
                  text: e.number,
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                TextSpan(text: ' · ${e.displayTitle}'),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13.5, color: AppColors.textMuted),
          ),
        ),
      ],
    );
  }

  Widget _cameraView() => ValueListenableBuilder<MobileScannerState>(
    valueListenable: _cam,
    builder: (context, state, _) {
      final error = _startError ?? state.error;
      return Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _cam,
            fit: BoxFit.cover, // fills the square without stretching
            placeholderBuilder: (_) => const SizedBox.shrink(),
            errorBuilder: (_, _) => const SizedBox.shrink(),
          ),
          if (error != null)
            _cameraError(error)
          else if (!state.isRunning)
            // Paused while covered by another screen or dialog: show the
            // plain background, not a spinner that never ends.
            _wantCamera
                ? const _CameraMessage(
                    icon: null,
                    title: 'Starting camera…',
                    busy: true,
                  )
                : const SizedBox.shrink()
          else ...[
            const IgnorePointer(child: CustomPaint(painter: _FramePainter())),
            if (_busySource == _Source.qr)
              const ColoredBox(
                color: Color(0xB3000000),
                child: _CameraMessage(
                  icon: null,
                  title: 'Checking code…',
                  busy: true,
                ),
              ),
          ],
        ],
      );
    },
  );

  Widget _cameraError(Object error) {
    final code = error is MobileScannerException ? error.errorCode : null;
    return switch (code) {
      MobileScannerErrorCode.permissionDenied => _CameraMessage(
        icon: Icons.no_photography_outlined,
        title: 'Camera access is blocked',
        body:
            'Allow camera access for CampusKuyog in your phone\'s Settings, '
            'then tap Try again. You can also enter the PIN below.',
        action: ('Try again', _retryCamera),
      ),
      MobileScannerErrorCode.unsupported => const _CameraMessage(
        icon: Icons.no_photography_outlined,
        title: 'No camera available',
        body: 'This device cannot scan QR codes. Enter the PIN below instead.',
      ),
      _ => _CameraMessage(
        icon: Icons.no_photography_outlined,
        title: 'The camera could not start',
        body:
            'Another app may be using it. Close that app and tap Try again, '
            'or enter the PIN below.',
        action: ('Try again', _retryCamera),
      ),
    };
  }

  Widget _cameraOff() => _CameraMessage(
    icon: Icons.videocam_off_outlined,
    title: 'Camera is off',
    body: 'Turn it on to scan, or enter the PIN below.',
    action: ('Turn camera on', _toggleCamera),
  );
}

class _Heading extends StatelessWidget {
  final String title;
  final String subtitle;
  const _Heading(this.title, this.subtitle);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w800,
          color: AppColors.text,
        ),
      ),
      const SizedBox(height: 2),
      Text(
        subtitle,
        style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
      ),
    ],
  );
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) => const Row(
    children: [
      Expanded(child: Divider(color: AppColors.border)),
      Padding(
        padding: EdgeInsets.symmetric(horizontal: 12),
        child: Text(
          'or',
          style: TextStyle(
            color: AppColors.textMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      Expanded(child: Divider(color: AppColors.border)),
    ],
  );
}

/// Message shown inside the camera square (starting, off, errors, busy).
class _CameraMessage extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String? body;
  final bool busy;
  final (String, VoidCallback)? action;
  const _CameraMessage({
    required this.icon,
    required this.title,
    this.body,
    this.busy = false,
    this.action,
  });

  @override
  Widget build(BuildContext context) => Container(
    color: busy ? null : AppColors.primaryDark,
    padding: const EdgeInsets.all(24),
    alignment: Alignment.center,
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy)
            const SizedBox(
              width: 32,
              height: 32,
              child: CircularProgressIndicator(
                color: Colors.white,
                strokeWidth: 3,
              ),
            )
          else if (icon != null)
            Icon(icon, color: Colors.white70, size: 36),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          if (body != null) ...[
            const SizedBox(height: 6),
            Text(
              body!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ],
          if (action != null) ...[
            const SizedBox(height: 14),
            OutlinedButton(
              onPressed: action!.$2,
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: Colors.white54),
                minimumSize: const Size(120, 44),
              ),
              child: Text(action!.$1),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Four yellow corner brackets marking where to hold the QR code.
class _FramePainter extends CustomPainter {
  const _FramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide * 0.62;
    final r = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: side,
      height: side,
    );
    final arm = side * 0.16;
    final p = Paint()
      ..color = AppColors.accent
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    for (final (corner, dx, dy) in [
      (r.topLeft, 1.0, 1.0),
      (r.topRight, -1.0, 1.0),
      (r.bottomLeft, 1.0, -1.0),
      (r.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawLine(corner, corner + Offset(arm * dx, 0), p);
      canvas.drawLine(corner, corner + Offset(0, arm * dy), p);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
