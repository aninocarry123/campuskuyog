import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/social_models.dart';
import '../../models/transaction_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/errand_widgets.dart';
import '../errands/errand_actions.dart';
import '../student/points_hours_screen.dart';

// ------------------------------------------------------------------ rating

class RatingScreen extends StatefulWidget {
  final ErrandModel errand;
  final String raterId;
  const RatingScreen({super.key, required this.errand, required this.raterId});
  @override
  State<RatingScreen> createState() => _RatingScreenState();
}

class _RatingScreenState extends State<RatingScreen> {
  int _stars = 0;
  final _feedback = TextEditingController();
  bool _loading = false;

  static const _labels = ['', 'Poor', 'Fair', 'Good', 'Very good', 'Excellent'];

  bool get _ratingRunner => widget.raterId == widget.errand.requesterId;

  Future<void> _submit() async {
    if (_stars == 0) {
      showMsg(context, 'Tap a star to rate.');
      return;
    }
    setState(() => _loading = true);
    try {
      await SocialService.instance.submitRating(
        errand: widget.errand,
        raterId: widget.raterId,
        stars: _stars,
        feedback: _feedback.text,
      );
      if (!mounted) return;
      showMsg(context, 'Thanks for your feedback!');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _feedback.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Rate ${_ratingRunner ? 'runner' : 'requester'}',
    showBack: true,
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        CardBox(
          padding: const EdgeInsets.all(22),
          child: Column(
            children: [
              CategoryBadge(widget.errand.category, size: 56),
              const SizedBox(height: 12),
              Text(
                widget.errand.displayTitle,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 17,
                ),
              ),
              Text(
                widget.errand.number,
                style: const TextStyle(color: AppColors.textMuted),
              ),
              const SizedBox(height: 18),
              Text(
                'How was your ${_ratingRunner ? 'runner' : 'requester'}?',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              StarInput(
                value: _stars,
                onChanged: (v) => setState(() => _stars = v),
              ),
              SizedBox(
                height: 20,
                child: Text(
                  _labels[_stars],
                  style: const TextStyle(
                    color: AppColors.accentDark,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ),
        CardBox(
          padding: const EdgeInsets.all(18),
          child: TextField(
            controller: _feedback,
            maxLines: 4,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Feedback (optional)',
              hintText: 'Fast, polite, receipt was clear…',
              alignLabelWithHint: true,
            ),
          ),
        ),
        CustomButton(
          label: 'Submit rating',
          icon: Icons.star_rounded,
          isLoading: _loading,
          onPressed: _submit,
        ),
        const SizedBox(height: 10),
        const Text(
          'Ratings are visible on profiles without your name. One rating per errand.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
        ),
      ],
    ),
  );
}

// ------------------------------------------------------------------ report

class ReportUserScreen extends StatefulWidget {
  final String reportedUid;
  final String? errandId;
  final String errandLabel;
  const ReportUserScreen({
    super.key,
    required this.reportedUid,
    this.errandId,
    this.errandLabel = '',
  });
  @override
  State<ReportUserScreen> createState() => _ReportUserScreenState();
}

class _ReportUserScreenState extends State<ReportUserScreen> {
  static const _reasons = [
    'Did not complete the errand',
    'Overcharged / wrong amount',
    'Item damaged or wrong item',
    'Rude or unsafe behavior',
    'Harassment',
    'Suspected fake account',
    'Other',
  ];
  String? _reason;
  final _details = TextEditingController();
  bool _loading = false;

  Future<void> _submit() async {
    if (_reason == null) {
      showMsg(context, 'Choose a reason.');
      return;
    }
    if (_details.text.trim().length < 10) {
      showMsg(context, 'Please describe what happened (10+ characters).');
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Submit report?',
      message:
          'USG/OSA will review it confidentially. False reports may lead to '
          'action on your account.',
      confirm: 'Submit report',
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() => _loading = true);
    try {
      await SocialService.instance.submitReport(
        reporterId: AuthService.instance.currentUser!.uid,
        reportedId: widget.reportedUid,
        errandId: widget.errandId,
        type: 'report',
        reason: _reason!,
        details: _details.text,
      );
      if (!mounted) return;
      showMsg(context, 'Report submitted. Thank you.');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Report user',
    showBack: true,
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        const Heading(
          tag: 'Safety',
          title: 'What happened?',
          subtitle: 'Reports go only to USG/OSA administrators.',
        ),
        if (widget.errandLabel.isNotEmpty)
          InfoBox.text(
            'About errand ${widget.errandLabel}',
            icon: Icons.assignment_outlined,
          ),
        CardBox(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              for (final r in _reasons)
                OptionTile(
                  selected: _reason == r,
                  title: r,
                  onTap: () => setState(() => _reason = r),
                ),
            ],
          ),
        ),
        CardBox(
          padding: const EdgeInsets.all(18),
          child: TextField(
            controller: _details,
            maxLines: 5,
            maxLength: 2000,
            decoration: const InputDecoration(
              labelText: 'Details',
              hintText: 'Describe what happened, with times if possible.',
              alignLabelWithHint: true,
            ),
          ),
        ),
        CustomButton(
          label: 'Submit report',
          icon: Icons.flag_rounded,
          color: AppColors.danger,
          isLoading: _loading,
          onPressed: _submit,
        ),
      ],
    ),
  );
}

// ------------------------------------------------------------ report errand

void openReportErrand(BuildContext context, ErrandModel errand) =>
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ReportErrandScreen(errand: errand)),
    );

/// Lets a student flag a fake, misleading or suspicious errand for USG/OSA.
/// One report per student per errand (also enforced by the rules).
class ReportErrandScreen extends StatefulWidget {
  final ErrandModel errand;

  /// Overrides the signed-in user (tests).
  final String? reporterUid;

  const ReportErrandScreen({super.key, required this.errand, this.reporterUid});
  @override
  State<ReportErrandScreen> createState() => _ReportErrandScreenState();
}

class _ReportErrandScreenState extends State<ReportErrandScreen> {
  String? _reason;
  final _details = TextEditingController();
  bool _loading = false;
  late final String _me =
      widget.reporterUid ?? AuthService.instance.currentUser!.uid;
  late final Future<bool> _already = SocialService.instance.hasReportedErrand(
    widget.errand.id,
    _me,
  );

  Future<void> _submit() async {
    if (_reason == null) {
      showMsg(context, 'Choose a reason.');
      return;
    }
    if (_reason == 'Other' && _details.text.trim().length < 10) {
      showMsg(context, 'Please describe the problem (10+ characters).');
      return;
    }
    setState(() => _loading = true);
    try {
      await SocialService.instance.submitErrandReport(
        reporterId: _me,
        errand: widget.errand,
        reason: _reason!,
        details: _details.text,
      );
      if (!mounted) return;
      showMsg(
        context,
        'Report submitted. USG/OSA will review it. Thank you for keeping '
        'CampusKuyog safe.',
      );
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Report errand',
    showBack: true,
    body: FutureBuilder<bool>(
      future: _already,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Loading();
        }
        final e = widget.errand;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            const Heading(
              tag: 'Safety',
              title: 'What is wrong with this errand?',
              subtitle:
                  'Reports go only to USG/OSA administrators. The requester '
                  'is not told who reported it.',
            ),
            InfoBox.text(
              '${e.number} · ${e.displayTitle}',
              icon: Icons.assignment_outlined,
            ),
            if (snap.data == true)
              InfoBox.text(
                'You already reported this errand. USG/OSA will review it; '
                'you can follow it under Profile › My reports.',
                tone: InfoTone.success,
                icon: Icons.check_circle_outline_rounded,
              )
            else ...[
              CardBox(
                padding: const EdgeInsets.all(14),
                child: Column(
                  children: [
                    for (final r in AppConstants.errandReportReasons)
                      OptionTile(
                        selected: _reason == r,
                        title: r,
                        onTap: () => setState(() => _reason = r),
                      ),
                  ],
                ),
              ),
              CardBox(
                padding: const EdgeInsets.all(18),
                child: TextField(
                  controller: _details,
                  maxLines: 5,
                  maxLength: 2000,
                  decoration: const InputDecoration(
                    labelText: 'Additional details (optional)',
                    hintText: 'What makes it suspicious or incorrect?',
                    alignLabelWithHint: true,
                  ),
                ),
              ),
              CustomButton(
                label: 'Submit report',
                icon: Icons.flag_rounded,
                color: AppColors.danger,
                isLoading: _loading,
                onPressed: _submit,
              ),
            ],
          ],
        );
      },
    ),
  );
}

// ---------------------------------------------------------- rating profile

class RatingProfileScreen extends StatelessWidget {
  final String uid;
  final String title;
  const RatingProfileScreen({
    super.key,
    required this.uid,
    this.title = 'My ratings',
  });

  @override
  Widget build(BuildContext context) => AppShell(
    title: title,
    showBack: true,
    maxWidth: 760,
    body: StreamBuilder<List<RatingModel>>(
      stream: SocialService.instance.watchRatingsFor(uid),
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error!);
        if (!snap.hasData) return const Loading();
        final list = snap.data!;
        final sum = RatingSummary.of(list);
        final asRunner = RatingSummary.of(
          list.where((r) => r.role == 'runner').toList(),
        );
        final asRequester = RatingSummary.of(
          list.where((r) => r.role == 'requester').toList(),
        );
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            CardBox(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Column(
                    children: [
                      Text(
                        sum.label,
                        style: const TextStyle(
                          fontSize: 44,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      StarRow(sum.average, size: 18),
                      const SizedBox(height: 4),
                      Text(
                        '${sum.count} rating${sum.count == 1 ? '' : 's'}',
                        style: const TextStyle(color: AppColors.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    child: Column(
                      children: [
                        for (var s = 5; s >= 1; s--)
                          _Bar(
                            stars: s,
                            fraction: list.isEmpty
                                ? 0
                                : list.where((r) => r.stars == s).length /
                                      list.length,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            StatRow([
              StatTile(
                asRunner.label,
                'As runner (${asRunner.count})',
                icon: Icons.directions_run_rounded,
                color: AppColors.success,
              ),
              StatTile(
                asRequester.label,
                'As requester (${asRequester.count})',
                icon: Icons.person_outline_rounded,
              ),
            ]),
            const SectionLabel('Feedback'),
            if (list.isEmpty)
              const CardBox(
                child: EmptyState(
                  icon: Icons.star_outline_rounded,
                  title: 'No ratings yet',
                  message: 'Complete errands to receive ratings.',
                ),
              ),
            for (final r in list)
              CardBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        StarRow(r.stars.toDouble()),
                        const SizedBox(width: 8),
                        Pill(
                          r.role == 'runner' ? 'As runner' : 'As requester',
                          AppColors.primary,
                        ),
                        const Spacer(),
                        Text(
                          fmtDate(r.createdAt),
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    if (r.feedback.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(r.feedback, style: const TextStyle(height: 1.4)),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}

class _Bar extends StatelessWidget {
  final int stars;
  final double fraction;
  const _Bar({required this.stars, required this.fraction});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        SizedBox(
          width: 14,
          child: Text('$stars', style: const TextStyle(fontSize: 12)),
        ),
        const Icon(Icons.star_rounded, size: 13, color: AppColors.accentDark),
        const SizedBox(width: 6),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: 8,
              color: AppColors.accentDark,
              backgroundColor: AppColors.field,
            ),
          ),
        ),
      ],
    ),
  );
}

// ------------------------------------------------- transaction history

class TransactionHistoryScreen extends StatefulWidget {
  final String uid;

  /// 0 all, 1 as requester, 2 as runner (rewards history)
  final int initialFilter;
  const TransactionHistoryScreen({
    super.key,
    required this.uid,
    this.initialFilter = 0,
  });
  @override
  State<TransactionHistoryScreen> createState() =>
      _TransactionHistoryScreenState();
}

class _TransactionHistoryScreenState extends State<TransactionHistoryScreen> {
  late int _filter = widget.initialFilter;

  // Errands the student ran that were archived (archiving removes the
  // runner, so they are no longer in watchMyRuns), read by id from the
  // payment records. Read again only when the missing set changes.
  String _missingKey = '';
  Future<Map<String, ErrandModel>>? _archived;

  Future<Map<String, ErrandModel>> _archivedRuns(Set<String> missing) {
    final key = (missing.toList()..sort()).join(',');
    if (_archived == null || key != _missingKey) {
      _missingKey = key;
      _archived = missing.isEmpty
          ? Future.value(const {})
          : FirestoreService.instance.errandsByIds(missing);
    }
    return _archived!;
  }

  @override
  Widget build(BuildContext context) {
    final fs = FirestoreService.instance;
    return AppShell(
      title: _filter == 2 ? 'Rewards history' : 'Transaction history',
      showBack: true,
      maxWidth: 860,
      body: StreamBuilder<List<ErrandModel>>(
        stream: fs.watchMyRequests(widget.uid),
        builder: (context, rq) => StreamBuilder<List<ErrandModel>>(
          stream: fs.watchMyRuns(widget.uid),
          builder: (context, rn) => StreamBuilder<Map<String, TransactionModel>>(
            stream: fs.watchRunnerTransactions(widget.uid),
            builder: (context, tx) {
              final err = rq.error ?? rn.error;
              if (err != null) return ErrorState(err);
              if (!rq.hasData || !rn.hasData) return const SkeletonList();
              final runTx = tx.data ?? {};
              final runIds = {for (final e in rn.data!) e.id};
              return FutureBuilder<Map<String, ErrandModel>>(
                future: _archivedRuns(
                  runTx.keys.where((id) => !runIds.contains(id)).toSet(),
                ),
                builder: (context, arc) {
                  final runs = [...rn.data!, ...?arc.data?.values];
                  final items = <(ErrandModel, bool)>[
                    if (_filter != 2)
                      for (final e in rq.data!) (e, false),
                    if (_filter != 1)
                      for (final e in runs) (e, true),
                  ]..sort((a, b) => b.$1.createdAt.compareTo(a.$1.createdAt));

                  final earned = runs
                      .where((e) => e.isCompleted)
                      .fold<int>(0, (s, e) => s + e.serviceFee);
                  final spent = rq.data!
                      .where((e) => e.isCompleted)
                      .fold<int>(
                        0,
                        (s, e) =>
                            s + (e.actualCost ?? e.itemCost) + e.serviceFee,
                      );
                  // Only hours USG/OSA approved; pending and rejected are shown
                  // on the Points & hours screen.
                  final hours = runs
                      .where((e) => e.status == AppConstants.statusApproved)
                      .fold<double>(
                        0,
                        (s, e) => s + (runTx[e.id]?.hoursEarned ?? 0),
                      );

                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                    children: [
                      StatRow([
                        StatTile(
                          '₱$earned',
                          'Rewards earned',
                          icon: Icons.savings_outlined,
                          color: AppColors.success,
                        ),
                        StatTile(
                          '₱$spent',
                          'Spent on errands',
                          icon: Icons.shopping_bag_outlined,
                        ),
                        StatTile(
                          fmtHours(hours),
                          'Approved hours',
                          icon: Icons.schedule_rounded,
                          color: AppColors.accentDark,
                        ),
                      ]),
                      CardBox(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => PointsHoursScreen(uid: widget.uid),
                          ),
                        ),
                        child: const Row(
                          children: [
                            Icon(
                              Icons.workspace_premium_outlined,
                              color: AppColors.primary,
                            ),
                            SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'See your points & hours: what your points are '
                                'worth and which hours are approved',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                            Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (final (i, l) in [
                              'All',
                              'As requester',
                              'As runner',
                            ].indexed)
                              Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: ChoiceChip(
                                  label: Text(l),
                                  selected: _filter == i,
                                  showCheckmark: false,
                                  labelStyle: TextStyle(
                                    color: _filter == i
                                        ? Colors.white
                                        : AppColors.text,
                                    fontWeight: FontWeight.w700,
                                  ),
                                  onSelected: (_) =>
                                      setState(() => _filter = i),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (items.isEmpty)
                        const CardBox(
                          child: EmptyState(
                            icon: Icons.receipt_long_outlined,
                            title: 'No transactions yet',
                            message: 'Completed errands will be listed here.',
                          ),
                        ),
                      for (final (e, ran) in items)
                        CardBox(
                          onTap: () => openErrand(context, e.id),
                          child: Row(
                            children: [
                              CategoryBadge(e.category, size: 42),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      e.displayTitle,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      '${e.number} · ${fmtDate(e.createdAt)} · '
                                      '${ran ? 'You ran this' : 'You requested this'}',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    StatusPill(e.status),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    ran
                                        ? '+₱${e.serviceFee}'
                                        : '-₱${(e.actualCost ?? e.itemCost) + e.serviceFee}',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color:
                                          e.status ==
                                              AppConstants.statusCancelled
                                          ? AppColors.textMuted
                                          : (ran
                                                ? AppColors.success
                                                : AppColors.text),
                                    ),
                                  ),
                                  if (ran &&
                                      (runTx[e.id]?.hoursEarned ?? 0) > 0)
                                    Text(
                                      '${fmtHours(runTx[e.id]!.hoursEarned)} hr',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.accentDark,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}
