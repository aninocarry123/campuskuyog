import 'package:flutter/material.dart';

enum ScreenSize { mobile, tablet, desktop }

/// Breakpoints: mobile < 600 <= tablet < 1024 <= desktop.
class Responsive {
  static const double tabletMin = 600;
  static const double desktopMin = 1024;

  static ScreenSize sizeFor(double width) {
    if (width >= desktopMin) return ScreenSize.desktop;
    if (width >= tabletMin) return ScreenSize.tablet;
    return ScreenSize.mobile;
  }

  static ScreenSize of(BuildContext context) =>
      sizeFor(MediaQuery.sizeOf(context).width);

  static bool isMobile(BuildContext context) =>
      of(context) == ScreenSize.mobile;
  static bool isTablet(BuildContext context) =>
      of(context) == ScreenSize.tablet;
  static bool isDesktop(BuildContext context) =>
      of(context) == ScreenSize.desktop;

  /// Horizontal page padding per size.
  static double gutter(BuildContext context) => switch (of(context)) {
    ScreenSize.mobile => 16,
    ScreenSize.tablet => 24,
    ScreenSize.desktop => 32,
  };
}

/// Builds different widgets for each size using the widget's own constraints.
class ResponsiveBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, ScreenSize size) builder;
  const ResponsiveBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => builder(context, Responsive.sizeFor(c.maxWidth)),
  );
}

/// Centers content and limits its width (avoids stretched mobile layouts).
class ContentWidth extends StatelessWidget {
  final Widget child;
  final double maxWidth;
  const ContentWidth({super.key, required this.child, this.maxWidth = 1200});

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// Simple wrapping grid: picks a column count from the available width.
class ResponsiveGrid extends StatelessWidget {
  final List<Widget> children;
  final double minItemWidth;
  final double spacing;
  final int maxColumns;

  /// Vertical gap between rows; defaults to [spacing]. Use 0 for children
  /// that already carry a bottom margin (e.g. CardBox).
  final double? runSpacing;
  const ResponsiveGrid({
    super.key,
    required this.children,
    this.minItemWidth = 320,
    this.spacing = 16,
    this.maxColumns = 4,
    this.runSpacing,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final cols = ((c.maxWidth + spacing) / (minItemWidth + spacing))
          .floor()
          .clamp(1, maxColumns);
      final w = (c.maxWidth - spacing * (cols - 1)) / cols;
      return Wrap(
        spacing: spacing,
        runSpacing: runSpacing ?? spacing,
        children: [
          for (final child in children) SizedBox(width: w, child: child),
        ],
      );
    },
  );
}
