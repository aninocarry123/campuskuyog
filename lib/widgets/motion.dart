import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Whether the platform asked for reduced motion (accessibility setting).
bool reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Fades, slides and optionally scales [child] in while [animation] moves
/// through the [start]..[end] slice of its 0..1 range.
///
/// Several of these driven by one controller give a staggered entrance
/// without any timers.
class StaggeredEntrance extends StatelessWidget {
  final Animation<double> animation;
  final double start;
  final double end;
  final Offset offset;
  final double scaleFrom;
  final Curve curve;
  final Widget child;

  const StaggeredEntrance({
    super.key,
    required this.animation,
    required this.child,
    this.start = 0,
    this.end = 1,
    this.offset = const Offset(0, 18),
    this.scaleFrom = 1,
    this.curve = Curves.easeOutCubic,
  });

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final raw = animation.value;
      final fade = Interval(start, end, curve: Curves.easeOut).transform(raw);
      final move = Interval(start, end, curve: curve).transform(raw);
      if (fade >= 1 && move >= 1) return child!;
      final scale = scaleFrom + (1 - scaleFrom) * move;
      return Opacity(
        opacity: fade.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: offset * (1 - move),
          child: scale == 1
              ? child
              : Transform.scale(scale: scale, child: child),
        ),
      );
    },
  );
}

/// Runs a looping 0..1 clock and hands it to [builder]. The clock stays at
/// 0 when the user prefers reduced motion. Repaints are isolated.
class LoopingAnimation extends StatefulWidget {
  final Duration period;
  final Widget? child;
  final Widget Function(BuildContext context, double t, Widget? child)
  builder;

  const LoopingAnimation({
    super.key,
    required this.period,
    required this.builder,
    this.child,
  });

  @override
  State<LoopingAnimation> createState() => _LoopingAnimationState();
}

class _LoopingAnimationState extends State<LoopingAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.period,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (reduceMotion(context)) {
      _c
        ..stop()
        ..value = 0;
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) => widget.builder(context, _c.value, child),
    ),
  );
}

/// Gently bobs [child] up and down. [phase] (0..1) offsets the cycle so
/// neighbouring elements don't move in lockstep.
class FloatingMotion extends StatelessWidget {
  final Widget child;
  final double amplitude;
  final Duration period;
  final double phase;

  const FloatingMotion({
    super.key,
    required this.child,
    this.amplitude = 5,
    this.period = const Duration(milliseconds: 3200),
    this.phase = 0,
  });

  @override
  Widget build(BuildContext context) => LoopingAnimation(
    period: period,
    child: child,
    builder: (context, t, child) => Transform.translate(
      offset: Offset(0, math.sin((t + phase) * 2 * math.pi) * amplitude),
      child: child,
    ),
  );
}
