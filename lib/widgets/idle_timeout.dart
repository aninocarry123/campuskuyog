import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Ends the session after a period with no taps, scrolls or key presses.
///
/// Wraps a signed-in area of the app (student or admin shell). Any pointer
/// or key event counts as activity. Time spent with the app in the
/// background counts too: when the app comes back after [timeout], the
/// session ends straight away, so a phone left unlocked on a desk does not
/// keep an account open.
class IdleTimeout extends StatefulWidget {
  final Duration timeout;

  /// Called once when the time runs out (normally: tell the user, then log
  /// out).
  final Future<void> Function() onTimeout;
  final Widget child;

  /// Clock used for the elapsed-time check; replaceable in tests.
  final DateTime Function() now;

  const IdleTimeout({
    super.key,
    required this.timeout,
    required this.onTimeout,
    required this.child,
    this.now = DateTime.now,
  });

  @override
  State<IdleTimeout> createState() => _IdleTimeoutState();
}

class _IdleTimeoutState extends State<IdleTimeout>
    with WidgetsBindingObserver {
  Timer? _timer;
  late DateTime _lastActive;
  bool _fired = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_onKey);
    _touch();
  }

  @override
  void dispose() {
    _timer?.cancel();
    HardwareKeyboard.instance.removeHandler(_onKey);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool _onKey(KeyEvent _) {
    _touch();
    return false; // never swallow the key
  }

  void _touch() {
    if (_fired) return;
    _lastActive = widget.now();
    _timer?.cancel();
    _timer = Timer(widget.timeout, _expire);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    if (widget.now().difference(_lastActive) >= widget.timeout) {
      _expire();
    } else {
      _touch();
    }
  }

  void _expire() {
    if (_fired || !mounted) return;
    _fired = true;
    _timer?.cancel();
    widget.onTimeout();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) => _touch(),
    onPointerSignal: (_) => _touch(),
    child: widget.child,
  );
}
