import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../utils/app_colors.dart';
import '../utils/app_constants.dart';
import '../utils/app_routes.dart';
import '../utils/responsive.dart';
import '../widgets/motion.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

/// The three services highlighted in the hero.
const _services = [
  (Icons.lunch_dining_rounded, 'Food', 'Delivery', 'Food delivery'),
  (Icons.local_printshop_rounded, 'Printing', 'Pickups', 'Printing pickups'),
  (Icons.backpack_rounded, 'Errands', 'On campus', 'Campus errands'),
];

const _features = [
  (
    Icons.lunch_dining_rounded,
    'Canteen orders',
    'Get your meal delivered between classes.',
  ),
  (
    Icons.local_printshop_rounded,
    'Printing pickups',
    'A runner grabs your photocopies for you.',
  ),
  (
    Icons.upload_file_rounded,
    'Document drop-offs',
    'Forms delivered to offices, confirmed by QR.',
  ),
  (
    Icons.verified_user_rounded,
    'Verified students only',
    'Every user is checked by USG / OSA.',
  ),
];

/// Hero gradient: a touch deeper than [AppColors.gradient] for more depth.
const _heroGradient = LinearGradient(
  colors: [AppColors.primaryDark, AppColors.primary, AppColors.primaryMid],
  stops: [0, 0.55, 1],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

class _WelcomeScreenState extends State<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1700),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (reduceMotion(context)) {
      _intro.value = 1;
    } else {
      _intro.forward();
    }
  }

  @override
  void dispose() {
    _intro.dispose();
    super.dispose();
  }

  Widget _in(
    double start,
    double end,
    Widget child, {
    Offset offset = const Offset(0, 18),
    double scaleFrom = 1,
    Curve curve = Curves.easeOutCubic,
  }) => StaggeredEntrance(
    animation: _intro,
    start: start,
    end: end,
    offset: offset,
    scaleFrom: scaleFrom,
    curve: curve,
    child: child,
  );

  @override
  Widget build(BuildContext context) {
    final desktop = !Responsive.isMobile(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: desktop ? _wide(context) : _narrow(context),
    );
  }

  // ---------------------------------------------------------------- mobile

  Widget _narrow(BuildContext context) => CustomScrollView(
    slivers: [
      SliverToBoxAdapter(child: _hero(context)),
      SliverFillRemaining(
        hasScrollBody: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [_Actions(intro: _intro, entrance: _in)],
          ),
        ),
      ),
    ],
  );

  Widget _hero(BuildContext context) => ClipRRect(
    borderRadius: const BorderRadius.vertical(bottom: Radius.circular(36)),
    child: DecoratedBox(
      decoration: const BoxDecoration(gradient: _heroGradient),
      child: Stack(
        children: [
          ..._glows(),
          SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 32, 20, 32),
              child: Column(
                children: [
                  _in(
                    0,
                    0.45,
                    const _HeroMark(size: 88),
                    offset: const Offset(0, 24),
                    scaleFrom: 0.6,
                    curve: Curves.easeOutBack,
                  ),
                  const SizedBox(height: 22),
                  _in(0.15, 0.5, const _Wordmark(fontSize: 32)),
                  const SizedBox(height: 8),
                  _in(
                    0.25,
                    0.6,
                    Text(
                      AppConstants.tagline,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.8),
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        letterSpacing: 0.2,
                      ),
                    ),
                    offset: const Offset(0, 12),
                  ),
                  const SizedBox(height: 28),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 400),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (var i = 0; i < _services.length; i++) ...[
                          if (i > 0) const SizedBox(width: 12),
                          Expanded(
                            child: _in(
                              0.35 + i * 0.08,
                              0.75 + i * 0.08,
                              FloatingMotion(
                                amplitude: 3,
                                period: const Duration(milliseconds: 3600),
                                phase: i / _services.length,
                                child: _ServiceTile(
                                  icon: _services[i].$1,
                                  title: _services[i].$2,
                                  caption: _services[i].$3,
                                  semantics: _services[i].$4,
                                ),
                              ),
                              offset: const Offset(0, 28),
                              scaleFrom: 0.88,
                              curve: Curves.easeOutBack,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  /// Soft, static light blobs that give the flat gradient some depth.
  List<Widget> _glows() => [
    Positioned(
      top: -90,
      right: -70,
      child: _Glow(size: 260, color: Colors.white.withValues(alpha: 0.10)),
    ),
    Positioned(
      bottom: -110,
      left: -80,
      child: _Glow(
        size: 280,
        color: AppColors.accent.withValues(alpha: 0.12),
      ),
    ),
  ];

  // --------------------------------------------------------------- desktop

  Widget _wide(BuildContext context) => Row(
    children: [
      Expanded(
        flex: 5,
        child: DecoratedBox(
          decoration: const BoxDecoration(gradient: _heroGradient),
          child: Stack(
            children: [
              ..._glows(),
              SafeArea(
                child: _ScrollCentered(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 56,
                    vertical: 40,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _in(
                        0,
                        0.4,
                        const _HeroMark(size: 72),
                        scaleFrom: 0.6,
                        curve: Curves.easeOutBack,
                      ),
                      const SizedBox(height: 28),
                      _in(
                        0.12,
                        0.5,
                        const Text(
                          'Campus errands,\ndone by peers.',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 44,
                            height: 1.1,
                            letterSpacing: -0.8,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      _in(
                        0.22,
                        0.58,
                        Text(
                          'Post a quick errand or earn rewards and recognition '
                          'hours by helping fellow students.',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.78),
                            fontSize: 16,
                            height: 1.5,
                          ),
                        ),
                      ),
                      const SizedBox(height: 36),
                      for (var i = 0; i < _features.length; i++)
                        _in(
                          0.32 + i * 0.08,
                          0.7 + i * 0.08,
                          _Feature(
                            _features[i].$1,
                            _features[i].$2,
                            _features[i].$3,
                          ),
                          offset: const Offset(-20, 0),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      Expanded(
        flex: 4,
        child: _ScrollCentered(
          padding: const EdgeInsets.all(32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _Actions(intro: _intro, entrance: _in),
            ),
          ),
        ),
      ),
    ],
  );
}

// ------------------------------------------------------------------ pieces

typedef _Entrance =
    Widget Function(
      double start,
      double end,
      Widget child, {
      Offset offset,
      double scaleFrom,
      Curve curve,
    });

/// "Campus" in white, "Kuyog" in the brand gold.
class _Wordmark extends StatelessWidget {
  final double fontSize;
  const _Wordmark({required this.fontSize});

  @override
  Widget build(BuildContext context) {
    const name = AppConstants.appName;
    final split = name.indexOf('Kuyog');
    final style = TextStyle(
      fontSize: fontSize,
      fontWeight: FontWeight.w800,
      letterSpacing: -0.6,
      color: Colors.white,
      height: 1.1,
    );
    return Text.rich(
      split <= 0
          ? TextSpan(text: name)
          : TextSpan(
              children: [
                TextSpan(text: name.substring(0, split)),
                TextSpan(
                  text: name.substring(split),
                  style: const TextStyle(color: AppColors.accent),
                ),
              ],
            ),
      style: style,
      textAlign: TextAlign.center,
    );
  }
}

/// The running-figure logo on a frosted tile, floating above a softly
/// breathing gold halo.
class _HeroMark extends StatelessWidget {
  final double size;
  const _HeroMark({required this.size});

  @override
  Widget build(BuildContext context) {
    final tile = Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.32),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.24),
            Colors.white.withValues(alpha: 0.06),
          ],
        ),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.32),
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.18),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Icon(
        Icons.directions_run_rounded,
        color: AppColors.accent,
        size: size * 0.58,
        semanticLabel: '${AppConstants.appName} logo',
      ),
    );

    final halo = size * 1.7;
    return SizedBox(
      width: halo,
      height: halo,
      child: LoopingAnimation(
        period: const Duration(milliseconds: 3400),
        child: tile,
        builder: (context, t, tile) {
          final wave = math.sin(t * 2 * math.pi);
          return Stack(
            alignment: Alignment.center,
            children: [
              Transform.scale(
                scale: 0.92 + 0.08 * (wave + 1) / 2,
                child: _Glow(
                  size: halo,
                  color: AppColors.accent.withValues(
                    alpha: 0.18 + 0.08 * (wave + 1) / 2,
                  ),
                ),
              ),
              Transform.translate(
                offset: Offset(0, wave * 6),
                child: Transform.rotate(angle: wave * 0.035, child: tile),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// A frosted feature tile: gold icon badge, title and caption.
class _ServiceTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String caption;
  final String semantics;

  const _ServiceTile({
    required this.icon,
    required this.title,
    required this.caption,
    required this.semantics,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    label: semantics,
    excludeSemantics: true,
    child: Container(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.16),
            Colors.white.withValues(alpha: 0.06),
          ],
        ),
        border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.10),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFFE68A), AppColors.accentDark],
              ),
              boxShadow: [
                BoxShadow(
                  color: AppColors.accentDark.withValues(alpha: 0.45),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Icon(icon, size: 24, color: AppColors.primaryDark),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            caption,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.7),
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    ),
  );
}

/// A soft radial light spot.
class _Glow extends StatelessWidget {
  final double size;
  final Color color;
  const _Glow({required this.size, required this.color});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    ),
  );
}

/// Vertically centers [child] when there is room, and scrolls instead of
/// overflowing when the window is too short.
class _ScrollCentered extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const _ScrollCentered({required this.child, required this.padding});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => SingleChildScrollView(
      padding: padding,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: (c.maxHeight - padding.vertical).clamp(0, double.infinity),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [child],
        ),
      ),
    ),
  );
}

class _Feature extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  const _Feature(this.icon, this.title, this.body);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Row(
      children: [
        Container(
          width: 46,
          height: 46,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            color: Colors.white.withValues(alpha: 0.12),
            border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
          ),
          child: Icon(icon, color: AppColors.accent),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                body,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.72),
                  fontSize: 13,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Actions extends StatelessWidget {
  final Animation<double> intro;
  final _Entrance entrance;
  const _Actions({required this.intro, required this.entrance});

  static final _buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(16),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      entrance(
        0.5,
        0.82,
        Row(
          children: [
            const Flexible(
              child: Text(
                'Kumusta!',
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _WavingHand(intro: intro),
          ],
        ),
      ),
      const SizedBox(height: 6),
      entrance(
        0.55,
        0.86,
        const Text(
          'Log in or create your student account to get started.',
          style: TextStyle(
            color: AppColors.textMuted,
            fontSize: 15,
            height: 1.45,
          ),
        ),
      ),
      const SizedBox(height: 26),
      entrance(
        0.62,
        0.92,
        DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: AppColors.primary.withValues(alpha: 0.28),
                blurRadius: 18,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: SizedBox(
            height: 54,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(shape: _buttonShape),
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.studentAuth),
              icon: const Icon(Icons.login_rounded),
              label: const Text('Log in', style: TextStyle(fontSize: 15.5)),
            ),
          ),
        ),
      ),
      const SizedBox(height: 12),
      entrance(
        0.68,
        0.97,
        SizedBox(
          height: 54,
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.accent,
              foregroundColor: AppColors.primaryDark,
              shape: _buttonShape,
            ),
            onPressed: () => Navigator.pushNamed(
              context,
              AppRoutes.studentAuth,
              arguments: 'register',
            ),
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text(
              'Create student account',
              style: TextStyle(fontSize: 15.5),
            ),
          ),
        ),
      ),
      const SizedBox(height: 24),
      entrance(
        0.74,
        1,
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Divider(color: AppColors.border, height: 1),
            const SizedBox(height: 10),
            TextButton.icon(
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.adminAccess),
              icon: const Icon(Icons.admin_panel_settings_outlined),
              label: const Text('USG / OSA administrator access'),
            ),
          ],
        ),
        offset: const Offset(0, 10),
      ),
    ],
  );
}

/// The 👋 waves twice as the greeting arrives, then rests.
class _WavingHand extends StatelessWidget {
  final Animation<double> intro;
  const _WavingHand({required this.intro});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: intro,
    child: const Text('👋', style: TextStyle(fontSize: 26)),
    builder: (context, child) {
      final t = const Interval(0.6, 1).transform(intro.value);
      final angle = math.sin(t * 4 * math.pi) * 0.35 * (1 - t);
      return Transform.rotate(
        angle: angle,
        alignment: const Alignment(0.4, 0.8),
        child: child,
      );
    },
  );
}
