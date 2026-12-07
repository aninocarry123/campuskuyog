import 'package:flutter/material.dart';

const _duration = Duration(milliseconds: 220);
const _rise = Offset(0, 0.015);

/// An [IndexedStack] whose newly selected page fades and rises in slightly.
/// Every page stays alive (scroll position, live data and typed text are
/// kept), so switching tabs is smooth without reloading. Turned off when the
/// device asks for reduced motion.
class FadeIndexedStack extends StatefulWidget {
  final int index;
  final List<Widget> children;
  const FadeIndexedStack({
    super.key,
    required this.index,
    required this.children,
  });

  @override
  State<FadeIndexedStack> createState() => _FadeIndexedStackState();
}

class _FadeIndexedStackState extends State<FadeIndexedStack>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: _duration,
    value: 1,
  );
  late final _curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  late final _offset = Tween(begin: _rise, end: Offset.zero).animate(_curve);

  @override
  void didUpdateWidget(FadeIndexedStack old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _c.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curve,
    child: SlideTransition(
      position: _offset,
      child: IndexedStack(index: widget.index, children: widget.children),
    ),
  );
}

/// Fades and rises its child in once when it first appears. Give it a new
/// key to replay, e.g. `PageFadeIn(key: ValueKey(tab), child: page)`.
class PageFadeIn extends StatefulWidget {
  final Widget child;
  const PageFadeIn({super.key, required this.child});

  @override
  State<PageFadeIn> createState() => _PageFadeInState();
}

class _PageFadeInState extends State<PageFadeIn>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: _duration);
  late final _curve = CurvedAnimation(parent: _c, curve: Curves.easeOutCubic);
  late final _offset = Tween(begin: _rise, end: Offset.zero).animate(_curve);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_c.isDismissed) {
      if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
        _c.value = 1;
      } else {
        _c.forward();
      }
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _curve,
    child: SlideTransition(position: _offset, child: widget.child),
  );
}
