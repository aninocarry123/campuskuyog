import 'dart:async';

import 'package:flutter/material.dart';

import '../utils/app_colors.dart';
import '../utils/ui.dart';

const List<BoxShadow> kSoftShadow = [
  BoxShadow(color: Color(0x0D111827), blurRadius: 18, offset: Offset(0, 6)),
];

// ------------------------------------------------------------------ shell

class BrandMark extends StatelessWidget {
  final double size;
  const BrandMark({super.key, this.size = 38});
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      gradient: AppColors.gradient,
      borderRadius: BorderRadius.circular(size * 0.3),
    ),
    child: Icon(
      Icons.directions_run_rounded,
      color: AppColors.accent,
      size: size * 0.58,
    ),
  );
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  const _RoundButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      color: Colors.white,
      shape: const CircleBorder(side: BorderSide(color: AppColors.border)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, size: 20, color: AppColors.text),
        ),
      ),
    ),
  );
}

/// App bar + centered, width-limited body used by every screen.
class AppShell extends StatelessWidget {
  final String title;
  final Widget body;
  final bool showBack;
  final VoidCallback? onLogout;
  final VoidCallback? onHelp;
  final Widget? bottomNavigationBar;
  final double maxWidth;
  final List<Widget> actions;

  const AppShell({
    super.key,
    required this.title,
    required this.body,
    this.showBack = false,
    this.onLogout,
    this.onHelp,
    this.bottomNavigationBar,
    this.maxWidth = 560,
    this.actions = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 68,
        titleSpacing: 16,
        title: Row(
          children: [
            if (showBack)
              _RoundButton(
                icon: Icons.arrow_back_rounded,
                tooltip: 'Back',
                onTap: () => Navigator.maybePop(context),
              )
            else
              const BrandMark(),
            const SizedBox(width: 12),
            Flexible(
              child: Text(
                title,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
            ),
          ],
        ),
        actions: [
          ...actions,
          if (onHelp != null)
            IconButton(
              tooltip: 'How it works',
              onPressed: onHelp,
              icon: const Icon(Icons.help_outline_rounded),
            ),
          if (onLogout != null)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: onLogout,
                icon: const Icon(Icons.logout_rounded, size: 18),
                label: const Text('Log out'),
              ),
            ),
        ],
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: body,
        ),
      ),
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}

// ------------------------------------------------------------- basic blocks

class Tag extends StatelessWidget {
  final String text;
  const Tag(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: AppColors.primaryLight,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        color: AppColors.primary,
      ),
    ),
  );
}

class Heading extends StatelessWidget {
  final String tag;
  final String title;
  final String? subtitle;
  const Heading({
    super.key,
    required this.tag,
    required this.title,
    this.subtitle,
  });
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Tag(tag),
      const SizedBox(height: 10),
      Text(
        title,
        style: const TextStyle(
          fontSize: 26,
          height: 1.15,
          fontWeight: FontWeight.w800,
          color: AppColors.text,
        ),
      ),
      if (subtitle != null) ...[
        const SizedBox(height: 6),
        Text(
          subtitle!,
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 14,
            height: 1.4,
          ),
        ),
      ],
      const SizedBox(height: 18),
    ],
  );
}

class HeroCard extends StatelessWidget {
  final Widget child;
  const HeroCard({super.key, required this.child});
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      gradient: AppColors.gradient,
      borderRadius: BorderRadius.circular(24),
      boxShadow: const [
        BoxShadow(
          color: Color(0x40125B53),
          blurRadius: 24,
          offset: Offset(0, 10),
        ),
      ],
    ),
    child: child,
  );
}

class CardBox extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final EdgeInsets margin;
  final VoidCallback? onTap;
  const CardBox({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.margin = const EdgeInsets.only(bottom: 12),
    this.onTap,
  });
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    margin: margin,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppColors.border),
      boxShadow: kSoftShadow,
    ),
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    ),
  );
}

enum InfoTone { info, success, warning, danger }

class InfoBox extends StatelessWidget {
  final Widget child;
  final InfoTone tone;
  final IconData? icon;
  const InfoBox({
    super.key,
    required this.child,
    this.tone = InfoTone.info,
    this.icon,
  });

  factory InfoBox.text(
    String t, {
    Key? key,
    InfoTone tone = InfoTone.info,
    IconData? icon,
  }) => InfoBox(
    key: key,
    tone: tone,
    icon: icon,
    child: Text(
      t,
      style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.text),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final (Color bg, Color fg, IconData ic) = switch (tone) {
      InfoTone.success => (
        AppColors.successLight,
        AppColors.success,
        Icons.check_circle_outline_rounded,
      ),
      InfoTone.warning => (
        AppColors.warningLight,
        const Color(0xFFB45309),
        Icons.info_outline_rounded,
      ),
      InfoTone.danger => (
        AppColors.dangerLight,
        AppColors.danger,
        Icons.error_outline_rounded,
      ),
      InfoTone.info => (
        AppColors.primaryLight,
        AppColors.primary,
        Icons.info_outline_rounded,
      ),
    };
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon ?? ic, color: fg, size: 20),
          const SizedBox(width: 10),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;
  const IconBadge(
    this.icon, {
    super.key,
    this.color = AppColors.primary,
    this.size = 42,
  });
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: color.withAlpha(30),
      borderRadius: BorderRadius.circular(size * 0.32),
    ),
    child: Icon(icon, color: color, size: size * 0.5),
  );
}

class StatTile extends StatelessWidget {
  final String value;
  final String label;
  final IconData? icon;
  final Color color;
  const StatTile(
    this.value,
    this.label, {
    super.key,
    this.icon,
    this.color = AppColors.primary,
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.border),
      boxShadow: kSoftShadow,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (icon != null) ...[
          IconBadge(icon!, color: color, size: 34),
          const SizedBox(height: 10),
        ],
        Text(
          value,
          style: const TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            color: AppColors.text,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
      ],
    ),
  );
}

class StatRow extends StatelessWidget {
  final List<StatTile> tiles;
  const StatRow(this.tiles, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) const SizedBox(width: 12),
            Expanded(child: tiles[i]),
          ],
        ],
      ),
    ),
  );
}

class SectionLabel extends StatelessWidget {
  final String text;
  const SectionLabel(this.text, {super.key});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 10, bottom: 10),
    child: Text(
      text,
      style: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.w800,
        color: AppColors.text,
      ),
    ),
  );
}

class KeyValueRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;
  final Color? valueColor;
  const KeyValueRow(
    this.label,
    this.value, {
    super.key,
    this.bold = false,
    this.valueColor,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: LayoutBuilder(
      builder: (context, c) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Capped so a large phone font size wraps the label instead of
          // pushing the value off screen.
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: c.maxWidth * 0.45),
            child: Text(
              label,
              style: TextStyle(
                fontSize: bold ? 15 : 14,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                color: bold ? AppColors.text : AppColors.textMuted,
              ),
            ),
          ),
          const SizedBox(width: 16),
          // Long values (locations, names, notes) wrap instead of overflowing.
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: bold ? 17 : 14,
                fontWeight: bold ? FontWeight.w800 : FontWeight.w700,
                color: valueColor ?? AppColors.text,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28, horizontal: 12),
    child: Center(
      child: Column(
        children: [
          IconBadge(icon, size: 56),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 13,
              color: AppColors.textMuted,
              height: 1.4,
            ),
          ),
        ],
      ),
    ),
  );
}

class InitialsAvatar extends StatelessWidget {
  final String name;
  final double size;
  const InitialsAvatar(this.name, {super.key, this.size = 56});
  @override
  Widget build(BuildContext context) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    final initials = parts.isEmpty
        ? '?'
        : parts.take(2).map((p) => p[0].toUpperCase()).join();
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: const BoxDecoration(
        gradient: AppColors.gradient,
        shape: BoxShape.circle,
      ),
      child: Text(
        initials,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.36,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class Pill extends StatelessWidget {
  final String text;
  final Color color;
  const Pill(this.text, this.color, {super.key});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
    decoration: BoxDecoration(
      color: color.withAlpha(28),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontSize: 11.5,
        fontWeight: FontWeight.w800,
        color: color,
      ),
    ),
  );
}

class StatusPill extends StatelessWidget {
  final String status;
  const StatusPill(this.status, {super.key});
  @override
  Widget build(BuildContext context) {
    final c = statusColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: c.withAlpha(28),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              statusLabel(status),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                color: c,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Segmented switcher (Log in / Register, Info / Activities / Settings).
class PillToggle extends StatelessWidget {
  final List<String> labels;
  final int index;
  final ValueChanged<int> onChanged;
  const PillToggle({
    super.key,
    required this.labels,
    required this.index,
    required this.onChanged,
  });
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: const Color(0xFFE6ECEB),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        for (final (i, l) in labels.indexed)
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => onChanged(i),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 11),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: i == index ? Colors.white : Colors.transparent,
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: i == index ? kSoftShadow : null,
                ),
                child: Text(
                  l,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: i == index ? AppColors.text : AppColors.textMuted,
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Radio-style selectable card (urgency, payment method).
class OptionTile extends StatelessWidget {
  final bool selected;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final IconData? icon;
  final Color? color;
  const OptionTile({
    super.key,
    required this.selected,
    required this.title,
    this.subtitle,
    required this.onTap,
    this.icon,
    this.color,
  });
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryLight : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            if (icon != null) ...[
              IconBadge(icon!, color: color ?? AppColors.primary, size: 38),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      subtitle!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        height: 1.35,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              selected
                  ? Icons.check_circle_rounded
                  : Icons.radio_button_unchecked_rounded,
              color: selected ? AppColors.primary : AppColors.border,
            ),
          ],
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------- status widgets

/// Posted -> Accepted -> Hand-off -> Paid -> Done
class StatusStepper extends StatelessWidget {
  final String status;
  const StatusStepper(this.status, {super.key});

  static const _steps = ['Posted', 'Accepted', 'Hand-off', 'Paid', 'Done'];

  int get _index {
    switch (status) {
      case 'posted':
        return 0;
      case 'accepted':
      case 'in_progress':
      case 'awaiting_delivery':
      case 'disputed':
        return 1;
      case 'handed_off':
        return 2;
      case 'paid':
      case 'hours_pending':
        return 3;
      default:
        return 4;
    }
  }

  Widget _line(bool visible, bool on) => Expanded(
    child: Container(
      height: 3,
      color: !visible
          ? Colors.transparent
          : (on ? AppColors.primary : AppColors.border),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (status == 'cancelled') return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        children: [
          for (var i = 0; i < _steps.length; i++)
            Expanded(
              child: Column(
                children: [
                  Row(
                    children: [
                      _line(i > 0, i <= _index),
                      CircleAvatar(
                        radius: 14,
                        backgroundColor: i <= _index
                            ? AppColors.primary
                            : AppColors.border,
                        child:
                            i < _index ||
                                (i == _index && i == _steps.length - 1)
                            ? const Icon(
                                Icons.check_rounded,
                                size: 16,
                                color: Colors.white,
                              )
                            : Text(
                                '${i + 1}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w800,
                                  color: i == _index
                                      ? Colors.white
                                      : AppColors.textMuted,
                                ),
                              ),
                      ),
                      _line(i < _steps.length - 1, i < _index),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _steps[i],
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: i == _index
                          ? FontWeight.w800
                          : FontWeight.w500,
                      color: i <= _index ? AppColors.text : AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class StatusCard extends StatelessWidget {
  final String status;
  const StatusCard(this.status, {super.key});
  @override
  Widget build(BuildContext context) => CardBox(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'Status',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.textMuted,
              ),
            ),
            const Spacer(),
            StatusPill(status),
          ],
        ),
        const SizedBox(height: 16),
        StatusStepper(status),
        Text(
          statusHelp(status),
          style: const TextStyle(fontSize: 13.5, height: 1.45),
        ),
      ],
    ),
  );
}

class Countdown extends StatefulWidget {
  final int endMillis;

  /// Shown once the time is up ("Expired" for open errands, "Overdue" for
  /// errands a runner is already doing; those never expire).
  final String endedText;
  const Countdown({
    super.key,
    required this.endMillis,
    this.endedText = 'Expired',
  });
  @override
  State<Countdown> createState() => _CountdownState();
}

class _CountdownState extends State<Countdown> {
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final left = widget.endMillis - DateTime.now().millisecondsSinceEpoch;
    final expired = left <= 0;
    final hot = expired || left < 60000;
    final color = hot ? AppColors.danger : AppColors.textMuted;
    String text = widget.endedText;
    if (!expired) {
      final s = left ~/ 1000;
      final mm = (s ~/ 60).toString().padLeft(2, '0');
      final ss = (s % 60).toString().padLeft(2, '0');
      text = '$mm:$ss left';
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.timer_outlined, size: 16, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 13,
            color: color,
          ),
        ),
      ],
    );
  }
}

class Loading extends StatelessWidget {
  const Loading({super.key});
  @override
  Widget build(BuildContext context) =>
      const Center(child: CircularProgressIndicator());
}

/// Friendly error block with an optional retry action.
class ErrorState extends StatelessWidget {
  final Object error;
  final VoidCallback? onRetry;
  const ErrorState(this.error, {super.key, this.onRetry});
  @override
  Widget build(BuildContext context) => CardBox(
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
      child: Column(
        children: [
          const IconBadge(
            Icons.cloud_off_rounded,
            color: AppColors.danger,
            size: 52,
          ),
          const SizedBox(height: 12),
          const Text(
            'Something went wrong',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            errText(error),
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: const Text('Try again'),
            ),
          ],
        ],
      ),
    ),
  );
}
