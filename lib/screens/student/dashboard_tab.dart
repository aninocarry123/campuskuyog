import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/social_models.dart';
import '../../models/student_model.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/responsive.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/errand_widgets.dart';
import '../../widgets/student_avatar.dart';
import '../auth/verification_screen.dart';
import '../errands/errand_actions.dart';
import '../inbox/inbox_tab.dart';
import '../ratings/rating_screens.dart';
import 'points_hours_screen.dart';
import 'post_errand_screen.dart';

/// Feed tab: UX Pilot dashboard for both Runner and Requester modes.
class DashboardTab extends StatelessWidget {
  final StudentModel student;
  final bool runnerMode;
  final ValueChanged<bool> onModeChanged;
  final ValueChanged<int> onOpenTab;
  final int unreadNotifications;

  const DashboardTab({
    super.key,
    required this.student,
    required this.runnerMode,
    required this.onModeChanged,
    required this.onOpenTab,
    this.unreadNotifications = 0,
  });

  @override
  Widget build(BuildContext context) {
    final fs = FirestoreService.instance;
    final stream = runnerMode
        ? fs.watchMyRuns(student.uid)
        : fs.watchMyRequests(student.uid);
    return StreamBuilder<List<ErrandModel>>(
      stream: stream,
      builder: (context, mine) => ResponsiveBuilder(
        builder: (context, size) {
          final desktop = size == ScreenSize.desktop;
          final g = Responsive.gutter(context);
          final header = _Header(
            student: student,
            runnerMode: runnerMode,
            onModeChanged: onModeChanged,
            unread: unreadNotifications,
            compact: desktop,
          );
          final summary = runnerMode
              ? _RunnerSummary(student: student, runs: mine.data)
              : _RequesterSummary(student: student, requests: mine.data);

          final content = runnerMode
              ? _RunnerFeed(
                  student: student,
                  runs: mine.data ?? const [],
                  wide: size != ScreenSize.mobile,
                )
              : _RequesterHome(
                  student: student,
                  requests: mine.data,
                  error: mine.error,
                  onOpenTab: onOpenTab,
                  wide: size != ScreenSize.mobile,
                );

          if (!desktop) {
            // The summary card overlaps the teal header (UX Pilot look).
            return ListView(
              padding: EdgeInsets.zero,
              children: [
                header,
                Transform.translate(
                  offset: const Offset(0, -48),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(g, 0, g, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ContentWidth(maxWidth: 760, child: summary),
                        const SizedBox(height: 12),
                        ContentWidth(
                          maxWidth: 760,
                          child: PointsShortcut(student: student),
                        ),
                        ContentWidth(
                          maxWidth: 900,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (!student.isVerified) _VerifyBanner(student),
                              content,
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          }

          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(g, 20, g, 32),
            child: ContentWidth(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  header,
                  const SizedBox(height: 20),
                  if (!student.isVerified) _VerifyBanner(student),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: content),
                      const SizedBox(width: 24),
                      SizedBox(
                        width: 340,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            summary,
                            const SizedBox(height: 16),
                            PointsShortcut(student: student),
                            const SizedBox(height: 16),
                            _ActiveSide(
                              items: (mine.data ?? const [])
                                  .where(
                                    (e) =>
                                        e.isRunning ||
                                        e.status ==
                                            AppConstants.statusHandedOff ||
                                        e.isOpen ||
                                        e.needsRecovery ||
                                        e.isPendingReview,
                                  )
                                  .toList(),
                              runnerMode: runnerMode,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ header

class _Header extends StatelessWidget {
  final StudentModel student;
  final bool runnerMode;
  final ValueChanged<bool> onModeChanged;
  final int unread;
  final bool compact;
  const _Header({
    required this.student,
    required this.runnerMode,
    required this.onModeChanged,
    required this.unread,
    required this.compact,
  });

  @override
  Widget build(BuildContext context) {
    final greeting = Row(
      children: [
        Container(
          padding: const EdgeInsets.all(2),
          decoration: const BoxDecoration(
            color: AppColors.accent,
            shape: BoxShape.circle,
          ),
          child: StudentAvatar(
            uid: student.uid,
            name: student.fullName,
            size: 44,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Kumusta, ${student.firstName}',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 2),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    student.courseLine,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                  VerifiedBadge(student.validationStatus, onDark: true),
                ],
              ),
            ],
          ),
        ),
        if (!compact)
          Material(
            color: Colors.white.withAlpha(30),
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: 'Notifications',
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => NotificationCenterScreen(uid: student.uid),
                ),
              ),
              icon: Badge(
                isLabelVisible: unread > 0,
                backgroundColor: AppColors.accent,
                smallSize: 9,
                child: const Icon(
                  Icons.notifications_none_rounded,
                  color: Colors.white,
                ),
              ),
            ),
          ),
      ],
    );

    final toggle = ModeToggle(runnerMode: runnerMode, onChanged: onModeChanged);

    return Container(
      decoration: BoxDecoration(
        gradient: AppColors.gradient,
        borderRadius: compact
            ? BorderRadius.circular(24)
            : const BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            Responsive.gutter(context),
            compact ? 20 : 14,
            Responsive.gutter(context),
            compact ? 20 : 64,
          ),
          child: ContentWidth(
            maxWidth: compact ? 1200 : 760,
            child: compact
                ? Row(
                    children: [
                      Expanded(child: greeting),
                      const SizedBox(width: 24),
                      SizedBox(width: 360, child: toggle),
                    ],
                  )
                : Column(
                    children: [greeting, const SizedBox(height: 18), toggle],
                  ),
          ),
        ),
      ),
    );
  }
}

/// Requester / Runner segmented switch (gold = selected).
class ModeToggle extends StatelessWidget {
  final bool runnerMode;
  final ValueChanged<bool> onChanged;
  const ModeToggle({
    super.key,
    required this.runnerMode,
    required this.onChanged,
  });

  Widget _seg(bool runner, IconData icon, String label) {
    final sel = runner == runnerMode;
    return Expanded(
      child: Semantics(
        button: true,
        selected: sel,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onChanged(runner),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(vertical: 11),
            decoration: BoxDecoration(
              color: sel ? AppColors.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: sel ? AppColors.primaryDark : Colors.white,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: sel ? AppColors.primaryDark : Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Colors.black.withAlpha(40),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        _seg(false, Icons.back_hand_outlined, 'Requester'),
        _seg(true, Icons.directions_run_rounded, 'Runner'),
      ],
    ),
  );
}

class _VerifyBanner extends StatelessWidget {
  final StudentModel s;
  const _VerifyBanner(this.s);
  @override
  Widget build(BuildContext context) {
    final pending = s.validationStatus == AppConstants.verifyPending;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: InfoBox(
        tone: s.suspended ? InfoTone.danger : InfoTone.warning,
        icon: s.suspended ? Icons.block_rounded : Icons.shield_outlined,
        child: Row(
          children: [
            Expanded(
              child: Text(
                s.suspended
                    ? 'Your account is suspended. Contact USG/OSA.'
                    : pending
                    ? 'Your ID is being reviewed. Posting and accepting unlock once verified.'
                    : 'Verify your student ID to post and accept errands.',
                style: const TextStyle(fontSize: 13, height: 1.4),
              ),
            ),
            if (!s.suspended && !pending)
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const VerificationScreen()),
                ),
                child: const Text('Verify'),
              ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------ points card

/// The student's points; tap to open Points & hours. Lifts on hover and
/// darkens on press.
class PointsShortcut extends StatefulWidget {
  final StudentModel student;
  const PointsShortcut({super.key, required this.student});
  @override
  State<PointsShortcut> createState() => _PointsShortcutState();
}

class _PointsShortcutState extends State<PointsShortcut> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.student;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        transform: Matrix4.translationValues(0, _hover ? -2 : 0, 0),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withAlpha(_hover ? 50 : 18),
              blurRadius: _hover ? 18 : 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Material(
          color: AppColors.primaryLight,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            highlightColor: AppColors.primary.withAlpha(30),
            splashColor: AppColors.primary.withAlpha(40),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => PointsHoursScreen(uid: s.uid),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(
                children: [
                  const IconBadge(Icons.stars_rounded, size: 42),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${s.points} points',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                            color: AppColors.primary,
                          ),
                        ),
                        Text(
                          '${fmtHours(s.serviceHours)} approved community '
                          'service hours · tap for details',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Icon(
                    Icons.chevron_right_rounded,
                    color: AppColors.primary,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------- runner summary

class _RunnerSummary extends StatefulWidget {
  final StudentModel student;
  final List<ErrandModel>? runs;
  const _RunnerSummary({required this.student, required this.runs});
  @override
  State<_RunnerSummary> createState() => _RunnerSummaryState();
}

class _RunnerSummaryState extends State<_RunnerSummary> {
  Timer? _t;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  bool _isToday(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    final n = DateTime.now();
    return d.year == n.year && d.month == n.month && d.day == n.day;
  }

  Future<void> _toggle(bool v) async {
    setState(() => _saving = true);
    try {
      await FirestoreService.instance.setAvailability(widget.student.uid, v);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.student;
    final today = (widget.runs ?? const <ErrandModel>[])
        .where((e) => e.isCompleted && _isToday(e.completedAt ?? e.createdAt))
        .toList();
    final rewards = today.fold<int>(0, (a, e) => a + e.serviceFee);
    final breakLeft = s.breakUntil == null
        ? null
        : s.breakUntil! - DateTime.now().millisecondsSinceEpoch;

    return CardBox(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      "Today's rewards",
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    widget.runs == null
                        ? const SizedBox(
                            height: 32,
                            width: 32,
                            child: Padding(
                              padding: EdgeInsets.all(6),
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : Text(
                            '₱${rewards.toStringAsFixed(2)}',
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                  ],
                ),
              ),
              Flexible(
                child: Text(
                  s.available ? 'Available' : 'On break',
                  textAlign: TextAlign.end,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: s.available
                        ? AppColors.primary
                        : AppColors.textMuted,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Switch(value: s.available, onChanged: _saving ? null : _toggle),
            ],
          ),
          const Divider(height: 22),
          StreamBuilder<RatingStats>(
            stream: SocialService.instance.watchRatingStats(s.uid),
            builder: (context, r) {
              final sum = (r.data ?? RatingStats.empty).asRunner;
              return Row(
                children: [
                  _MiniStat(value: '${today.length}', label: 'Errands done'),
                  _MiniStat(
                    value: sum.label,
                    label: 'Rating',
                    star: sum.count > 0,
                  ),
                  _MiniStat(
                    value: breakLeft == null || breakLeft <= 0
                        ? '—'
                        : '${(breakLeft / 60000).ceil()} min',
                    label: 'Break left',
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  final String value;
  final String label;
  final bool star;
  const _MiniStat({
    required this.value,
    required this.label,
    this.star = false,
  });
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  value,
                  maxLines: 1,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ),
            if (star)
              const Icon(
                Icons.star_rounded,
                size: 16,
                color: AppColors.accentDark,
              ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
        ),
      ],
    ),
  );
}

// --------------------------------------------------------------- runner feed

class _RunnerFeed extends StatefulWidget {
  final StudentModel student;
  final List<ErrandModel> runs;
  final bool wide;
  const _RunnerFeed({
    required this.student,
    required this.runs,
    required this.wide,
  });
  @override
  State<_RunnerFeed> createState() => _RunnerFeedState();
}

class _RunnerFeedState extends State<_RunnerFeed> {
  String? _cat;
  String? _urgency;
  String _query = '';
  String? _accepting;
  late Stream<List<ErrandModel>> _open = FirestoreService.instance
      .watchOpenErrands();

  bool get _busy => widget.runs.any((e) => e.isRunning);

  Future<void> _accept(ErrandModel e) async {
    setState(() => _accepting = e.id);
    await acceptWithConfirm(context, e, widget.student, hasActiveRun: _busy);
    if (mounted) setState(() => _accepting = null);
  }

  bool _match(ErrandModel e) {
    if (e.requesterId == widget.student.uid) return false;
    if (_cat != null && e.category != _cat) return false;
    if (_urgency != null && e.urgency != _urgency) return false;
    if (_query.isEmpty) return true;
    final q = _query.toLowerCase();
    return [
      e.displayTitle,
      e.details,
      e.pickup,
      e.dropoff,
      e.number,
    ].any((t) => t.toLowerCase().contains(q));
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.runs.where((e) => e.isRunning).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.wide && active.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final e in active) _ActiveRunBanner(errand: e),
        ],
        const SizedBox(height: 12),
        const SectionHeader('Live errands near you', trailing: LiveDot()),
        CategoryFilterBar(
          selected: _cat,
          onChanged: (c) => setState(() => _cat = c),
        ),
        const SizedBox(height: 8),
        UrgencyFilterBar(
          selected: _urgency,
          onChanged: (u) => setState(() => _urgency = u),
        ),
        const SizedBox(height: 12),
        TextField(
          onChanged: (v) => setState(() => _query = v.trim()),
          decoration: const InputDecoration(
            hintText: 'Search errands, buildings, rooms…',
            prefixIcon: Icon(Icons.search_rounded),
            isDense: true,
          ),
        ),
        const SizedBox(height: 14),
        if (!widget.student.available)
          const CardBox(
            child: EmptyState(
              icon: Icons.coffee_rounded,
              title: 'You are on break',
              message:
                  'Switch Available back on to see and accept live errands.',
            ),
          )
        else
          StreamBuilder<List<ErrandModel>>(
            stream: _open,
            builder: (context, snap) {
              if (snap.hasError) {
                return ErrorState(
                  snap.error!,
                  onRetry: () => setState(
                    () => _open = FirestoreService.instance.watchOpenErrands(),
                  ),
                );
              }
              if (!snap.hasData) return const SkeletonList();
              final list = snap.data!.where(_match).toList();
              if (list.isEmpty) {
                return CardBox(
                  child: EmptyState(
                    icon: Icons.inbox_outlined,
                    title: _query.isNotEmpty || _cat != null || _urgency != null
                        ? 'No matching errands'
                        : 'No live errands right now',
                    message:
                        _query.isNotEmpty || _cat != null || _urgency != null
                        ? 'Try another filter or search term.'
                        : 'New requests from other students appear here instantly.',
                  ),
                );
              }
              final cards = [
                for (final e in list)
                  ErrandCard(
                    errand: e,
                    accepting: _accepting == e.id,
                    onTap: () => openErrand(context, e.id),
                    onAccept: () => _accept(e),
                    onReport: () => openReportErrand(context, e),
                  ),
              ];
              return widget.wide
                  ? ResponsiveGrid(
                      minItemWidth: 340,
                      maxColumns: 2,
                      spacing: 12,
                      runSpacing: 0,
                      children: [
                        for (final c in cards)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 0),
                            child: c,
                          ),
                      ],
                    )
                  : Column(children: cards);
            },
          ),
      ],
    );
  }
}

class _ActiveRunBanner extends StatelessWidget {
  final ErrandModel errand;
  const _ActiveRunBanner({required this.errand});
  @override
  Widget build(BuildContext context) => CardBox(
    onTap: () => openErrand(context, errand.id),
    child: Row(
      children: [
        const IconBadge(
          Icons.directions_run_rounded,
          color: AppColors.success,
          size: 44,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Your active errand · ${errand.number}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 2),
              Text(
                errand.displayTitle,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 6),
              StatusPill(errand.status),
              // Why the feed is locked, and that it will not stay that way.
              if (errand.hasCancelRequest) ...[
                const SizedBox(height: 6),
                Text(
                  errand.isEscalated
                      ? 'USG/OSA is settling the cancellation. You can accept '
                            'new errands once they decide.'
                      : errand.canEscalateCancel
                      ? 'No answer to the cancellation request. Open it to '
                            'send it to USG/OSA.'
                      : 'Cancellation requested. Answer due '
                            '${fmtDateTime(errand.cancelReplyBy ?? errand.deadline)}.',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.warning,
                  ),
                ),
              ],
            ],
          ),
        ),
        const Icon(Icons.chevron_right_rounded),
      ],
    ),
  );
}

// ------------------------------------------------------------ requester mode

class _RequesterSummary extends StatelessWidget {
  final StudentModel student;
  final List<ErrandModel>? requests;
  const _RequesterSummary({required this.student, required this.requests});

  @override
  Widget build(BuildContext context) {
    final l = requests ?? const <ErrandModel>[];
    // Awaiting admin approval or approved but not yet accepted.
    final pending = l
        .where(
          (e) => e.isOpen || e.isPendingReview,
        )
        .length;
    final active = l.where((e) => e.isRunning).length;
    final done = l.where((e) => e.isCompleted).length;
    return CardBox(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
      child: Column(
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Need something done?',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Post an errand in under a minute.',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => PostErrandScreen(student: student),
                  ),
                ),
                icon: const Icon(Icons.add_rounded, size: 20),
                label: const Text('Post'),
              ),
            ],
          ),
          const Divider(height: 22),
          Row(
            children: [
              _MiniStat(value: '$pending', label: 'Pending'),
              _MiniStat(value: '$active', label: 'In progress'),
              _MiniStat(value: '$done', label: 'Completed'),
            ],
          ),
        ],
      ),
    );
  }
}

class _RequesterHome extends StatelessWidget {
  final StudentModel student;
  final List<ErrandModel>? requests;
  final Object? error;
  final ValueChanged<int> onOpenTab;
  final bool wide;
  const _RequesterHome({
    required this.student,
    required this.requests,
    required this.error,
    required this.onOpenTab,
    required this.wide,
  });

  @override
  Widget build(BuildContext context) {
    if (error != null) return ErrorState(error!);
    if (requests == null) return const SkeletonList();
    final active = requests!
        .where(
          (e) =>
              e.isPendingReview ||
              e.isOpen ||
              e.needsRecovery ||
              e.isRunning ||
              e.status == AppConstants.statusHandedOff ||
              e.status == AppConstants.statusDisputed,
        )
        .toList();
    final recent = requests!
        .where((e) => !active.contains(e) && !e.hiddenFor(e.requesterId))
        .take(3)
        .toList();

    Widget grid(List<ErrandModel> l) {
      final cards = [
        for (final e in l)
          ErrandCard(
            errand: e,
            showStatus: true,
            onTap: () => openErrand(context, e.id),
          ),
      ];
      return wide
          ? ResponsiveGrid(
              minItemWidth: 340,
              maxColumns: 2,
              spacing: 12,
              runSpacing: 0,
              children: cards,
            )
          : Column(children: cards);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        _QuickPost(student: student),
        SectionHeader(
          'My active requests',
          trailing: TextButton(
            onPressed: () => onOpenTab(1),
            child: const Text('See all'),
          ),
        ),
        if (active.isEmpty)
          const CardBox(
            child: EmptyState(
              icon: Icons.assignment_outlined,
              title: 'No active requests',
              message: 'Post an errand and a verified runner will pick it up.',
            ),
          )
        else
          grid(active),
        if (recent.isNotEmpty) ...[const SectionHeader('Recent'), grid(recent)],
      ],
    );
  }
}

class _QuickPost extends StatelessWidget {
  final StudentModel student;
  const _QuickPost({required this.student});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final (i, c) in AppConstants.postCategories.indexed) ...[
        if (i > 0) const SizedBox(width: 10),
        Expanded(
          child: CardBox(
            margin: const EdgeInsets.only(bottom: 4),
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => PostErrandScreen(student: student),
              ),
            ),
            child: Column(
              children: [
                CategoryBadge(c, size: 42),
                const SizedBox(height: 8),
                Text(
                  categoryShort(c),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 12.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  );
}

// ------------------------------------------------------- desktop side panel

class _ActiveSide extends StatelessWidget {
  final List<ErrandModel> items;
  final bool runnerMode;
  const _ActiveSide({required this.items, required this.runnerMode});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionHeader(runnerMode ? 'Your active errand' : 'Needs your attention'),
      if (items.isEmpty)
        CardBox(
          child: Text(
            runnerMode
                ? 'No errand in progress. Accept one from the live feed.'
                : 'Nothing pending right now.',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
        ),
      for (final e in items.take(4)) _ActiveRunBanner(errand: e),
    ],
  );
}
