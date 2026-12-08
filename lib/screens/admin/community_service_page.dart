import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/hours_conversion.dart';
import '../../models/hours_submission.dart';
import '../../models/transaction_model.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/responsive.dart';
import '../../utils/ui.dart';
import '../../widgets/admin_table.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/errand_widgets.dart';
import '../../widgets/submission_timeline.dart';
import '../errands/errand_actions.dart';
import 'admin_pages.dart' show AdminPage;
import 'admin_tabs.dart';

(String, Color) submissionStatusLabel(SubmissionStatus s) => switch (s) {
  SubmissionStatus.pending => ('Pending', AppColors.warning),
  SubmissionStatus.approved => ('Approved', AppColors.success),
  SubmissionStatus.rejected => ('Rejected', AppColors.danger),
  SubmissionStatus.settled => ('Settled', AppColors.primary),
};

Widget _cell(String t, {bool bold = false, Color? color}) => Text(
  t,
  overflow: TextOverflow.ellipsis,
  style: TextStyle(
    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
    color: color,
  ),
);

/// One request for USG/OSA on the Community Service page: a conversion of
/// earned points, or an older submission of paid errands.
class HoursItem {
  final HoursSubmission? sub;
  final HoursConversion? conv;
  const HoursItem.submission(HoursSubmission this.sub) : conv = null;
  const HoursItem.conversion(HoursConversion this.conv) : sub = null;

  /// Every conversion and submission in [data].
  static List<HoursItem> all(AdminData data) => [
    for (final c in data.conversions) HoursItem.conversion(c),
    for (final s in HoursSubmission.group(data.errands, data.tx))
      HoursItem.submission(s),
  ];

  bool get isConversion => conv != null;
  String get id => conv?.id ?? sub!.id;
  String get runnerId => conv?.uid ?? sub!.runnerId;
  int get points => conv?.points ?? sub!.points;
  double get hours => conv?.hours ?? sub!.hours;
  SubmissionStatus get status => conv?.status ?? sub!.status;
  bool get countsAsApproved => conv?.countsAsApproved ?? sub!.countsAsApproved;
  int get submittedAt => conv?.createdAt ?? sub!.submittedAt;
  int? get reviewedAt => isConversion ? conv!.reviewedAt : sub!.reviewedAt;
  String? get reviewedBy => isConversion ? conv!.reviewedBy : sub!.reviewedBy;
  String get remarks => conv?.remarks ?? sub!.remarks;
  int? get settledAt => isConversion ? conv!.settledAt : sub!.settledAt;
  String? get settledBy => isConversion ? conv!.settledBy : sub!.settledBy;
  String get settlementRemark =>
      conv?.settlementRemark ?? sub!.settlementRemark;

  /// Conversion transaction id, or the errand numbers of a submission.
  String get reference => isConversion
      ? conv!.reference
      : sub!.items.map((i) => i.$1.number).join(', ');
  String get type => isConversion ? 'Conversion' : 'Errand submission';

  /// Errand to link notifications to (submissions only).
  String? get errandId => sub?.errandIds.first;

  /// Where the points go when rejected.
  String get refundNote => isConversion
      ? "$points points will go back to the runner's earned points."
      : '$points points will go back to the requesters who paid them.';

  /// The paid errands behind it: a submission's own errands, or for a
  /// conversion every errand whose points went to the runner's earned
  /// balance (the balance mixes them, so all are shown).
  List<(ErrandModel, TransactionModel)> sources(AdminData data) {
    if (sub != null) return sub!.items;
    final byId = {for (final e in data.errands) e.id: e};
    return [
      for (final t in data.tx.values)
        if (t.runnerId == runnerId &&
            t.pointsToRunner > 0 &&
            byId[t.errandId]?.pointsCredited == true)
          (byId[t.errandId]!, t),
    ]..sort((a, b) => b.$2.createdAt.compareTo(a.$2.createdAt));
  }

  /// Warning signs of farmed points (see HoursSubmission.abuseFlags).
  List<String> abuseFlags(AdminData data) =>
      (sub ?? HoursSubmission(id, runnerId, sources(data))).abuseFlags(
        data.tx.values,
      );

  /// Approves or rejects it, once (false if it was already decided).
  Future<bool> decide({
    required String adminId,
    required bool approve,
    String remarks = '',
  }) async {
    final fs = FirestoreService.instance;
    if (conv != null) {
      return fs.decideConversion(
        id: conv!.id,
        adminId: adminId,
        approve: approve,
        remarks: remarks,
      );
    }
    return await fs.decideSubmission(
          errandIds: sub!.errandIds,
          adminId: adminId,
          approve: approve,
          remarks: remarks,
        ) >
        0;
  }

  /// Marks approved hours settled, once (false if already settled).
  Future<bool> settle({required String adminId, String remark = ''}) async {
    final fs = FirestoreService.instance;
    if (conv != null) {
      return fs.settleConversion(
        id: conv!.id,
        adminId: adminId,
        remark: remark,
      );
    }
    return await fs.settleSubmission(
          errandIds: sub!.unsettledApprovedIds,
          adminId: adminId,
          remark: remark,
        ) >
        0;
  }

  /// Tells the runner about a decision or settlement.
  Future<void> notifyRunner(String adminId, String title, String body) =>
      SocialService.instance.notify(
        toUid: runnerId,
        fromUid: adminId,
        type: 'hours',
        title: title,
        body: body,
        errandId: errandId,
      );
}

/// USG/OSA validates the community service hours runners convert from
/// earned points (and older submissions of paid errands). Pending first
/// (oldest first).
class CommunityServicePage extends StatelessWidget {
  final AdminData data;
  const CommunityServicePage({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final all = HoursItem.all(data);
    final pending =
        all.where((s) => s.status == SubmissionStatus.pending).toList()
          ..sort((a, b) => a.submittedAt.compareTo(b.submittedAt));
    final approvedHours = all
        .where((s) => s.countsAsApproved)
        .fold<double>(0, (sum, s) => sum + s.hours);
    final awaitingSettlement = all
        .where((s) => s.status == SubmissionStatus.approved)
        .length;
    final rejected = all
        .where((s) => s.status == SubmissionStatus.rejected)
        .length;
    final runnersWaiting = {for (final s in pending) s.runnerId}.length;
    final flags = {for (final s in all) s.id: s.abuseFlags(data)};
    final ordered = [...pending, ...all.where((s) => !pending.contains(s))];

    return AdminPage(
      subtitle:
          'Runners convert the points they earned into community service '
          'hours (100 points = 30 minutes). Approve to add the hours to the '
          "runner's official total; reject with a reason to return the points "
          "to the runner's earned points. Once the school finishes the "
          'official processing of approved hours, mark them as settled.',
      children: [
        ResponsiveGrid(
          minItemWidth: 240,
          spacing: 16,
          children: [
            DashStatCard(
              icon: Icons.hourglass_top_rounded,
              value: '${pending.length}',
              label: 'Pending requests',
              color: pending.isEmpty ? AppColors.textMuted : AppColors.warning,
            ),
            DashStatCard(
              icon: Icons.verified_rounded,
              value: fmtHours(approvedHours),
              label: 'Approved hours',
              color: AppColors.success,
            ),
            DashStatCard(
              icon: Icons.block_rounded,
              value: '$rejected',
              label: 'Rejected requests',
              color: AppColors.danger,
            ),
            DashStatCard(
              icon: Icons.account_balance_outlined,
              value: '$awaitingSettlement',
              label: 'Approved, awaiting settlement',
              color: awaitingSettlement == 0
                  ? AppColors.textMuted
                  : AppColors.primary,
            ),
            DashStatCard(
              icon: Icons.people_alt_outlined,
              value: '$runnersWaiting',
              label: 'Runners awaiting',
              color: AppColors.info,
            ),
          ],
        ),
        const SizedBox(height: 20),
        _BulkActions(
          data: data,
          cleanPending: [
            for (final s in pending)
              if (flags[s.id]!.isEmpty) s,
          ],
          flaggedPending: pending.where((s) => flags[s.id]!.isNotEmpty).length,
          approved: all
              .where((s) => s.status == SubmissionStatus.approved)
              .toList(),
        ),
        const SizedBox(height: 16),
        AdminTable<HoursItem>(
          items: ordered,
          searchHint: 'Search runner, Student ID or transaction ID',
          search: (s, q) =>
              data.label(s.runnerId).toLowerCase().contains(q) ||
              s.reference.toLowerCase().contains(q),
          filters: [
            ('Pending', (s) => s.status == SubmissionStatus.pending),
            ('Approved', (s) => s.status == SubmissionStatus.approved),
            ('Settled', (s) => s.status == SubmissionStatus.settled),
            ('Rejected', (s) => s.status == SubmissionStatus.rejected),
            ('All', (s) => true),
          ],
          onTap: (s) => _open(context, s),
          empty: const EmptyState(
            icon: Icons.task_alt_rounded,
            title: 'All caught up',
            message: 'No requests here.',
          ),
          columns: const [
            'Runner Name',
            'Student ID',
            'Transaction ID',
            'Points',
            'Hours',
            'Date Submitted',
            'Status',
            'Review',
          ],
          cells: (s) {
            final (text, color) = submissionStatusLabel(s.status);
            final st = data.students[s.runnerId];
            return [
              DataCell(
                _cell(
                  st == null
                      ? 'Unknown'
                      : (st.shareDetails ? st.fullName : 'Name hidden'),
                  bold: true,
                ),
              ),
              DataCell(_cell(data.sid(s.runnerId))),
              DataCell(Tooltip(message: s.type, child: _cell(s.reference))),
              DataCell(_cell('${s.points}')),
              DataCell(_cell(fmtHours(s.hours))),
              DataCell(_cell(fmtDateTime(s.submittedAt))),
              DataCell(
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Pill(text, color),
                    if (flags[s.id]!.isNotEmpty) ...[
                      const SizedBox(width: 6),
                      Tooltip(
                        message: flags[s.id]!.join('\n'),
                        child: const Icon(
                          Icons.flag_rounded,
                          size: 18,
                          color: AppColors.danger,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              // The whole row opens the review (a button inside a
              // tappable row did not always get the click on the web).
              DataCell(
                Text(
                  switch (s.status) {
                    SubmissionStatus.pending => 'Review',
                    SubmissionStatus.approved => 'Settle',
                    _ => 'View',
                  },
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ];
          },
          card: (context, s) {
            final (text, color) = submissionStatusLabel(s.status);
            return CardBox(
              onTap: () => _open(context, s),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          data.label(s.runnerId),
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Pill(text, color),
                    ],
                  ),
                  const SizedBox(height: 6),
                  KeyValueRow(s.type, s.reference),
                  KeyValueRow('Points', '${s.points}'),
                  KeyValueRow('Hours', fmtHours(s.hours), bold: true),
                  KeyValueRow('Submitted', fmtDateTime(s.submittedAt)),
                  if (flags[s.id]!.isNotEmpty)
                    const Text(
                      'Check before deciding',
                      style: TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w700,
                        fontSize: 12.5,
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ],
    );
  }

  void _open(BuildContext context, HoursItem s) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => SubmissionReviewScreen(submission: s, data: data),
    ),
  );
}

/// One conversion or submission: the runner, the errands behind it, the
/// runner's earlier requests, and the decision buttons while it is pending.
class SubmissionReviewScreen extends StatefulWidget {
  final HoursItem submission;
  final AdminData data;
  const SubmissionReviewScreen({
    super.key,
    required this.submission,
    required this.data,
  });
  @override
  State<SubmissionReviewScreen> createState() => _SubmissionReviewScreenState();
}

class _SubmissionReviewScreenState extends State<SubmissionReviewScreen> {
  bool _busy = false;

  HoursItem get s => widget.submission;
  AdminData get data => widget.data;

  Future<void> _decide(bool approve) async {
    String remarks = '';
    if (approve) {
      final ok = await confirmDialog(
        context,
        title: 'Approve ${fmtHours(s.hours)} hours?',
        message:
            '${fmtHours(s.hours)} hours of community service will be added '
            'to ${data.label(s.runnerId)}\'s official total. This cannot be '
            'undone.',
        confirm: 'Approve',
      );
      if (!ok) return;
    } else {
      if (!mounted) return;
      final r = await promptText(
        context,
        title: 'Reject request',
        hint: 'Reason (shown to the runner)',
        confirm: 'Reject',
        danger: true,
        message: '${s.refundNote} The runner will see your reason.',
      );
      if (r == null || r.trim().isEmpty) return;
      remarks = r.trim();
    }
    setState(() => _busy = true);
    try {
      final done = await s.decide(
        adminId: data.adminUid,
        approve: approve,
        remarks: remarks,
      );
      if (done) {
        await s.notifyRunner(
          data.adminUid,
          approve
              ? 'Community service hours approved'
              : 'Community service hours rejected',
          approve
              ? '${fmtHours(s.hours)} hours (${s.points} points) were added '
                    'to your official community service total.'
              : 'Your ${fmtHours(s.hours)} hours (${s.points} points) were '
                    'not approved. Reason: $remarks'
                    '${s.isConversion ? ' The points were returned to your earned points.' : ''}',
        );
      }
      if (!mounted) return;
      showMsg(
        context,
        !done
            ? 'This request was already decided.'
            : (approve ? 'Hours approved.' : 'Request rejected.'),
      );
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _settle() async {
    final remark = await showDialog<String>(
      context: context,
      builder: (_) => const _SettleDialog(),
    );
    if (remark == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final done = await s.settle(adminId: data.adminUid, remark: remark);
      if (done) {
        await s.notifyRunner(
          data.adminUid,
          'Community service hours settled',
          'The official school processing of your ${fmtHours(s.hours)} '
              'approved hours is complete.'
              '${remark.isEmpty ? '' : ' Remark: $remark'}',
        );
      }
      if (!mounted) return;
      showMsg(
        context,
        !done ? 'This request was already settled.' : 'Marked as settled.',
      );
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final runner = data.students[s.runnerId];
    final (text, color) = submissionStatusLabel(s.status);
    final history = HoursItem.all(data)
        .where((h) => h.runnerId == s.runnerId && h.id != s.id)
        .toList();
    final sources = s.sources(data);
    final pending = s.status == SubmissionStatus.pending;
    final g = Responsive.gutter(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(s.isConversion ? 'Review conversion' : 'Review submission'),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(g, 16, g, 32),
        children: [
          ContentWidth(
            maxWidth: 820,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CardBox(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          InitialsAvatar(
                            runner?.shareDetails == true
                                ? runner!.fullName
                                : '?',
                            size: 46,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              data.label(s.runnerId),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          Pill(text, color),
                        ],
                      ),
                      const Divider(height: 24),
                      KeyValueRow(
                        'Hours',
                        fmtHours(s.hours),
                        bold: true,
                        valueColor: AppColors.success,
                      ),
                      KeyValueRow('Points', '${s.points}'),
                      KeyValueRow(
                        s.isConversion ? 'Conversion ID' : 'Errands',
                        s.reference,
                      ),
                      KeyValueRow(
                        s.isConversion ? 'Converted' : 'Submitted',
                        fmtDateTime(s.submittedAt),
                      ),
                      KeyValueRow('Student ID', data.sid(s.runnerId)),
                      if (runner != null) ...[
                        if (runner.shareDetails) ...[
                          KeyValueRow('Program', runner.courseLine),
                          if (runner.email.isNotEmpty)
                            KeyValueRow('Email', runner.email),
                        ],
                        KeyValueRow(
                          'Official hours now',
                          fmtHours(runner.serviceHours),
                        ),
                        if (s.isConversion)
                          KeyValueRow(
                            'Earned points left',
                            '${runner.earnedPoints}',
                          ),
                      ],
                      if (s.reviewedAt != null) ...[
                        KeyValueRow('Decided', fmtDateTime(s.reviewedAt!)),
                        KeyValueRow('Decided by', _adminName(s.reviewedBy)),
                      ],
                      if (s.remarks.isNotEmpty)
                        KeyValueRow('Remarks', s.remarks),
                      if (s.settledAt != null) ...[
                        KeyValueRow('Settled', fmtDateTime(s.settledAt!)),
                        KeyValueRow('Settled by', _adminName(s.settledBy)),
                      ],
                      if (s.settlementRemark.isNotEmpty)
                        KeyValueRow('Processing remark', s.settlementRemark),
                    ],
                  ),
                ),
                const SectionLabel('Processing history'),
                CardBox(
                  child: s.isConversion
                      ? SubmissionTimeline.conversion(s.conv!)
                      : SubmissionTimeline(s.sub!),
                ),
                if (s.status == SubmissionStatus.approved) ...[
                  InfoBox.text(
                    'Approved by USG/OSA. When the school has finished the '
                    'official processing of these hours, mark them as '
                    'settled. The runner will see it.',
                  ),
                  const SizedBox(height: 8),
                  CustomButton(
                    label: 'Mark as settled',
                    icon: Icons.task_alt_rounded,
                    isLoading: _busy,
                    onPressed: _busy ? null : _settle,
                  ),
                ],
                if (s.abuseFlags(data) case final f when f.isNotEmpty)
                  InfoBox.text(
                    'Check before deciding:\n${f.map((x) => '• $x').join('\n')}\n'
                    'Look at the related errands below. This is only a '
                    'warning; you decide.',
                    tone: InfoTone.danger,
                  ),
                if (pending) ...[
                  InfoBox.text(
                    s.isConversion
                        ? 'The points come from payment records checked by '
                              'the database when each requester paid, and '
                              'left the runner\'s earned points when they '
                              'converted. Rejecting returns them there.'
                        : 'Hours and points come from the payment records, '
                              'checked by the database when the requester '
                              'paid. Rejecting returns the points to the '
                              'requesters.',
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: CustomButton(
                          label: 'Reject',
                          outlined: true,
                          color: AppColors.danger,
                          onPressed: _busy ? null : () => _decide(false),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: CustomButton(
                          label: 'Approve',
                          color: AppColors.success,
                          isLoading: _busy,
                          onPressed: _busy ? null : () => _decide(true),
                        ),
                      ),
                    ],
                  ),
                ],
                SectionLabel(
                  s.isConversion
                      ? 'Where the runner\'s earned points came from'
                      : 'Related errands',
                ),
                if (sources.isEmpty)
                  const CardBox(
                    child: Text(
                      'No paid errands found.',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                for (final (e, t) in sources)
                  CardBox(
                    onTap: () => openErrand(context, e.id),
                    child: Row(
                      children: [
                        CategoryBadge(e.category, size: 40),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${e.number} · ${e.displayTitle}',
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                'Requester ${data.label(t.requesterId)} · '
                                'paid ${fmtDate(t.createdAt)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '${t.pointsToRunner} pts · '
                          '${fmtHours(t.hoursEarned)} hr',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ],
                    ),
                  ),
                const SectionLabel('Runner\'s other requests'),
                if (history.isEmpty)
                  const CardBox(
                    child: Text(
                      'No other requests.',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                for (final h in history)
                  CardBox(
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${fmtDate(h.submittedAt)} · ${h.type} · '
                            '${h.points} points'
                            '${h.remarks.isEmpty ? '' : ' · ${h.remarks}'}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${fmtHours(h.hours)} hr',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(width: 8),
                        Pill(
                          submissionStatusLabel(h.status).$1,
                          submissionStatusLabel(h.status).$2,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _adminName(String? uid) =>
      uid == null ? '—' : (uid == data.adminUid ? 'You' : 'USG/OSA admin');
}

/// Asks to confirm the settlement, with an optional processing remark.
/// Returns the remark ('' when none), or null when cancelled.
class _SettleDialog extends StatefulWidget {
  final int count; // more than 1: settling several submissions at once
  const _SettleDialog({this.count = 1});
  @override
  State<_SettleDialog> createState() => _SettleDialogState();
}

class _SettleDialogState extends State<_SettleDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    title: const Text(
      'Mark as settled?',
      style: TextStyle(fontWeight: FontWeight.w800),
    ),
    content: SizedBox(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.count > 1
                ? 'Are you sure you want to mark these ${widget.count} '
                      'community service submissions as officially settled? '
                      'This cannot be undone.'
                : 'Are you sure you want to mark this community service '
                      'submission as officially settled? This cannot be '
                      'undone.',
            style: const TextStyle(height: 1.4),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _ctrl,
            maxLength: 400,
            maxLines: 3,
            minLines: 1,
            decoration: const InputDecoration(
              hintText: 'Processing remark (optional)',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: AppColors.primary),
        onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
        child: const Text('Mark as settled'),
      ),
    ],
  );
}

/// One click for the routine work: approve every pending submission without
/// warning flags (flagged ones stay for a manual review), and mark every
/// approved submission as settled after the school's processing. Each
/// errand still goes through its own checked transaction.
class _BulkActions extends StatefulWidget {
  final AdminData data;
  final List<HoursItem> cleanPending;
  final int flaggedPending;
  final List<HoursItem> approved;
  const _BulkActions({
    required this.data,
    required this.cleanPending,
    required this.flaggedPending,
    required this.approved,
  });
  @override
  State<_BulkActions> createState() => _BulkActionsState();
}

class _BulkActionsState extends State<_BulkActions> {
  String? _busy; // what is running

  double _hours(List<HoursItem> l) => l.fold(0, (sum, s) => sum + s.hours);

  Future<void> _approveAll() async {
    final list = widget.cleanPending;
    final ok = await confirmDialog(
      context,
      title: 'Approve ${list.length} requests?',
      message:
          '${fmtHours(_hours(list))} hours in total will be added to the '
          'runners\' official totals. '
          '${widget.flaggedPending == 0 ? '' : '${widget.flaggedPending} flagged request(s) are left for you to review one by one. '}'
          'This cannot be undone.',
      confirm: 'Approve all',
    );
    if (!ok) return;
    await _run('approve', list, (s) async {
      final done = await s.decide(adminId: widget.data.adminUid, approve: true);
      if (done) {
        await s.notifyRunner(
          widget.data.adminUid,
          'Community service hours approved',
          '${fmtHours(s.hours)} hours (${s.points} points) were added to '
              'your official community service total.',
        );
      }
      return done;
    });
  }

  Future<void> _settleAll() async {
    final list = widget.approved;
    final remark = await showDialog<String>(
      context: context,
      builder: (_) => _SettleDialog(count: list.length),
    );
    if (remark == null || !mounted) return;
    await _run('settle', list, (s) async {
      final done = await s.settle(
        adminId: widget.data.adminUid,
        remark: remark,
      );
      if (done) {
        await s.notifyRunner(
          widget.data.adminUid,
          'Community service hours settled',
          'The official school processing of your ${fmtHours(s.hours)} '
              'approved hours is complete.'
              '${remark.isEmpty ? '' : ' Remark: $remark'}',
        );
      }
      return done;
    });
  }

  Future<void> _run(
    String what,
    List<HoursItem> list,
    Future<bool> Function(HoursItem) job,
  ) async {
    setState(() => _busy = what);
    var done = 0, failed = 0;
    for (final s in list) {
      try {
        if (await job(s)) done++;
      } catch (_) {
        failed++;
      }
    }
    if (mounted) {
      setState(() => _busy = null);
      showMsg(
        context,
        '${what == 'approve' ? 'Approved' : 'Settled'} $done request(s).'
        '${failed == 0 ? '' : ' $failed could not be saved; try again.'}',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final clean = widget.cleanPending.length;
    final approved = widget.approved.length;
    if (clean == 0 && approved == 0 && widget.flaggedPending == 0) {
      return const SizedBox.shrink();
    }
    return CardBox(
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: AppColors.success),
            onPressed: clean == 0 || _busy != null ? null : _approveAll,
            icon: _busy == 'approve'
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.done_all_rounded),
            label: Text('Approve all unflagged ($clean)'),
          ),
          OutlinedButton.icon(
            onPressed: approved == 0 || _busy != null ? null : _settleAll,
            icon: _busy == 'settle'
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.task_alt_rounded),
            label: Text('Settle all approved ($approved)'),
          ),
          if (widget.flaggedPending > 0)
            Text(
              '${widget.flaggedPending} flagged: review one by one',
              style: const TextStyle(
                color: AppColors.danger,
                fontWeight: FontWeight.w700,
              ),
            ),
        ],
      ),
    );
  }
}
