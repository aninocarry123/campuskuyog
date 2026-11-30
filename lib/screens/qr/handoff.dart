import 'dart:async';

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
                  if (!ok) return;
                  try {
                    await FirestoreService.instance.resetPinAttempts(errandId);
                  } catch (e) {
                    if (context.mounted) showMsg(context, errText(e));
                  }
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

/// Validates the code against the errand (rules check PIN + expiry) and
/// notifies the requester. Returns true on success.
Future<bool> confirmHandoffCode(
  BuildContext context,
  ErrandModel errand,
  String runnerUid,
  String pin,
) async {
  try {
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
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          icon: const Icon(
            Icons.check_circle_rounded,
            color: AppColors.success,
            size: 56,
          ),
          title: const Text(
            'Errand completed!',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          content: Text(
            '${errand.number} was confirmed at ${fmtTime(DateTime.now().millisecondsSinceEpoch)}. '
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
    }
    return true;
  } catch (e) {
    if (context.mounted) showMsg(context, errText(e));
    return false;
  }
}

/// Full-screen scanner for one or more errands awaiting hand-off.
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
class HandoffScanner extends StatefulWidget {
  final List<ErrandModel> candidates;
  final String runnerUid;
  final VoidCallback? onDone;
  const HandoffScanner({
    super.key,
    required this.candidates,
    required this.runnerUid,
    this.onDone,
  });
  @override
  State<HandoffScanner> createState() => _HandoffScannerState();
}

class _HandoffScannerState extends State<HandoffScanner> {
  final _pin = TextEditingController();
  late final MobileScannerController _cam = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  String? _selected;
  bool _busy = false;
  bool _camOn = true;
  String? _lastRaw;

  @override
  void initState() {
    super.initState();
    if (widget.candidates.isNotEmpty) _selected = widget.candidates.first.id;
  }

  @override
  void didUpdateWidget(covariant HandoffScanner old) {
    super.didUpdateWidget(old);
    if (!widget.candidates.any((e) => e.id == _selected)) {
      _selected = widget.candidates.isEmpty ? null : widget.candidates.first.id;
    }
  }

  @override
  void dispose() {
    _pin.dispose();
    _cam.dispose();
    super.dispose();
  }

  ErrandModel? _byId(String? id) =>
      widget.candidates.where((e) => e.id == id).firstOrNull;

  Future<void> _submit(ErrandModel? e, String pin) async {
    if (_busy) return;
    if (e == null) {
      showMsg(context, 'This code belongs to a different errand.');
      return;
    }
    setState(() => _busy = true);
    final ok = await confirmHandoffCode(context, e, widget.runnerUid, pin);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      _pin.clear();
      widget.onDone?.call();
    }
  }

  void _onDetect(BarcodeCapture capture) {
    final raw = capture.barcodes.firstOrNull?.rawValue;
    if (raw == null || raw == _lastRaw || _busy) return;
    _lastRaw = raw;
    final parsed = FirestoreService.parseQr(raw);
    if (parsed == null) {
      showMsg(context, 'Not a CampusKuyog hand-off code.');
      return;
    }
    _submit(_byId(parsed.errandId), parsed.pin);
  }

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
      children: [
        if (widget.candidates.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: DropdownButtonFormField<String>(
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
              onChanged: (v) => setState(() => _selected = v),
            ),
          )
        else
          InfoBox.text(
            'Confirming ${widget.candidates.first.number} · '
            '${widget.candidates.first.displayTitle}',
            icon: Icons.assignment_turned_in_outlined,
          ),
        ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: AspectRatio(
            aspectRatio: 1,
            child: _camOn
                ? Stack(
                    fit: StackFit.expand,
                    children: [
                      MobileScanner(
                        controller: _cam,
                        onDetect: _onDetect,
                        errorBuilder: (context, error) => _CameraError(
                          message:
                              error.errorDetails?.message ??
                              'Camera unavailable (${error.errorCode.name}).',
                        ),
                      ),
                      IgnorePointer(
                        child: Center(
                          child: Container(
                            width: 220,
                            height: 220,
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: AppColors.accent,
                                width: 4,
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_busy)
                        const ColoredBox(
                          color: Color(0x88000000),
                          child: Loading(),
                        ),
                    ],
                  )
                : const _CameraError(message: 'Camera turned off.'),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: () {
              setState(() => _camOn = !_camOn);
              _lastRaw = null;
            },
            icon: Icon(
              _camOn ? Icons.videocam_off_outlined : Icons.videocam_outlined,
            ),
            label: Text(_camOn ? 'Turn camera off' : 'Turn camera on'),
          ),
        ),
        const SectionLabel('Or enter the PIN'),
        CardBox(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              TextField(
                controller: _pin,
                keyboardType: TextInputType.number,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 24,
                  letterSpacing: 10,
                  fontWeight: FontWeight.w800,
                ),
                decoration: const InputDecoration(
                  hintText: '000000',
                  counterText: '',
                ),
                onSubmitted: (v) => _submit(_byId(_selected), v),
              ),
              const SizedBox(height: 12),
              CustomButton(
                label: 'Confirm PIN',
                icon: Icons.check_rounded,
                isLoading: _busy,
                onPressed: () => _submit(_byId(_selected), _pin.text),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _CameraError extends StatelessWidget {
  final String message;
  const _CameraError({required this.message});
  @override
  Widget build(BuildContext context) => Container(
    color: AppColors.primaryDark,
    padding: const EdgeInsets.all(24),
    alignment: Alignment.center,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(
          Icons.no_photography_outlined,
          color: Colors.white70,
          size: 40,
        ),
        const SizedBox(height: 10),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white),
        ),
        const SizedBox(height: 6),
        const Text(
          'Use the PIN field below instead.',
          style: TextStyle(color: Colors.white70, fontSize: 12.5),
        ),
      ],
    ),
  );
}
