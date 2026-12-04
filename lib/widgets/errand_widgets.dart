import 'package:flutter/material.dart';

import '../models/errand_model.dart';
import '../utils/app_colors.dart';
import '../utils/app_constants.dart';
import '../utils/ui.dart';
import 'common.dart';

/// Rounded category icon tile (orange canteen, blue printing, purple drop-off).
class CategoryBadge extends StatelessWidget {
  final String category;
  final double size;
  const CategoryBadge(this.category, {super.key, this.size = 46});
  @override
  Widget build(BuildContext context) {
    final c = categoryColor(category);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: c.withAlpha(30),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: Icon(categoryIcon(category), color: c, size: size * 0.48),
    );
  }
}

/// Gold reward pill, e.g. "₱20".
class RewardPill extends StatelessWidget {
  final int amount;
  final bool large;
  const RewardPill(this.amount, {super.key, this.large = false});
  @override
  Widget build(BuildContext context) => Container(
    padding: EdgeInsets.symmetric(
      horizontal: large ? 14 : 10,
      vertical: large ? 6 : 4,
    ),
    decoration: BoxDecoration(
      color: AppColors.accent,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      '₱$amount',
      style: TextStyle(
        fontWeight: FontWeight.w800,
        fontSize: large ? 16 : 13,
        color: AppColors.primaryDark,
      ),
    ),
  );
}

/// Pickup (teal dot) -> drop-off (amber square) route.
class RouteLines extends StatelessWidget {
  final String pickup;
  final String dropoff;
  final bool dense;
  const RouteLines({
    super.key,
    required this.pickup,
    required this.dropoff,
    this.dense = false,
  });

  Widget _row(String label, String value, Widget marker) => Row(
    children: [
      SizedBox(width: 14, child: Center(child: marker)),
      const SizedBox(width: 10),
      Text(
        label,
        style: TextStyle(
          fontSize: dense ? 12.5 : 13,
          color: AppColors.textMuted,
        ),
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          value.isEmpty ? 'Not specified' : value,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: dense ? 12.5 : 13.5,
            fontWeight: FontWeight.w700,
            color: value.isEmpty ? AppColors.textMuted : AppColors.text,
          ),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => Column(
    children: [
      _row(
        'Pickup',
        pickup,
        Container(
          width: 8,
          height: 8,
          decoration: const BoxDecoration(
            color: AppColors.success,
            shape: BoxShape.circle,
          ),
        ),
      ),
      Row(
        children: [
          SizedBox(
            width: 14,
            child: Center(
              child: Container(
                width: 1.5,
                height: dense ? 10 : 14,
                color: AppColors.border,
              ),
            ),
          ),
        ],
      ),
      _row(
        'Drop-off',
        dropoff,
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: AppColors.warning,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    ],
  );
}

/// The UX Pilot errand card.
class ErrandCard extends StatelessWidget {
  final ErrandModel errand;
  final VoidCallback? onTap;
  final VoidCallback? onAccept;
  final bool accepting;
  final bool showStatus;
  final String? acceptLabel;

  /// Shows a flag button so students can report a suspicious errand.
  final VoidCallback? onReport;

  const ErrandCard({
    super.key,
    required this.errand,
    this.onTap,
    this.onAccept,
    this.accepting = false,
    this.showStatus = false,
    this.acceptLabel,
    this.onReport,
  });

  String get _footer {
    final e = errand;
    if (!e.involvesPurchase) {
      return 'No purchase · QR confirm';
    }
    return 'Spend limit ₱${e.spendLimit}'
        '${e.receiptRequired ? ' · receipt required' : ''}';
  }

  @override
  Widget build(BuildContext context) {
    final e = errand;
    return CardBox(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CategoryBadge(e.category),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.displayTitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      e.isOpen
                          ? 'Posted ${timeAgo(e.createdAt)} · ${dueLabel(e.deadline)}'
                          : '${e.number} · ${fmtDateTime(e.createdAt)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 124),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    RewardPill(e.serviceFee),
                    if (e.urgency != AppConstants.urgencyWait && e.isOpen) ...[
                      const SizedBox(height: 6),
                      Pill(urgencyLabel(e.urgency), urgencyColor(e.urgency)),
                    ],
                    if (showStatus) ...[
                      const SizedBox(height: 6),
                      StatusPill(e.displayStatus),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          RouteLines(pickup: e.pickup, dropoff: e.dropoff),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                e.involvesPurchase
                    ? Icons.receipt_long_rounded
                    : Icons.qr_code_2_rounded,
                size: 15,
                color: AppColors.textMuted,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _footer,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              if (onReport != null)
                IconButton(
                  tooltip: 'Report errand',
                  visualDensity: VisualDensity.compact,
                  onPressed: onReport,
                  icon: const Icon(
                    Icons.flag_outlined,
                    size: 20,
                    color: AppColors.textMuted,
                  ),
                ),
              if (onAccept != null) ...[
                const SizedBox(width: 8),
                SizedBox(
                  height: 38,
                  child: FilledButton(
                    onPressed: accepting ? null : onAccept,
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                    ),
                    child: accepting
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : Text(acceptLabel ?? 'Accept'),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// All / Canteen / Printing / Drop-off filter chips.
class CategoryFilterBar extends StatelessWidget {
  final String? selected; // null = all
  final ValueChanged<String?> onChanged;
  const CategoryFilterBar({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  Widget _chip(String? value, String label, IconData? icon) {
    final sel = selected == value;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        selected: sel,
        showCheckmark: false,
        onSelected: (_) => onChanged(value),
        avatar: icon == null
            ? null
            : Icon(icon, size: 16, color: sel ? Colors.white : AppColors.text),
        label: Text(label),
        labelStyle: TextStyle(
          fontWeight: FontWeight.w700,
          color: sel ? Colors.white : AppColors.text,
        ),
      ),
    );
  }

  /// Food, Printing, Fetching and Document drop-off (all four service
  /// types; older Fetching errands can still be open).
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        _chip(null, 'All', null),
        for (final c in AppConstants.categories)
          _chip(c, categoryShort(c), categoryIcon(c)),
      ],
    ),
  );
}

/// Any / Very urgent / Needed now / Can wait.
class UrgencyFilterBar extends StatelessWidget {
  final String? selected; // null = any
  final ValueChanged<String?> onChanged;
  const UrgencyFilterBar({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [
        for (final u in const [
          null,
          AppConstants.urgencyVery,
          AppConstants.urgencyNow,
          AppConstants.urgencyWait,
        ])
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: FilterChip(
              selected: selected == u,
              showCheckmark: false,
              visualDensity: VisualDensity.compact,
              avatar: Icon(
                u == null ? Icons.tune_rounded : Icons.bolt_rounded,
                size: 15,
                color: selected == u
                    ? Colors.white
                    : (u == null ? AppColors.textMuted : urgencyColor(u)),
              ),
              label: Text(u == null ? 'Any urgency' : urgencyLabel(u)),
              labelStyle: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected == u ? Colors.white : AppColors.text,
              ),
              selectedColor: AppColors.primary,
              onSelected: (_) => onChanged(u),
            ),
          ),
      ],
    ),
  );
}

/// "ID Verified" style badge. [onDark] is for the teal header.
class VerifiedBadge extends StatelessWidget {
  final String status;
  final bool onDark;
  const VerifiedBadge(this.status, {super.key, this.onDark = false});
  @override
  Widget build(BuildContext context) {
    final ok = status == AppConstants.validationApproved;
    final c = onDark
        ? (ok ? AppColors.accent : Colors.white)
        : verificationColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: onDark ? Colors.white.withAlpha(36) : c.withAlpha(28),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ok ? Icons.verified_rounded : Icons.shield_outlined,
            size: 13,
            color: c,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              verificationLabel(status),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: onDark ? Colors.white : c,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Title row with an optional trailing widget (e.g. LIVE dot, "See all").
class SectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  const SectionHeader(this.title, {super.key, this.trailing});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8, bottom: 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

class LiveDot extends StatefulWidget {
  const LiveDot({super.key});
  @override
  State<LiveDot> createState() => _LiveDotState();
}

class _LiveDotState extends State<LiveDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      FadeTransition(
        opacity: Tween(begin: 0.35, end: 1.0).animate(_c),
        child: Container(
          width: 8,
          height: 8,
          decoration: const BoxDecoration(
            color: AppColors.danger,
            shape: BoxShape.circle,
          ),
        ),
      ),
      const SizedBox(width: 6),
      const Text(
        'LIVE',
        style: TextStyle(
          color: AppColors.danger,
          fontWeight: FontWeight.w800,
          fontSize: 12,
        ),
      ),
    ],
  );
}

/// Grey placeholder cards shown while data loads.
class SkeletonList extends StatefulWidget {
  final int count;
  const SkeletonList({super.key, this.count = 3});
  @override
  State<SkeletonList> createState() => _SkeletonListState();
}

class _SkeletonListState extends State<SkeletonList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Widget _bar(double w, double h) => Container(
    width: w,
    height: h,
    decoration: BoxDecoration(
      color: AppColors.field,
      borderRadius: BorderRadius.circular(8),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final cards = _cards();
      // In a fixed-height area (e.g. a tab page) show only what fits instead
      // of overflowing; inside a scrolling list, show them all.
      if (!c.hasBoundedHeight) return cards;
      return ClipRect(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: cards,
        ),
      );
    },
  );

  Widget _cards() => FadeTransition(
    opacity: Tween(begin: 0.5, end: 1.0).animate(_c),
    child: Column(
      children: [
        for (var i = 0; i < widget.count; i++)
          CardBox(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _bar(46, 46),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _bar(180, 14),
                          const SizedBox(height: 8),
                          _bar(120, 10),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _bar(220, 10),
                const SizedBox(height: 10),
                _bar(200, 10),
              ],
            ),
          ),
      ],
    ),
  );
}

/// Vertical progress timeline for an errand.
class StatusTimeline extends StatelessWidget {
  final ErrandModel errand;
  const StatusTimeline(this.errand, {super.key});

  @override
  Widget build(BuildContext context) {
    final e = errand;
    final s = e.status;
    final done = AppConstants.completedStatuses.contains(s);
    final rank = switch (s) {
      AppConstants.statusPendingReview => 0,
      AppConstants.statusDeclined => -1,
      AppConstants.statusRemoved => -1,
      AppConstants.statusPosted => 0,
      AppConstants.statusAccepted => 1,
      AppConstants.statusInProgress => 2,
      AppConstants.statusAwaiting => 3,
      AppConstants.statusDisputed => -1,
      AppConstants.statusCancelled => -1,
      _ => done ? 4 : 0,
    };
    final paid = {
      AppConstants.statusPaid,
      AppConstants.statusHoursPending,
      AppConstants.statusApproved,
      AppConstants.statusRejected,
      AppConstants.statusFulfilled,
    }.contains(s);

    // Legacy errands (before admin approval existed) count as approved.
    final approved = !{
      AppConstants.statusPendingReview,
      AppConstants.statusDeclined,
    }.contains(s);
    final steps = <(String, String, int?, bool)>[
      ('Submitted', 'Request sent to USG/OSA', e.createdAt, true),
      (
        'Approved',
        s == AppConstants.statusPendingReview
            ? 'Waiting for USG/OSA approval'
            : 'Checked by USG/OSA and opened to runners',
        e.reviewedAt,
        approved,
      ),
      (
        'Accepted',
        'A runner took the errand',
        e.acceptedAt,
        rank >= 1 || (rank == -1 && e.runnerId != null),
      ),
      (
        'In progress',
        e.involvesPurchase ? 'Buying / picking up' : 'Picking up',
        e.startedAt,
        rank >= 2,
      ),
      (
        'Awaiting delivery',
        e.actualCost != null
            ? 'Actual cost ₱${e.actualCost}${e.hasReceipt ? ' · receipt uploaded' : ''}'
            : 'On the way to drop-off',
        e.deliveredAt,
        rank >= 3,
      ),
      ('Completed', 'Hand-off confirmed by QR / PIN', e.completedAt, rank >= 4),
      ('Settled', 'Payment recorded', null, paid),
    ];

    return Column(
      children: [
        for (var i = 0; i < steps.length; i++)
          _TimelineRow(
            title: steps[i].$1,
            subtitle: steps[i].$2,
            time: steps[i].$3,
            done: steps[i].$4,
            current: steps[i].$4 && (i == steps.length - 1 || !steps[i + 1].$4),
            last: i == steps.length - 1 && rank != -1,
          ),
        if (s == AppConstants.statusCancelled)
          _TimelineRow(
            title: 'Cancelled',
            subtitle: e.cancelReason.isEmpty
                ? 'Request cancelled'
                : e.cancelReason,
            done: true,
            current: true,
            last: true,
            color: AppColors.danger,
          ),
        if (s == AppConstants.statusDeclined ||
            s == AppConstants.statusRemoved)
          _TimelineRow(
            title: s == AppConstants.statusDeclined ? 'Declined' : 'Removed',
            subtitle: e.reviewNote.isEmpty ? statusHelp(s) : e.reviewNote,
            time: e.reviewedAt,
            done: true,
            current: true,
            last: true,
            color: AppColors.danger,
          ),
        if (s == AppConstants.statusDisputed)
          _TimelineRow(
            title: 'Disputed',
            subtitle: e.disputeReason.isEmpty
                ? 'Under USG/OSA review'
                : e.disputeReason,
            done: true,
            current: true,
            last: true,
            color: AppColors.danger,
          ),
      ],
    );
  }
}

class _TimelineRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final int? time;
  final bool done;
  final bool current;
  final bool last;
  final Color color;
  const _TimelineRow({
    required this.title,
    required this.subtitle,
    this.time,
    required this.done,
    required this.current,
    required this.last,
    this.color = AppColors.primary,
  });

  @override
  Widget build(BuildContext context) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 28,
          child: Column(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(
                  color: done ? color : Colors.white,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: done ? color : AppColors.border,
                    width: 2,
                  ),
                  boxShadow: current
                      ? [BoxShadow(color: color.withAlpha(70), blurRadius: 8)]
                      : null,
                ),
                child: done
                    ? const Icon(
                        Icons.check_rounded,
                        size: 14,
                        color: Colors.white,
                      )
                    : null,
              ),
              if (!last)
                Expanded(
                  child: Container(
                    width: 2,
                    color: done ? color.withAlpha(120) : AppColors.border,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(bottom: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: TextStyle(
                          fontWeight: current
                              ? FontWeight.w800
                              : FontWeight.w700,
                          color: done ? AppColors.text : AppColors.textMuted,
                        ),
                      ),
                    ),
                    if (time != null)
                      Text(
                        fmtDateTime(time!),
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

/// Read-only stars.
class StarRow extends StatelessWidget {
  final double value;
  final double size;
  const StarRow(this.value, {super.key, this.size = 16});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 1; i <= 5; i++)
        Icon(
          value >= i
              ? Icons.star_rounded
              : (value >= i - 0.5
                    ? Icons.star_half_rounded
                    : Icons.star_outline_rounded),
          size: size,
          color: AppColors.accentDark,
        ),
    ],
  );
}

/// Tappable 1-5 star input.
class StarInput extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  const StarInput({super.key, required this.value, required this.onChanged});
  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (var i = 1; i <= 5; i++)
        IconButton(
          tooltip: '$i star${i == 1 ? '' : 's'}',
          iconSize: 40,
          onPressed: () => onChanged(i),
          icon: Icon(
            value >= i ? Icons.star_rounded : Icons.star_outline_rounded,
            color: AppColors.accentDark,
          ),
        ),
    ],
  );
}

/// KPI card used on dashboards (admin + student web layout).
class DashStatCard extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color color;
  final String? hint;
  final VoidCallback? onTap;
  const DashStatCard({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
    this.color = AppColors.primary,
    this.hint,
    this.onTap,
  });
  @override
  Widget build(BuildContext context) => CardBox(
    margin: EdgeInsets.zero,
    onTap: onTap,
    padding: const EdgeInsets.all(18),
    child: Row(
      children: [
        IconBadge(icon, color: color, size: 48),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (hint != null)
                Text(
                  hint!,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
