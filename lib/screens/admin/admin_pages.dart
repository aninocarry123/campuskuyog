import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../models/errand_model.dart';
import '../../models/social_models.dart';
import '../../models/student_model.dart';
import '../../models/transaction_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/responsive.dart';
import '../../utils/ui.dart';
import '../../widgets/admin_table.dart';
import '../../widgets/common.dart';
import '../../widgets/errand_widgets.dart';
import '../errands/errand_actions.dart';
import 'admin_tabs.dart';
import 'student_trace_screen.dart';

/// Page wrapper: scrollable, padded, width-limited.
class AdminPage extends StatelessWidget {
  final String? subtitle;
  final List<Widget> children;
  const AdminPage({super.key, this.subtitle, required this.children});
  @override
  Widget build(BuildContext context) {
    final g = Responsive.gutter(context);
    return ListView(
      padding: EdgeInsets.fromLTRB(g, 20, g, 32),
      children: [
        ContentWidth(
          maxWidth: 1400,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Text(
                    subtitle!,
                    style: const TextStyle(color: AppColors.textMuted),
                  ),
                ),
              ...children,
            ],
          ),
        ),
      ],
    );
  }
}

Future<void> _guard(
  BuildContext context,
  Future<void> Function() job, [
  String? ok,
]) async {
  try {
    await job();
    if (ok != null && context.mounted) showMsg(context, ok);
  } catch (e) {
    if (context.mounted) showMsg(context, errText(e));
  }
}

Widget _cellText(String t, {bool bold = false, Color? color}) => Text(
  t,
  overflow: TextOverflow.ellipsis,
  style: TextStyle(
    fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
    color: color,
  ),
);

// =============================================================== dashboard

class AdminDashboardPage extends StatelessWidget {
  final AdminData data;
  final int pendingVerifications;
  final int openReports;
  final ValueChanged<int> onNavigate;
  const AdminDashboardPage({
    super.key,
    required this.data,
    required this.pendingVerifications,
    required this.openReports,
    required this.onNavigate,
  });

  @override
  Widget build(BuildContext context) {
    final students = data.students.values.toList();
    final e = data.errands.where((x) => !x.archived).toList();
    final verified = students.where((s) => s.isVerified).length;
    final active = e.where((x) => x.isRunning || x.isOpen).length;
    final completed = e.where((x) => x.isCompleted).length;
    final cancelled = e
        .where((x) => x.status == AppConstants.statusCancelled)
        .length;
    final suspended = students.where((s) => s.suspended).length;
    final hoursPending = e
        .where((x) => x.status == AppConstants.statusHoursPending)
        .length;
    final disputes = e
        .where((x) => x.status == AppConstants.statusDisputed)
        .toList();

    return AdminPage(
      subtitle:
          'Signed in as ${AuthService.instance.currentUser?.email ?? 'admin'}',
      children: [
        ResponsiveGrid(
          minItemWidth: 240,
          spacing: 16,
          children: [
            DashStatCard(
              icon: Icons.groups_rounded,
              value: '${students.length}',
              label: 'Registered students',
              onTap: () => onNavigate(1),
            ),
            DashStatCard(
              icon: Icons.verified_rounded,
              value: '$verified',
              label: 'Verified students',
              color: AppColors.success,
              onTap: () => onNavigate(1),
            ),
            DashStatCard(
              icon: Icons.pending_actions_rounded,
              value: '$pendingVerifications',
              label: 'Pending verifications',
              color: AppColors.warning,
              hint: pendingVerifications > 0 ? 'Review now' : null,
              onTap: () => onNavigate(2),
            ),
            DashStatCard(
              icon: Icons.directions_run_rounded,
              value: '$active',
              label: 'Active errands',
              color: AppColors.info,
              onTap: () => onNavigate(3),
            ),
            DashStatCard(
              icon: Icons.task_alt_rounded,
              value: '$completed',
              label: 'Completed errands',
              color: AppColors.success,
              onTap: () => onNavigate(3),
            ),
            DashStatCard(
              icon: Icons.cancel_outlined,
              value: '$cancelled',
              label: 'Cancelled errands',
              color: AppColors.textMuted,
              onTap: () => onNavigate(3),
            ),
            DashStatCard(
              icon: Icons.report_gmailerrorred_rounded,
              value: '$openReports',
              label: 'Open reports & disputes',
              color: AppColors.danger,
              onTap: () => onNavigate(5),
            ),
            DashStatCard(
              icon: Icons.block_rounded,
              value: '$suspended',
              label: 'Suspended accounts',
              color: AppColors.danger,
              onTap: () => onNavigate(1),
            ),
          ],
        ),
        const SizedBox(height: 24),
        ResponsiveBuilder(
          builder: (context, size) {
            final queue = CardBox(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Action queue',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  _QueueRow(
                    Icons.badge_outlined,
                    'Student IDs to verify',
                    pendingVerifications,
                    () => onNavigate(2),
                  ),
                  _QueueRow(
                    Icons.gavel_rounded,
                    'Disputed errands',
                    disputes.length,
                    () => onNavigate(5),
                  ),
                  _QueueRow(
                    Icons.flag_outlined,
                    'Open reports',
                    openReports,
                    () => onNavigate(5),
                  ),
                  _QueueRow(
                    Icons.workspace_premium_outlined,
                    'Recognition hours to validate',
                    hoursPending,
                    () => onNavigate(7),
                  ),
                  _QueueRow(
                    Icons.delete_sweep_outlined,
                    'Data deletion requests',
                    students.where((s) => s.deletionRequested).length,
                    () => onNavigate(1),
                  ),
                  _QueueRow(
                    Icons.content_copy_rounded,
                    'Accounts sharing a Student ID',
                    () {
                      final c = <String, int>{};
                      for (final s in students) {
                        c[s.studentId] = (c[s.studentId] ?? 0) + 1;
                      }
                      return students.where((s) => c[s.studentId]! > 1).length;
                    }(),
                    () => onNavigate(1),
                  ),
                ],
              ),
            );
            final recent = CardBox(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Latest errands',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  if (e.isEmpty)
                    const Text(
                      'No errands yet.',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  for (final x in e.take(6))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: CategoryBadge(x.category, size: 38),
                      title: Text(
                        '${x.number} · ${x.displayTitle}',
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(timeAgo(x.createdAt)),
                      trailing: StatusPill(x.status),
                      onTap: () => openErrand(context, x.id),
                    ),
                ],
              ),
            );
            return size == ScreenSize.desktop
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: queue),
                      const SizedBox(width: 16),
                      Expanded(flex: 2, child: recent),
                    ],
                  )
                : Column(children: [queue, recent]);
          },
        ),
      ],
    );
  }
}

class _QueueRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final int count;
  final VoidCallback onTap;
  const _QueueRow(this.icon, this.label, this.count, this.onTap);
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: Icon(
      icon,
      color: count > 0 ? AppColors.primary : AppColors.textMuted,
    ),
    title: Text(label),
    trailing: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: count > 0 ? AppColors.accent : AppColors.field,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        '$count',
        style: const TextStyle(fontWeight: FontWeight.w800),
      ),
    ),
    onTap: onTap,
  );
}

// ========================================================== user management

class UserManagementPage extends StatelessWidget {
  final AdminData data;
  const UserManagementPage({super.key, required this.data});

  Future<void> _suspend(BuildContext context, StudentModel s) async {
    final on = !s.suspended;
    final ok = await confirmDialog(
      context,
      title: on ? 'Suspend this account?' : 'Reactivate this account?',
      message: on
          ? 'Student ${s.studentId} will not be able to post or accept errands '
                'until reactivated.'
          : 'Student ${s.studentId} will regain access.',
      confirm: on ? 'Suspend' : 'Reactivate',
      danger: on,
    );
    if (!ok || !context.mounted) return;
    await _guard(
      context,
      () => FirestoreService.instance.setSuspended(s.uid, on),
      on ? 'Account suspended.' : 'Account reactivated.',
    );
  }

  void _trace(BuildContext context, StudentModel s) => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => StudentTraceScreen(uid: s.uid)),
  );

  Widget _actions(BuildContext context, StudentModel s) =>
      PopupMenuButton<String>(
        tooltip: 'Actions',
        onSelected: (v) {
          if (v == 'trace') _trace(context, s);
          if (v == 'suspend') _suspend(context, s);
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'trace',
            child: Text('View activity & data'),
          ),
          PopupMenuItem(
            value: 'suspend',
            child: Text(s.suspended ? 'Reactivate account' : 'Suspend account'),
          ),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final list = data.students.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    int count(StudentModel s) =>
        data.errands.where((e) => e.involves(s.uid)).length;
    // Same Student ID on more than one account (e.g. registered before
    // ID reservations existed). Admins should suspend or erase the extra.
    final idCounts = <String, int>{};
    for (final s in list) {
      idCounts[s.studentId] = (idCounts[s.studentId] ?? 0) + 1;
    }
    bool dup(StudentModel s) => (idCounts[s.studentId] ?? 0) > 1;
    return AdminPage(
      subtitle:
          'Names are shown only for students who allowed sharing. Tap a row to '
          'view activity.',
      children: [
        AdminTable<StudentModel>(
          items: list,
          searchHint: 'Search Student ID or name',
          search: (s, q) =>
              s.studentId.contains(q) ||
              (s.shareDetails && s.fullName.toLowerCase().contains(q)),
          filters: [
            ('All', (s) => true),
            ('Verified', (s) => s.isVerified),
            (
              'Pending',
              (s) => s.validationStatus == AppConstants.verifyPending,
            ),
            ('Suspended', (s) => s.suspended),
            ('Deletion requested', (s) => s.deletionRequested),
            ('Duplicate ID', dup),
          ],
          columns: const [
            'Student',
            'Student ID',
            'Course',
            'Verification',
            'Errands',
            'Points',
            'Status',
            '',
          ],
          onTap: (s) => _trace(context, s),
          cells: (s) => [
            DataCell(
              Row(
                children: [
                  InitialsAvatar(s.shareDetails ? s.fullName : '?', size: 32),
                  const SizedBox(width: 10),
                  _cellText(
                    s.shareDetails ? s.fullName : 'Name hidden',
                    bold: true,
                  ),
                ],
              ),
            ),
            DataCell(_cellText(s.studentId)),
            DataCell(_cellText(s.shareDetails ? s.courseLine : '—')),
            DataCell(VerifiedBadge(s.validationStatus)),
            DataCell(_cellText('${count(s)}')),
            DataCell(_cellText('${s.points}')),
            DataCell(
              s.suspended
                  ? const Pill('Suspended', AppColors.danger)
                  : dup(s)
                  ? const Pill('Duplicate ID', AppColors.danger)
                  : s.deletionRequested
                  ? const Pill('Deletion req.', AppColors.warning)
                  : const Pill('Active', AppColors.success),
            ),
            DataCell(_actions(context, s)),
          ],
          card: (context, s) => CardBox(
            onTap: () => _trace(context, s),
            child: Row(
              children: [
                InitialsAvatar(s.shareDetails ? s.fullName : '?', size: 44),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.shareDetails ? s.fullName : 'Name hidden',
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        'ID ${s.studentId} · ${count(s)} errands',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          VerifiedBadge(s.validationStatus),
                          if (s.suspended)
                            const Pill('Suspended', AppColors.danger),
                          if (s.deletionRequested)
                            const Pill('Deletion req.', AppColors.warning),
                          if (dup(s))
                            const Pill('Duplicate ID', AppColors.danger),
                        ],
                      ),
                    ],
                  ),
                ),
                _actions(context, s),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ======================================================= verification queue

class VerificationPage extends StatelessWidget {
  final AdminData data;
  const VerificationPage({super.key, required this.data});

  Future<void> _decide(
    BuildContext context,
    Map<String, dynamic> v,
    bool approve,
  ) async {
    final uid = v['uid'] as String;
    String note = '';
    if (approve) {
      final ok = await confirmDialog(
        context,
        title: 'Approve ${v['studentId']}?',
        message:
            'The student will be able to post and accept errands. The ID photo '
            'will be deleted.',
        confirm: 'Approve',
      );
      if (!ok) return;
    } else {
      final r = await promptText(
        context,
        title: 'Reject verification',
        hint: 'Reason shown to the student (e.g. photo unclear, expired ID)',
        confirm: 'Reject',
        danger: true,
      );
      if (r == null) return;
      note = r;
    }
    if (!context.mounted) return;
    await _guard(context, () async {
      await FirestoreService.instance.setVerification(uid, approve, note: note);
      await SocialService.instance.notify(
        toUid: uid,
        fromUid: AuthService.instance.currentUser!.uid,
        type: 'verification',
        title: approve ? 'You are verified!' : 'Verification rejected',
        body: approve
            ? 'You can now post and accept errands.'
            : 'Reason: $note. Please upload a new photo.',
      );
    }, approve ? 'Student verified.' : 'Verification rejected.');
  }

  @override
  Widget build(
    BuildContext context,
  ) => StreamBuilder<List<Map<String, dynamic>>>(
    stream: SocialService.instance.watchVerifications(),
    builder: (context, snap) {
      if (snap.hasError) return AdminPage(children: [ErrorState(snap.error!)]);
      if (!snap.hasData) return const Loading();
      final list = snap.data!;
      return AdminPage(
        subtitle:
            'Compare the photo with the submitted details. Photos are deleted '
            'automatically after you decide.',
        children: [
          if (list.isEmpty)
            const CardBox(
              child: EmptyState(
                icon: Icons.verified_user_outlined,
                title: 'No pending verifications',
                message: 'New student ID submissions will appear here.',
              ),
            ),
          ResponsiveGrid(
            minItemWidth: 360,
            maxColumns: 3,
            spacing: 16,
            children: [
              for (final v in list)
                CardBox(
                  margin: EdgeInsets.zero,
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      AspectRatio(
                        aspectRatio: 1.6,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(14),
                          child: GestureDetector(
                            onTap: () => showDialog<void>(
                              context: context,
                              builder: (_) => Dialog(
                                child: InteractiveViewer(
                                  child: Image.memory(
                                    base64Decode('${v['image']}'),
                                  ),
                                ),
                              ),
                            ),
                            child: Image.memory(
                              base64Decode('${v['image']}'),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const ColoredBox(
                                color: AppColors.field,
                                child: Center(child: Text('Image unreadable')),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      KeyValueRow('Name', '${v['fullName'] ?? ''}'),
                      KeyValueRow('Student ID', '${v['studentId'] ?? ''}'),
                      KeyValueRow(
                        'Course',
                        '${v['program'] ?? ''} ${v['yearLevel'] ?? ''}'.trim(),
                      ),
                      KeyValueRow(
                        'Submitted',
                        v['submittedAt'] == null
                            ? '—'
                            : fmtDateTime((v['submittedAt'] as num).toInt()),
                      ),
                      if (data.students[v['uid']]?.studentId != null &&
                          data.students[v['uid']]!.studentId != v['studentId'])
                        const Pill(
                          'ID mismatch with account',
                          AppColors.danger,
                        ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              style: OutlinedButton.styleFrom(
                                foregroundColor: AppColors.danger,
                              ),
                              onPressed: () => _decide(context, v, false),
                              child: const Text('Reject'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton(
                              onPressed: () => _decide(context, v, true),
                              child: const Text('Approve'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );
}

// ========================================================= errand management

class ErrandManagementPage extends StatelessWidget {
  final AdminData data;
  const ErrandManagementPage({super.key, required this.data});

  Future<void> _forceCancel(BuildContext context, ErrandModel e) async {
    final ok = await confirmDialog(
      context,
      title: 'Cancel ${e.number}?',
      message: 'The errand will be marked Cancelled for both parties.',
      confirm: 'Cancel errand',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    await _guard(
      context,
      () => FirestoreService.instance.resolveDispute(
        e.id,
        AppConstants.statusCancelled,
      ),
      'Errand cancelled.',
    );
  }

  Future<void> _delete(BuildContext context, ErrandModel e) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete ${e.number}?',
      message:
          'This permanently removes the errand, its PIN, receipt and '
          'transaction record.',
      confirm: 'Delete',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    await _guard(
      context,
      () => FirestoreService.instance.deleteErrand(e.id),
      'Errand deleted.',
    );
  }

  Widget _menu(BuildContext context, ErrandModel e) => PopupMenuButton<String>(
    tooltip: 'Actions',
    onSelected: (v) {
      if (v == 'view') openErrand(context, e.id);
      if (v == 'cancel') _forceCancel(context, e);
      if (v == 'delete') _delete(context, e);
    },
    itemBuilder: (_) => [
      const PopupMenuItem(value: 'view', child: Text('View details')),
      if (!AppConstants.finishedStatuses.contains(e.status))
        const PopupMenuItem(value: 'cancel', child: Text('Force cancel')),
      const PopupMenuItem(value: 'delete', child: Text('Delete record')),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final list = data.errands.where((e) => !e.archived).toList();
    return AdminPage(
      children: [
        AdminTable<ErrandModel>(
          items: list,
          searchHint: 'Search number, title, location or Student ID',
          search: (e, q) =>
              e.number.toLowerCase().contains(q) ||
              e.displayTitle.toLowerCase().contains(q) ||
              e.pickup.toLowerCase().contains(q) ||
              e.dropoff.toLowerCase().contains(q) ||
              data.sid(e.requesterId).contains(q) ||
              data.sid(e.runnerId).contains(q),
          filters: [
            ('All', (e) => true),
            ('Pending', (e) => e.status == AppConstants.statusPosted),
            ('Active', (e) => e.isRunning),
            ('Completed', (e) => e.isCompleted),
            ('Cancelled', (e) => e.status == AppConstants.statusCancelled),
            ('Disputed', (e) => e.status == AppConstants.statusDisputed),
          ],
          onTap: (e) => openErrand(context, e.id),
          columns: const [
            'Errand',
            'Category',
            'Requester',
            'Runner',
            'Limit',
            'Actual',
            'Reward',
            'Status',
            'Posted',
            '',
          ],
          cells: (e) => [
            DataCell(
              SizedBox(
                width: 220,
                child: _cellText('${e.number} · ${e.displayTitle}', bold: true),
              ),
            ),
            DataCell(_cellText(categoryShort(e.category))),
            DataCell(_cellText(data.sid(e.requesterId))),
            DataCell(
              _cellText(e.runnerId == null ? '—' : data.sid(e.runnerId)),
            ),
            DataCell(_cellText('₱${e.spendLimit}')),
            DataCell(
              _cellText(
                e.actualCost == null ? '—' : '₱${e.actualCost}',
                color: (e.actualCost ?? 0) > e.spendLimit
                    ? AppColors.danger
                    : null,
              ),
            ),
            DataCell(_cellText('₱${e.serviceFee}')),
            DataCell(StatusPill(e.status)),
            DataCell(_cellText(fmtDateTime(e.createdAt))),
            DataCell(_menu(context, e)),
          ],
          card: (context, e) => ErrandCard(
            errand: e,
            showStatus: true,
            onTap: () => openErrand(context, e.id),
          ),
        ),
        const SizedBox(height: 12),
        ExpansionTile(
          title: const Text(
            'Legacy editor (edit status / details, archive, delete)',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          children: [SizedBox(height: 600, child: AdminErrands(data: data))],
        ),
      ],
    );
  }
}

// ==================================================== transaction monitoring

class TransactionsPage extends StatelessWidget {
  final AdminData data;
  const TransactionsPage({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final list = data.tx.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final byId = {for (final e in data.errands) e.id: e};
    final total = list.fold<int>(0, (s, t) => s + t.itemCost + t.serviceFee);
    final pts = list.fold<int>(0, (s, t) => s + t.pointsToRunner);
    final overLimit = data.errands
        .where((e) => (e.actualCost ?? 0) > e.spendLimit)
        .length;

    return AdminPage(
      children: [
        ResponsiveGrid(
          minItemWidth: 240,
          spacing: 16,
          children: [
            DashStatCard(
              icon: Icons.receipt_long_rounded,
              value: '${list.length}',
              label: 'Transactions',
            ),
            DashStatCard(
              icon: Icons.payments_outlined,
              value: '₱$total',
              label: 'Total value settled',
              color: AppColors.success,
            ),
            DashStatCard(
              icon: Icons.stars_rounded,
              value: '$pts',
              label: 'Points transferred',
              color: AppColors.accentDark,
            ),
            DashStatCard(
              icon: Icons.warning_amber_rounded,
              value: '$overLimit',
              label: 'Over spending limit',
              color: overLimit > 0 ? AppColors.danger : AppColors.textMuted,
            ),
          ],
        ),
        const SizedBox(height: 20),
        AdminTable<TransactionModel>(
          items: list,
          searchHint: 'Search errand number or Student ID',
          search: (t, q) =>
              (byId[t.errandId]?.number.toLowerCase().contains(q) ?? false) ||
              data.sid(t.requesterId).contains(q) ||
              data.sid(t.runnerId).contains(q),
          filters: [
            ('All', (t) => true),
            ('Cash', (t) => t.pointsToRunner == 0),
            ('Points', (t) => t.pointsToRunner > 0),
          ],
          onTap: (t) => openErrand(context, t.errandId),
          columns: const [
            'Errand',
            'Requester',
            'Runner',
            'Item',
            'Reward',
            'Paid with',
            'Points',
            'Hours',
            'Date',
          ],
          cells: (t) => [
            DataCell(_cellText(byId[t.errandId]?.number ?? '—', bold: true)),
            DataCell(_cellText(data.sid(t.requesterId))),
            DataCell(_cellText(data.sid(t.runnerId))),
            DataCell(_cellText('₱${t.itemCost} (${t.itemPayMethod})')),
            DataCell(_cellText('₱${t.serviceFee} (${t.feePayMethod})')),
            DataCell(_cellText(t.pointsToRunner > 0 ? 'Points' : 'Cash')),
            DataCell(_cellText('${t.pointsToRunner}')),
            DataCell(_cellText(fmtHours(t.hoursEarned))),
            DataCell(_cellText(fmtDateTime(t.createdAt))),
          ],
          card: (context, t) => CardBox(
            onTap: () => openErrand(context, t.errandId),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${byId[t.errandId]?.number ?? 'Errand'} · ${fmtDate(t.createdAt)}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                KeyValueRow('Item', '₱${t.itemCost} · ${t.itemPayMethod}'),
                KeyValueRow('Reward', '₱${t.serviceFee} · ${t.feePayMethod}'),
                KeyValueRow('Hours', fmtHours(t.hoursEarned)),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

// ======================================================= reports & disputes

class ReportsPage extends StatelessWidget {
  final AdminData data;
  const ReportsPage({super.key, required this.data});

  Future<void> _resolve(
    BuildContext context,
    ReportModel r,
    String status,
  ) async {
    final note = await promptText(
      context,
      title: status == 'resolved' ? 'Resolve report' : 'Dismiss report',
      hint: 'Resolution notes (visible to the reporter)',
      confirm: status == 'resolved' ? 'Resolve' : 'Dismiss',
    );
    if (note == null || !context.mounted) return;
    await _guard(context, () async {
      await SocialService.instance.resolveReport(r.id, status, note);
      await SocialService.instance.notify(
        toUid: r.reporterId,
        fromUid: AuthService.instance.currentUser!.uid,
        type: 'system',
        title: 'Your report was reviewed',
        body: note,
        errandId: r.errandId,
      );
    }, 'Report updated.');
  }

  Future<void> _settleDispute(
    BuildContext context,
    ErrandModel e,
    String status,
  ) async {
    final ok = await confirmDialog(
      context,
      title: 'Settle dispute for ${e.number}?',
      message: status == AppConstants.statusHandedOff
          ? 'Mark the errand as completed. The requester will be asked to pay.'
          : 'Cancel the errand. No payment will be collected.',
      confirm: 'Confirm',
    );
    if (!ok || !context.mounted) return;
    await _guard(
      context,
      () => FirestoreService.instance.resolveDispute(e.id, status),
      'Dispute settled.',
    );
  }

  Future<void> _suspend(BuildContext context, String uid) async {
    final s = data.students[uid];
    if (s == null) return;
    final ok = await confirmDialog(
      context,
      title: 'Suspend ${s.studentId}?',
      message: 'They will not be able to post or accept errands.',
      confirm: 'Suspend',
      danger: true,
    );
    if (!ok || !context.mounted) return;
    await _guard(
      context,
      () => FirestoreService.instance.setSuspended(uid, true),
      'Account suspended.',
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<ReportModel>>(
    stream: SocialService.instance.watchAllReports(),
    builder: (context, snap) {
      if (snap.hasError) return AdminPage(children: [ErrorState(snap.error!)]);
      if (!snap.hasData) return const Loading();
      final byId = {for (final e in data.errands) e.id: e};
      return AdminPage(
        subtitle:
            'Review evidence (receipt, timeline, chat) from the errand details '
            'before resolving.',
        children: [
          AdminTable<ReportModel>(
            items: snap.data!,
            pageSize: 8,
            searchHint: 'Search reason or Student ID',
            search: (r, q) =>
                r.reason.toLowerCase().contains(q) ||
                r.details.toLowerCase().contains(q) ||
                data.sid(r.reporterId).contains(q) ||
                data.sid(r.reportedId).contains(q),
            filters: [
              ('Open', (r) => r.isOpen),
              ('Disputes', (r) => r.type == 'dispute'),
              ('Resolved', (r) => !r.isOpen),
              ('All', (r) => true),
            ],
            columns: const [
              'Type',
              'Reason',
              'Reporter',
              'Reported',
              'Errand',
              'Status',
              'Filed',
            ],
            onTap: (r) => _showReport(context, r, byId[r.errandId]),
            cells: (r) => [
              DataCell(
                Pill(
                  r.type == 'dispute' ? 'Dispute' : 'Report',
                  r.type == 'dispute' ? AppColors.danger : AppColors.warning,
                ),
              ),
              DataCell(
                SizedBox(width: 200, child: _cellText(r.reason, bold: true)),
              ),
              DataCell(_cellText(data.sid(r.reporterId))),
              DataCell(_cellText(data.sid(r.reportedId))),
              DataCell(_cellText(byId[r.errandId]?.number ?? '—')),
              DataCell(
                Pill(
                  r.status,
                  r.isOpen ? AppColors.warning : AppColors.success,
                ),
              ),
              DataCell(_cellText(fmtDateTime(r.createdAt))),
            ],
            card: (context, r) => CardBox(
              onTap: () => _showReport(context, r, byId[r.errandId]),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Pill(
                        r.type == 'dispute' ? 'Dispute' : 'Report',
                        AppColors.danger,
                      ),
                      const SizedBox(width: 8),
                      Pill(
                        r.status,
                        r.isOpen ? AppColors.warning : AppColors.success,
                      ),
                      const Spacer(),
                      Text(
                        timeAgo(r.createdAt),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    r.reason,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  Text(
                    r.details,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );

  void _showReport(BuildContext context, ReportModel r, ErrandModel? e) {
    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(
          r.type == 'dispute' ? 'Dispute' : 'Report',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KeyValueRow('Reason', r.reason),
                KeyValueRow('Reporter', data.label(r.reporterId)),
                KeyValueRow('Reported', data.label(r.reportedId)),
                KeyValueRow('Filed', fmtDateTime(r.createdAt)),
                KeyValueRow('Status', r.status),
                const Divider(),
                Text(r.details),
                if (r.resolution.isNotEmpty) ...[
                  const Divider(),
                  Text(
                    'Resolution: ${r.resolution}',
                    style: const TextStyle(color: AppColors.success),
                  ),
                ],
                if (e != null) ...[
                  const Divider(),
                  ErrandCard(
                    errand: e,
                    showStatus: true,
                    onTap: () {
                      Navigator.pop(c);
                      openErrand(context, e.id);
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (e != null && e.status == AppConstants.statusDisputed) ...[
            TextButton(
              onPressed: () {
                Navigator.pop(c);
                _settleDispute(context, e, AppConstants.statusCancelled);
              },
              child: const Text('Cancel errand'),
            ),
            TextButton(
              onPressed: () {
                Navigator.pop(c);
                _settleDispute(context, e, AppConstants.statusHandedOff);
              },
              child: const Text('Mark completed'),
            ),
          ],
          if (r.reportedId.isNotEmpty &&
              !(data.students[r.reportedId]?.suspended ?? true))
            TextButton(
              style: TextButton.styleFrom(foregroundColor: AppColors.danger),
              onPressed: () {
                Navigator.pop(c);
                _suspend(context, r.reportedId);
              },
              child: const Text('Suspend reported'),
            ),
          if (r.isOpen) ...[
            TextButton(
              onPressed: () {
                Navigator.pop(c);
                _resolve(context, r, 'dismissed');
              },
              child: const Text('Dismiss'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(c);
                _resolve(context, r, 'resolved');
              },
              child: const Text('Resolve'),
            ),
          ] else
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Close'),
            ),
        ],
      ),
    );
  }
}

// ========================================================= ratings & feedback

class RatingsPage extends StatelessWidget {
  final AdminData data;
  const RatingsPage({super.key, required this.data});

  @override
  Widget build(BuildContext context) => StreamBuilder<List<RatingModel>>(
    stream: SocialService.instance.watchAllRatings(),
    builder: (context, snap) {
      if (snap.hasError) return AdminPage(children: [ErrorState(snap.error!)]);
      if (!snap.hasData) return const Loading();
      final list = snap.data!;
      final sum = RatingSummary.of(list);
      final low = list.where((r) => r.stars <= 2).length;
      // Users with 2+ ratings averaging below 3 are flagged.
      final byUser = <String, List<RatingModel>>{};
      for (final r in list) {
        byUser.putIfAbsent(r.rateeId, () => []).add(r);
      }
      final flagged = byUser.entries
          .where(
            (e) => e.value.length >= 2 && RatingSummary.of(e.value).average < 3,
          )
          .toList();
      final byErrand = {for (final e in data.errands) e.id: e};

      return AdminPage(
        children: [
          ResponsiveGrid(
            minItemWidth: 240,
            spacing: 16,
            children: [
              DashStatCard(
                icon: Icons.star_rounded,
                value: sum.label,
                label: 'Average rating (${sum.count})',
                color: AppColors.accentDark,
              ),
              DashStatCard(
                icon: Icons.thumb_down_alt_outlined,
                value: '$low',
                label: 'Low ratings (1–2★)',
                color: AppColors.danger,
              ),
              DashStatCard(
                icon: Icons.person_search_rounded,
                value: '${flagged.length}',
                label: 'Flagged users (avg < 3)',
                color: AppColors.warning,
              ),
            ],
          ),
          if (flagged.isNotEmpty) ...[
            const SizedBox(height: 20),
            const SectionLabel('Flagged users'),
            for (final f in flagged)
              CardBox(
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => StudentTraceScreen(uid: f.key),
                  ),
                ),
                child: Row(
                  children: [
                    const IconBadge(
                      Icons.flag_rounded,
                      color: AppColors.danger,
                    ),
                    const SizedBox(width: 12),
                    Expanded(child: Text(data.label(f.key))),
                    StarRow(RatingSummary.of(f.value).average),
                    const SizedBox(width: 8),
                    Text('(${f.value.length})'),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 20),
          AdminTable<RatingModel>(
            items: list,
            searchHint: 'Search feedback or Student ID',
            search: (r, q) =>
                r.feedback.toLowerCase().contains(q) ||
                data.sid(r.rateeId).contains(q),
            filters: [
              ('All', (r) => true),
              ('Low (1–2★)', (r) => r.stars <= 2),
              ('Runners', (r) => r.role == 'runner'),
              ('Requesters', (r) => r.role == 'requester'),
            ],
            onTap: (r) => openErrand(context, r.errandId),
            columns: const [
              'Stars',
              'Rated user',
              'Role',
              'Feedback',
              'Errand',
              'Date',
            ],
            cells: (r) => [
              DataCell(StarRow(r.stars.toDouble(), size: 14)),
              DataCell(_cellText(data.sid(r.rateeId))),
              DataCell(_cellText(r.role)),
              DataCell(
                SizedBox(
                  width: 280,
                  child: _cellText(r.feedback.isEmpty ? '—' : r.feedback),
                ),
              ),
              DataCell(_cellText(byErrand[r.errandId]?.number ?? '—')),
              DataCell(_cellText(fmtDate(r.createdAt))),
            ],
            card: (context, r) => CardBox(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      StarRow(r.stars.toDouble()),
                      const Spacer(),
                      Text(
                        '${data.sid(r.rateeId)} · ${r.role}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  if (r.feedback.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(r.feedback),
                  ],
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

// ================================================================= analytics

class AnalyticsPage extends StatelessWidget {
  final AdminData data;
  const AnalyticsPage({super.key, required this.data});

  String _csv() {
    final b = StringBuffer(
      'number,category,status,requester_id,runner_id,item_cost,spend_limit,'
      'actual_cost,reward,created_at\n',
    );
    for (final e in data.errands.where((e) => !e.archived)) {
      b.writeln(
        [
          e.number,
          categoryShort(e.category),
          e.status,
          data.sid(e.requesterId),
          e.runnerId == null ? '' : data.sid(e.runnerId),
          e.itemCost,
          e.spendLimit,
          e.actualCost ?? '',
          e.serviceFee,
          DateTime.fromMillisecondsSinceEpoch(e.createdAt).toIso8601String(),
        ].join(','),
      );
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final e = data.errands.where((x) => !x.archived).toList();
    final byCat = <String, int>{};
    for (final x in e) {
      byCat[categoryShort(x.category)] =
          (byCat[categoryShort(x.category)] ?? 0) + 1;
    }
    final byStatus = <String, int>{};
    for (final x in e) {
      byStatus[statusLabel(x.status)] =
          (byStatus[statusLabel(x.status)] ?? 0) + 1;
    }
    final now = DateTime.now();
    final days = List.generate(7, (i) {
      final d = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(Duration(days: 6 - i));
      final n = e.where((x) {
        final c = DateTime.fromMillisecondsSinceEpoch(x.createdAt);
        return c.year == d.year && c.month == d.month && c.day == d.day;
      }).length;
      return ('${d.month}/${d.day}', n);
    });
    final runners = <String, int>{};
    for (final x in e.where((x) => x.isCompleted && x.runnerId != null)) {
      runners[x.runnerId!] = (runners[x.runnerId!] ?? 0) + 1;
    }
    final top = runners.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final completion = e.isEmpty
        ? 0
        : (e.where((x) => x.isCompleted).length * 100 / e.length).round();
    final hours = data.tx.values.fold<double>(0, (s, t) => s + t.hoursEarned);

    return AdminPage(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _csv()));
              if (context.mounted) {
                showMsg(
                  context,
                  'Errand report copied as CSV. Paste it into a spreadsheet.',
                );
              }
            },
            icon: const Icon(Icons.table_view_rounded, size: 18),
            label: const Text('Copy errand report (CSV)'),
          ),
        ),
        const SizedBox(height: 16),
        ResponsiveGrid(
          minItemWidth: 240,
          spacing: 16,
          children: [
            DashStatCard(
              icon: Icons.assignment_rounded,
              value: '${e.length}',
              label: 'Total errands',
            ),
            DashStatCard(
              icon: Icons.percent_rounded,
              value: '$completion%',
              label: 'Completion rate',
              color: AppColors.success,
            ),
            DashStatCard(
              icon: Icons.workspace_premium_outlined,
              value: fmtHours(hours),
              label: 'Recognition hours issued',
              color: AppColors.purple,
            ),
            DashStatCard(
              icon: Icons.groups_rounded,
              value: '${runners.length}',
              label: 'Active runners',
              color: AppColors.info,
            ),
          ],
        ),
        const SizedBox(height: 20),
        ResponsiveGrid(
          minItemWidth: 380,
          maxColumns: 3,
          spacing: 16,
          children: [
            _BarCard(title: 'Errands per day (last 7 days)', rows: days),
            _BarCard(
              title: 'By category',
              rows: byCat.entries.map((x) => (x.key, x.value)).toList(),
            ),
            _BarCard(
              title: 'By status',
              rows: byStatus.entries.map((x) => (x.key, x.value)).toList(),
            ),
            _BarCard(
              title: 'Top runners (completed errands)',
              rows: top.take(6).map((x) => (data.sid(x.key), x.value)).toList(),
            ),
          ],
        ),
      ],
    );
  }
}

class _BarCard extends StatelessWidget {
  final String title;
  final List<(String, int)> rows;
  const _BarCard({required this.title, required this.rows});
  @override
  Widget build(BuildContext context) {
    final max = rows.fold<int>(0, (m, r) => r.$2 > m ? r.$2 : m);
    return CardBox(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 14),
          if (rows.isEmpty)
            const Text(
              'No data yet.',
              style: TextStyle(color: AppColors.textMuted),
            ),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  SizedBox(
                    width: 110,
                    child: Text(
                      r.$1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: max == 0 ? 0 : r.$2 / max,
                        minHeight: 14,
                        color: AppColors.primaryMid,
                        backgroundColor: AppColors.field,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 36,
                    child: Text(
                      '${r.$2}',
                      textAlign: TextAlign.right,
                      style: const TextStyle(fontWeight: FontWeight.w800),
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

// =========================================================== system settings

class SystemSettingsPage extends StatelessWidget {
  final AdminData data;
  const SystemSettingsPage({super.key, required this.data});
  @override
  Widget build(BuildContext context) => AdminPage(
    children: [
      FutureBuilder<Map<String, dynamic>?>(
        future: AuthService.instance.adminProfile(),
        builder: (context, snap) {
          final p = snap.data ?? const {};
          return CardBox(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Administrator',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 8),
                KeyValueRow('Name', '${p['fullName'] ?? '—'}'),
                KeyValueRow('Office', '${p['office'] ?? '—'}'),
                KeyValueRow(
                  'Email',
                  AuthService.instance.currentUser?.email ?? '—',
                ),
              ],
            ),
          );
        },
      ),
      const CardBox(
        padding: EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Platform rules (enforced in firestore.rules)',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            SizedBox(height: 8),
            KeyValueRow('Hand-off code validity', '10 minutes, single use'),
            KeyValueRow('Minimum / maximum reward', '₱10 / ₱500'),
            KeyValueRow('Points per recognition hour', '100'),
            KeyValueRow('Starting points', '500'),
            KeyValueRow('Only verified students may', 'post & accept'),
          ],
        ),
      ),
      const SectionLabel('Data management'),
      SizedBox(height: 720, child: AdminDatabase(data: data)),
    ],
  );
}
