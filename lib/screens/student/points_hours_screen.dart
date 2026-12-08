import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/errand_model.dart';
import '../../models/hours_conversion.dart';
import '../../models/hours_submission.dart';
import '../../models/student_model.dart';
import '../../models/transaction_model.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/errand_widgets.dart';
import '../../widgets/submission_timeline.dart';
import '../errands/errand_actions.dart';

export '../../models/hours_submission.dart' show pointsToHours;

/// Converts [points] of the runner's earned balance into community service
/// hours for USG/OSA validation and leaves the runner a receipt in their
/// notifications. Returns the conversion id.
Future<String> convertEarnedPoints(String uid, int points) async {
  final id = await FirestoreService.instance.convertPoints(
    uid: uid,
    points: points,
  );
  try {
    await SocialService.instance.notify(
      toUid: uid,
      fromUid: uid,
      allowSelf: true,
      type: 'hours',
      title: 'Points converted: waiting for USG/OSA',
      body:
          '$points points (${fmtHours(pointsToHours(points))} hours) were '
          'sent to USG/OSA for validation. You will be notified of the '
          'decision.',
    );
  } catch (_) {
    // The conversion is saved; the receipt is only a courtesy.
  }
  return id;
}

/// The student's points, what they are worth in community service hours,
/// the points they earned as a runner and their conversion into hours, and
/// every conversion (and older submission) with the USG/OSA decision.
class PointsHoursScreen extends StatefulWidget {
  final String uid;
  const PointsHoursScreen({super.key, required this.uid});
  @override
  State<PointsHoursScreen> createState() => _PointsHoursScreenState();
}

class _PointsHoursScreenState extends State<PointsHoursScreen> {
  final _fs = FirestoreService.instance;
  late var _student = _fs.watchStudentDoc(widget.uid);
  late var _runTx = _fs.watchRunnerTransactions(widget.uid);
  late var _paidTx = _fs.watchRequesterTransactions(widget.uid);
  late var _conversions = _fs.watchConversions(widget.uid);

  void _resubscribe() => setState(() {
    _student = _fs.watchStudentDoc(widget.uid);
    _runTx = _fs.watchRunnerTransactions(widget.uid);
    _paidTx = _fs.watchRequesterTransactions(widget.uid);
    _conversions = _fs.watchConversions(widget.uid);
    _errands = null; // reload the errand details too
  });
  bool _converting = false;

  // Paid errands whose points are being (or could not be) added to the
  // earned balance; each is tried once per visit.
  final _creditTried = <String>{};
  bool _crediting = false;
  Object? _creditError;

  // Errands are read again only when the payment records change (new
  // payment) or after a submission.
  String _loadedFor = '';
  Future<Map<String, ErrandModel>>? _errands;

  Future<Map<String, ErrandModel>> _errandsFor(
    Map<String, TransactionModel> tx,
  ) {
    final ids = [
      for (final t in tx.values)
        if (t.pointsToRunner > 0) t.errandId,
    ]..sort();
    final key = ids.join(',');
    if (_errands == null || key != _loadedFor) {
      _loadedFor = key;
      _errands = _fs.errandsByIds(ids);
    }
    return _errands!;
  }

  /// Adds the points of paid errands to the earned balance (once each;
  /// the rules check every amount). Runs by itself when new ones appear.
  void _creditLater(List<(ErrandModel, TransactionModel)> items) {
    final ids = [
      for (final (e, _) in items)
        if (!_creditTried.contains(e.id)) e.id,
    ];
    if (ids.isEmpty || _crediting) return;
    _creditTried.addAll(ids);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      setState(() => _crediting = true);
      try {
        await _fs.creditAllEarned(widget.uid, ids);
        _creditError = null;
      } catch (e) {
        _creditError = e;
      } finally {
        _errands = null; // read the credited errands again
        if (mounted) setState(() => _crediting = false);
      }
    });
  }

  Future<void> _convert(int balance) async {
    final points = await showDialog<int>(
      context: context,
      builder: (_) => ConvertPointsDialog(balance: balance),
    );
    if (points == null || !mounted) return;
    final ok = await confirmDialog(
      context,
      title: 'Confirm conversion',
      message:
          'Are you sure you want to convert these points into community '
          'service hours and submit them to USG/OSA for validation?',
      confirm: 'Confirm Conversion',
      body: Column(
        children: [
          _line('Points to convert', '$points'),
          _line(
            'Community service',
            '${fmtHours(pointsToHours(points))} hours',
            strong: true,
          ),
          _line('Remaining points', '${balance - points}'),
          _line('Status after', 'Pending'),
        ],
      ),
    );
    if (!ok || !mounted) return;
    setState(() => _converting = true);
    try {
      await convertEarnedPoints(widget.uid, points);
      if (mounted) {
        showMsg(context, 'Converted. Waiting for USG/OSA validation.');
      }
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _converting = false);
    }
  }

  // Plain rows: dialogs size their content by intrinsics, which
  // KeyValueRow (a LayoutBuilder) does not support.
  static Widget _line(String k, String v, {bool strong = false}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      children: [
        Text(k, style: const TextStyle(color: AppColors.textMuted)),
        const Spacer(),
        Text(
          v,
          style: TextStyle(
            fontWeight: strong ? FontWeight.w800 : FontWeight.w600,
            color: strong ? AppColors.success : null,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Points & hours',
    showBack: true,
    maxWidth: 860,
    body: StreamBuilder<StudentModel?>(
      stream: _student,
      builder: (context, sSnap) => StreamBuilder<Map<String, TransactionModel>>(
        stream: _runTx,
        builder: (context, tSnap) =>
            StreamBuilder<Map<String, TransactionModel>>(
              stream: _paidTx,
              builder: (context, pSnap) {
                final err = sSnap.error ?? tSnap.error ?? pSnap.error;
                if (err != null) {
                  return ErrorState(err, onRetry: _resubscribe);
                }
                if (!sSnap.hasData || !tSnap.hasData || !pSnap.hasData) {
                  return const SkeletonList();
                }
                final s = sSnap.data!;
                final tx = tSnap.data!;
                final used = pSnap.data!.values.fold<int>(
                  0,
                  (sum, t) => sum + t.pointsToRunner,
                );
                return StreamBuilder<List<HoursConversion>>(
                  stream: _conversions,
                  builder: (context, cSnap) {
                    if (cSnap.hasError) {
                      return ErrorState(cSnap.error!, onRetry: _resubscribe);
                    }
                    if (!cSnap.hasData) return const SkeletonList();
                    return FutureBuilder<Map<String, ErrandModel>>(
                      future: _errandsFor(tx),
                      builder: (context, eSnap) {
                        if (eSnap.hasError) {
                          return ErrorState(
                            eSnap.error!,
                            onRetry: _resubscribe,
                          );
                        }
                        if (!eSnap.hasData) return const SkeletonList();
                        return _body(
                          s,
                          used,
                          tx,
                          eSnap.data!.values,
                          cSnap.data!,
                        );
                      },
                    );
                  },
                );
              },
            ),
      ),
    ),
  );

  Widget _body(
    StudentModel s,
    int used,
    Map<String, TransactionModel> tx,
    Iterable<ErrandModel> errands,
    List<HoursConversion> convs,
  ) {
    final uncredited = HoursSubmission.eligible(errands, tx);
    _creditLater(uncredited);
    final subs = HoursSubmission.group(errands, tx);
    double total(SubmissionStatus st) =>
        subs
            .where((x) => x.status == st)
            .fold<double>(0, (a, x) => a + x.hours) +
        convs
            .where((x) => x.status == st)
            .fold<double>(0, (a, x) => a + x.hours);
    final pendingPts =
        subs
            .where((x) => x.status == SubmissionStatus.pending)
            .fold<int>(0, (a, x) => a + x.points) +
        convs
            .where((x) => x.status == SubmissionStatus.pending)
            .fold<int>(0, (a, x) => a + x.points);
    final earned = [
      for (final e in errands)
        if (e.pointsCredited && tx[e.id] != null) (e, tx[e.id]!),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        _WalletCard(points: s.points, used: used),
        _ConvertCard(
          balance: s.earnedPoints,
          busy: _converting,
          crediting: _crediting,
          uncredited: uncredited.fold<int>(
            0,
            (a, i) => a + i.$2.pointsToRunner,
          ),
          creditError: _creditError,
          onConvert: () => _convert(s.earnedPoints),
        ),
        const SectionLabel('Your community service hours'),
        StatRow([
          StatTile(
            fmtHours(s.serviceHours),
            'Approved (official)',
            icon: Icons.verified_outlined,
            color: AppColors.success,
          ),
          StatTile(
            fmtHours(total(SubmissionStatus.pending)),
            'Pending',
            icon: Icons.hourglass_top_rounded,
            color: AppColors.warning,
          ),
          StatTile(
            fmtHours(total(SubmissionStatus.rejected)),
            'Rejected',
            icon: Icons.block_rounded,
            color: AppColors.danger,
          ),
        ]),
        if (pendingPts > 0)
          InfoBox.text(
            '$pendingPts points (${fmtHours(total(SubmissionStatus.pending))} '
            'hours) are waiting for USG/OSA validation.',
            tone: InfoTone.warning,
          ),
        if (total(SubmissionStatus.approved) + total(SubmissionStatus.settled) >
            0)
          InfoBox.text(
            'Officially settled: ${fmtHours(total(SubmissionStatus.settled))} '
            'hr · Approved, waiting for official school processing: '
            '${fmtHours(total(SubmissionStatus.approved))} hr',
            tone: InfoTone.success,
          ),
        const _HowItWorks(),
        const SectionLabel('Conversion history'),
        if (convs.isEmpty)
          const CardBox(
            child: EmptyState(
              icon: Icons.schedule_rounded,
              title: 'No conversions yet',
              message:
                  'Points you earn as a runner collect in your earned '
                  'balance. Convert them here when you are ready.',
            ),
          ),
        for (final c in convs) _ConversionCard(c),
        if (earned.isNotEmpty || convs.isNotEmpty) ...[
          const SectionLabel('Earned points history'),
          _EarnedHistory(earned: earned, conversions: convs),
        ],
        if (subs.isNotEmpty) ...[
          const SectionLabel('Earlier submissions'),
          for (final x in subs) _SubmissionCard(x),
        ],
      ],
    );
  }
}

class _WalletCard extends StatelessWidget {
  final int points;
  final int used;
  const _WalletCard({required this.points, required this.used});

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: AppColors.primary,
      borderRadius: BorderRadius.circular(22),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Your points (available to spend)',
          style: TextStyle(color: Colors.white70, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          '$points points',
          style: const TextStyle(
            color: Colors.white,
            fontSize: 30,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '= ${fmtHours(pointsToHours(points))} hours of community service',
          style: const TextStyle(
            color: AppColors.accent,
            fontSize: 16,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'for the runners you pay with points · $used points used so far',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white.withAlpha(30),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Text(
            '1 point = ₱1   ·   100 points = 30 minutes',
            style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

/// The runner's earned points and the button to convert them.
class _ConvertCard extends StatelessWidget {
  final int balance;
  final bool busy;
  final bool crediting;
  final int uncredited;
  final Object? creditError;
  final VoidCallback onConvert;
  const _ConvertCard({
    required this.balance,
    required this.busy,
    required this.crediting,
    required this.uncredited,
    required this.creditError,
    required this.onConvert,
  });

  @override
  Widget build(BuildContext context) => CardBox(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Earned as a runner',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        ),
        const SizedBox(height: 10),
        KeyValueRow('Accumulated points', '$balance'),
        KeyValueRow(
          'Equivalent hours',
          fmtHours(pointsToHours(balance)),
          bold: true,
          valueColor: AppColors.success,
        ),
        const KeyValueRow('Rate', '100 points = 30 minutes'),
        if (uncredited > 0)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              creditError != null && !crediting
                  ? '$uncredited points from completed errands could not be '
                        'added yet: ${errText(creditError!)}'
                  : 'Adding $uncredited points from completed errands...',
              style: TextStyle(
                fontSize: 12.5,
                color: creditError != null && !crediting
                    ? AppColors.danger
                    : AppColors.textMuted,
              ),
            ),
          ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: CustomButton(
            label: 'Convert Points to Community Service Hours',
            icon: Icons.swap_horiz_rounded,
            isLoading: busy,
            onPressed: busy || balance <= 0 ? null : onConvert,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          balance <= 0
              ? 'Points you are paid for completed errands collect here.'
              : 'Nothing is converted until you choose to. Converted points '
                    'are checked by USG/OSA.',
          style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
      ],
    ),
  );
}

/// Asks how many earned points to convert (all by default). Returns the
/// amount, or null when cancelled.
class ConvertPointsDialog extends StatefulWidget {
  final int balance;
  const ConvertPointsDialog({super.key, required this.balance});
  @override
  State<ConvertPointsDialog> createState() => _ConvertPointsDialogState();
}

class _ConvertPointsDialogState extends State<ConvertPointsDialog> {
  late final _ctrl = TextEditingController(text: '${widget.balance}');

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  int get _points => int.tryParse(_ctrl.text.trim()) ?? 0;

  String? get _error {
    final p = _points;
    if (p <= 0) return 'Enter at least 1 point.';
    if (p > widget.balance) return 'You only have ${widget.balance} points.';
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final p = _points;
    final err = _error;
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: const Text(
        'Convert points to hours',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      // Fixed width: see confirmDialog.
      content: SizedBox(
        width: (MediaQuery.sizeOf(context).width - 128)
            .clamp(200, 440)
            .toDouble(),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _PointsHoursScreenState._line(
                'Current accumulated points',
                '${widget.balance}',
              ),
              _PointsHoursScreenState._line(
                'Equivalent hours',
                fmtHours(pointsToHours(widget.balance)),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const ValueKey('convertPoints'),
                controller: _ctrl,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: 'Points to convert',
                  errorText: err,
                  suffixIcon: TextButton(
                    onPressed: () =>
                        setState(() => _ctrl.text = '${widget.balance}'),
                    child: const Text('All'),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              _PointsHoursScreenState._line(
                'Community service',
                err == null ? '${fmtHours(pointsToHours(p))} hours' : '-',
                strong: true,
              ),
              _PointsHoursScreenState._line(
                'Remaining points',
                err == null ? '${widget.balance - p}' : '-',
              ),
              _PointsHoursScreenState._line('Rate', '100 points = 30 minutes'),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
          onPressed: err == null ? () => Navigator.pop(context, p) : null,
          child: const Text('Continue'),
        ),
      ],
    );
  }
}

/// Where the earned points came from (paid errands) and went (conversions).
class _EarnedHistory extends StatelessWidget {
  final List<(ErrandModel, TransactionModel)> earned;
  final List<HoursConversion> conversions;
  const _EarnedHistory({required this.earned, required this.conversions});

  @override
  Widget build(BuildContext context) {
    final rows = <(int, Widget)>[
      for (final (e, t) in earned)
        (
          t.createdAt,
          _row(
            '+${t.pointsToRunner}',
            '${e.number} · ${e.displayTitle}',
            'Paid in points · ${fmtDateTime(t.createdAt)}',
            AppColors.success,
            onTap: () => openErrand(context, e.id),
          ),
        ),
      for (final c in conversions) ...[
        (
          c.createdAt,
          _row(
            '-${c.points}',
            'Converted · ${c.reference}',
            fmtDateTime(c.createdAt),
            AppColors.text,
          ),
        ),
        if (c.status == SubmissionStatus.rejected && c.reviewedAt != null)
          (
            c.reviewedAt!,
            _row(
              '+${c.points}',
              'Returned: conversion ${c.reference} rejected',
              fmtDateTime(c.reviewedAt!),
              AppColors.warning,
            ),
          ),
      ],
    ]..sort((a, b) => b.$1.compareTo(a.$1));
    return CardBox(child: Column(children: [for (final (_, w) in rows) w]));
  }

  static Widget _row(
    String amount,
    String title,
    String sub,
    Color color, {
    VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(8),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(
                  sub,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            amount,
            style: TextStyle(fontWeight: FontWeight.w800, color: color),
          ),
        ],
      ),
    ),
  );
}

class _ConversionCard extends StatelessWidget {
  final HoursConversion c;
  const _ConversionCard(this.c);

  @override
  Widget build(BuildContext context) {
    final (text, color) = switch (c.status) {
      SubmissionStatus.rejected => (
        'Rejected · points returned',
        AppColors.danger,
      ),
      final st => _SubmissionCard.label(st),
    };
    final rejected = c.status == SubmissionStatus.rejected;
    return CardBox(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Converted ${fmtDateTime(c.createdAt)}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Reference ${c.reference}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Pill(text, color),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${fmtHours(c.hours)} hr',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: rejected ? AppColors.textMuted : AppColors.text,
                      decoration: rejected ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  Text(
                    '${c.points} points',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const Divider(height: 18),
          SubmissionTimeline.conversion(c),
        ],
      ),
    );
  }
}

class _HowItWorks extends StatelessWidget {
  const _HowItWorks();

  static const _steps = [
    'The requester pays the reward and item cost with points instead of cash.',
    'The points collect in the runner\'s earned balance. Nothing turns into '
        'hours by itself.',
    'When ready, the runner converts all or part of the balance here '
        '(100 points = 30 minutes) and it goes to USG/OSA for validation.',
    'USG/OSA approves (the hours are added to the official total) or rejects '
        'with a reason (the points go back to the runner\'s earned balance).',
  ];

  @override
  Widget build(BuildContext context) => CardBox(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'How points become community service hours',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        ),
        const SizedBox(height: 10),
        for (final (i, step) in _steps.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 11,
                  backgroundColor: AppColors.primaryLight,
                  child: Text(
                    '${i + 1}',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(step)),
              ],
            ),
          ),
        const Text(
          'Paid in cash: no hours. Only approved hours count toward your '
          'official total.',
          style: TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
      ],
    ),
  );
}

class _SubmissionCard extends StatelessWidget {
  final HoursSubmission sub;
  const _SubmissionCard(this.sub);

  static (String, Color) label(SubmissionStatus s) => switch (s) {
    SubmissionStatus.approved => ('Approved', AppColors.success),
    SubmissionStatus.settled => ('Settled', AppColors.primary),
    SubmissionStatus.pending => ('Pending', AppColors.warning),
    SubmissionStatus.rejected => (
      'Rejected · points refunded',
      AppColors.danger,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final (text, color) = label(sub.status);
    final rejected = sub.status == SubmissionStatus.rejected;
    return CardBox(
      onTap: () => openErrand(context, sub.items.first.$1.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Submitted ${fmtDateTime(sub.submittedAt)}',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [for (final (e, _) in sub.items) e.number].join(', '),
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Pill(text, color),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${fmtHours(sub.hours)} hr',
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                      color: rejected ? AppColors.textMuted : AppColors.text,
                      decoration: rejected ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  Text(
                    '${sub.points} points',
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const Divider(height: 18),
          SubmissionTimeline(sub),
        ],
      ),
    );
  }
}
