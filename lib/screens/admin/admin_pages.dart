import 'dart:convert';

import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/social_models.dart';
import '../../models/student_model.dart';
import '../../models/transaction_model.dart';
import '../../services/auth_service.dart';
import '../../services/errand_report.dart';
import '../../services/firestore_service.dart';
import '../../services/report_saver.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/responsive.dart';
import '../../utils/ui.dart';
import '../../widgets/admin_table.dart';
import '../../widgets/common.dart';
import '../../widgets/errand_widgets.dart';
import '../errands/errand_actions.dart';
import '../student/settings_screens.dart' show ChangePasswordScreen;
import 'admin_tabs.dart';
import 'moderation_actions.dart';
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
  final int pendingErrands;
  final ValueChanged<int> onNavigate;
  const AdminDashboardPage({
    super.key,
    required this.data,
    required this.pendingVerifications,
    required this.openReports,
    this.pendingErrands = 0,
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
    final cancelReviews = e
        .where((x) => x.isEscalated || x.settlementPending)
        .length;

    return AdminPage(
      subtitle:
          'Signed in as ${AuthService.instance.currentUser?.email ?? 'admin'}',
      children: [
        ResponsiveGrid(
          minItemWidth: 240,
          spacing: 16,
          children: [
            DashStatCard(
              icon: Icons.fact_check_outlined,
              value: '$pendingErrands',
              label: 'Errand requests to approve',
              color: AppColors.accentDark,
              hint: pendingErrands > 0 ? 'Review now' : null,
              onTap: () => onNavigate(3),
            ),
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
                    Icons.fact_check_outlined,
                    'Errand requests to approve',
                    pendingErrands,
                    () => onNavigate(3),
                  ),
                  _QueueRow(
                    Icons.badge_outlined,
                    'Student IDs to verify',
                    pendingVerifications,
                    () => onNavigate(2),
                  ),
                  _QueueRow(
                    Icons.support_agent_rounded,
                    'Cancellations & expenses to settle',
                    cancelReviews,
                    () => onNavigate(3),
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

  Future<void> _suspend(BuildContext context, StudentModel s) => s.suspended
      ? reactivateFlow(context, data, s.uid)
      : suspendFlow(context, data, s.uid);

  /// For an older Student ID-only account whose owner forgot the password:
  /// after checking their school ID in person, add their email to the same
  /// account; they then reset the password with "Forgot password?".
  Future<void> _linkEmail(BuildContext context, StudentModel s) async {
    final email = await promptText(
      context,
      title: 'Add login email for ${s.fullName}',
      hint: 'student@email.com',
      message:
          'Only for older accounts registered with a Student ID '
          '(${s.studentId}). Check the student’s school ID in person first. '
          'The account, its errands and points stay the same; the student '
          'then uses "Forgot password?" with this email.',
      confirm: 'Add email',
    );
    if (email == null || !context.mounted) return;
    if (emailField(email) != null) {
      showMsg(context, 'Enter a valid email address.');
      return;
    }
    try {
      await AuthService.instance.adminLinkEmail(
        studentUid: s.uid,
        email: email,
      );
      if (context.mounted) {
        showMsg(
          context,
          'Email added. Ask ${s.firstName} to tap "Forgot password?" and '
          'enter $email.',
        );
      }
    } catch (e) {
      if (context.mounted) showMsg(context, errText(e));
    }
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
          if (v == 'email') _linkEmail(context, s);
        },
        itemBuilder: (_) => [
          const PopupMenuItem(
            value: 'trace',
            child: Text('View activity & data'),
          ),
          const PopupMenuItem(
            value: 'email',
            child: Text('Add login email (older account)'),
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
                              // Thumbnail in a list of requests; tapping
                              // opens the full-size photo.
                              cacheWidth: 800,
                              gaplessPlayback: true,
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

  Widget _menu(BuildContext context, ErrandModel e) {
    final hidden = AppConstants.hiddenStatuses.contains(e.status);
    return PopupMenuButton<String>(
      tooltip: 'Actions',
      onSelected: (v) {
        if (v == 'view') openErrand(context, e.id);
        if (v == 'approve') approveErrandFlow(context, e);
        if (v == 'reject') declineErrandFlow(context, e);
        if (v == 'remove') removeErrandFlow(context, e);
        if (v == 'cancel') _forceCancel(context, e);
        if (v == 'delete') _delete(context, e);
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'view', child: Text('View details')),
        if (e.isPendingReview) ...[
          const PopupMenuItem(value: 'approve', child: Text('Approve')),
          const PopupMenuItem(value: 'reject', child: Text('Reject')),
        ],
        if (FirestoreService.removableStatuses.contains(e.status))
          const PopupMenuItem(value: 'remove', child: Text('Remove errand')),
        if (!hidden && !AppConstants.finishedStatuses.contains(e.status))
          const PopupMenuItem(value: 'cancel', child: Text('Force cancel')),
        const PopupMenuItem(value: 'delete', child: Text('Delete record')),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = data.errands.where((e) => !e.archived).toList();
    final pending = data.pendingReview;
    final reported = data.openErrandReports;
    return AdminPage(
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Pending errand requests',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            Pill(
              '${pending.length} waiting',
              pending.isEmpty ? AppColors.success : AppColors.accentDark,
            ),
          ],
        ),
        const SizedBox(height: 4),
        const Text(
          'Runners only see an errand after it is approved here. Oldest '
          'requests are listed first.',
          style: TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
        const SizedBox(height: 14),
        if (pending.isEmpty)
          const CardBox(
            child: EmptyState(
              icon: Icons.task_alt_rounded,
              title: 'All caught up',
              message: 'New errand requests will appear here for approval.',
            ),
          )
        else
          ResponsiveGrid(
            minItemWidth: 380,
            maxColumns: 3,
            runSpacing: 0,
            children: [
              for (final e in pending)
                PendingErrandCard(
                  errand: e,
                  data: data,
                  onOpen: () => openErrand(context, e.id),
                ),
            ],
          ),
        const SizedBox(height: 20),
        _CancelQueue(data: data),
        const SizedBox(height: 20),
        const SectionLabel('All errands'),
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
            ('Pending', (e) => e.isPendingReview),
            ('Open', (e) => e.isOpen),
            ('Expired', (e) => e.isExpired),
            ('Rejected', (e) => e.status == AppConstants.statusDeclined),
            ('Reported', (e) => reported.containsKey(e.id)),
            ('Removed', (e) => e.status == AppConstants.statusRemoved),
            ('Active', (e) => e.isRunning),
            ('Completed', (e) => e.isCompleted),
            ('Cancelled', (e) => e.status == AppConstants.statusCancelled),
            ('Disputed', (e) => e.status == AppConstants.statusDisputed),
            ('Overdue', (e) => e.isOverdue),
            ('Cancel requests', (e) => e.hasCancelRequest),
            ('USG/OSA review', (e) => e.isEscalated),
            ('Expense to settle', (e) => e.settlementPending),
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
                child: Row(
                  children: [
                    if (reported.containsKey(e.id)) ...[
                      Tooltip(
                        message: '${reported[e.id]!.length} open report(s)',
                        child: const Icon(
                          Icons.flag_rounded,
                          size: 16,
                          color: AppColors.danger,
                        ),
                      ),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: _cellText(
                        '${e.number} · ${e.displayTitle}',
                        bold: true,
                      ),
                    ),
                  ],
                ),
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

/// Running errands that need attention: cancellations sent to USG/OSA
/// first (oldest first), then requests still waiting for an answer, then
/// overdue errands without a request. Tap one to review and decide.
class _CancelQueue extends StatelessWidget {
  final AdminData data;
  const _CancelQueue({required this.data});

  @override
  Widget build(BuildContext context) {
    final live = data.errands.where((e) => !e.archived && e.isRunning);
    int by(int? t) => t ?? 0;
    final review = live.where((e) => e.isEscalated).toList()
      ..sort(
        (a, b) => by(a.cancelEscalatedAt).compareTo(by(b.cancelEscalatedAt)),
      );
    final asked =
        live.where((e) => e.hasCancelRequest && !e.isEscalated).toList()..sort(
          (a, b) => by(a.cancelRequestedAt).compareTo(by(b.cancelRequestedAt)),
        );
    final late = live.where((e) => e.isOverdue && !e.hasCancelRequest).toList()
      ..sort((a, b) => a.deadline.compareTo(b.deadline));
    final money =
        data.errands.where((e) => !e.archived && e.settlementPending).toList()
          ..sort(
            (a, b) =>
                by(a.settlementRequestedAt)
                    .compareTo(by(b.settlementRequestedAt)),
          );

    Widget row(ErrandModel e, String note, Color color) => CardBox(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: ListTile(
        leading: CategoryBadge(e.category, size: 38),
        title: Text(
          '${e.number} · ${e.displayTitle}',
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '$note · runner ${data.sid(e.runnerId)}'
          '${e.actualCost == null ? '' : ' · spent ₱${e.actualCost}'}',
        ),
        trailing: Icon(Icons.chevron_right_rounded, color: color),
        onTap: () => openErrand(context, e.id),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Overdue errands & cancellations',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            Pill(
              '${review.length + money.length} to settle',
              review.isEmpty && money.isEmpty
                  ? AppColors.success
                  : AppColors.danger,
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'A cancellation request comes here when the other student does not '
          'answer within ${AppConstants.cancelResponseMinutes} minutes: '
          'cancel, continue or mark it completed. Errands cancelled after '
          'money was spent come here too: check the cost and receipt and '
          'record how the expense is settled.',
          style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
        const SizedBox(height: 12),
        if (review.isEmpty && asked.isEmpty && late.isEmpty && money.isEmpty)
          const CardBox(
            child: EmptyState(
              icon: Icons.task_alt_rounded,
              title: 'Nothing stuck',
              message: 'No overdue errands or cancellation requests.',
            ),
          ),
        for (final e in review)
          row(
            e,
            'Sent to you ${timeAgo(e.cancelEscalatedAt!)} · '
            '${e.cancelEscalation == 'agreed_after_purchase' ? 'both agreed, money spent' : 'no answer'}',
            AppColors.danger,
          ),
        for (final e in money)
          row(
            e,
            'Cancelled · expense to settle since '
            '${timeAgo(e.settlementRequestedAt ?? e.cancelledAt ?? e.createdAt)}',
            AppColors.danger,
          ),
        for (final e in asked)
          row(
            e,
            'Cancel request · answer due ${fmtDateTime(e.cancelReplyBy ?? e.deadline)}',
            AppColors.warning,
          ),
        for (final e in late)
          row(e, 'Overdue since ${fmtDateTime(e.deadline)}', AppColors.warning),
      ],
    );
  }
}

/// Downloads every errand record as a real .csv file ([ErrandReport]).
/// Shows progress, ignores taps while working, and logs each export.
class DownloadCsvButton extends StatefulWidget {
  final AdminData data;
  const DownloadCsvButton({super.key, required this.data});

  @override
  State<DownloadCsvButton> createState() => _DownloadCsvButtonState();
}

class _DownloadCsvButtonState extends State<DownloadCsvButton> {
  bool _busy = false;

  Future<void> _download() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final d = widget.data;
      if (d.errands.isEmpty) {
        showMsg(context, 'There are no errands to export yet.');
        return;
      }
      final report = ErrandReport(
        errands: d.errands,
        students: d.students,
        tx: d.tx,
      );
      final name = ErrandReport.fileName(DateTime.now());
      final where = await ReportSaver.saveCsv(name, report.toBytes());
      if (where == SavedTo.cancelled) {
        if (mounted) showMsg(context, 'Download cancelled.');
        return;
      }
      await FirestoreService.instance.logReportExport(
        adminId: d.adminUid,
        rows: d.errands.length,
      );
      if (!mounted) return;
      final n = d.errands.length;
      showMsg(
        context,
        '$n errand${n == 1 ? '' : 's'} exported as $name.csv'
        '${switch (where) {
          SavedTo.downloads => ' to your Downloads folder.',
          SavedTo.browser => '. Check your browser downloads.',
          _ => '.',
        }}',
      );
    } catch (e) {
      if (mounted) {
        showMsg(context, 'Could not create the report. ${errText(e)}');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: _busy ? null : _download,
    icon: _busy
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: Colors.white,
            ),
          )
        : const Icon(Icons.download_rounded, size: 18),
    label: Text(_busy ? 'Preparing CSV…' : 'Download CSV'),
  );
}

// ======================================================= reports & disputes

class ReportsPage extends StatelessWidget {
  final AdminData data;
  const ReportsPage({super.key, required this.data});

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

  static String _typeLabel(ReportModel r) => switch (r.type) {
    'dispute' => 'Dispute',
    'errand' => 'Errand report',
    'security' => 'Security concern',
    _ => 'User report',
  };

  static Color _typeColor(ReportModel r) => switch (r.type) {
    'dispute' => AppColors.danger,
    'security' => AppColors.purple,
    'errand' => AppColors.accentDark,
    _ => AppColors.warning,
  };

  static String _statusLabel(String s) => switch (s) {
    AppConstants.reportUnderReview => 'Under review',
    AppConstants.reportResolved => 'Resolved',
    AppConstants.reportDismissed => 'Dismissed',
    _ => 'Open',
  };

  static Color _statusColor(String s) => switch (s) {
    AppConstants.reportUnderReview => AppColors.info,
    AppConstants.reportResolved => AppColors.success,
    AppConstants.reportDismissed => AppColors.textMuted,
    _ => AppColors.warning,
  };

  String _who(String? uid) {
    final s = data.students[uid];
    return s == null ? 'Unknown' : '${s.fullName} (${s.studentId})';
  }

  @override
  Widget build(BuildContext context) {
    final byId = {for (final e in data.errands) e.id: e};
    final reports = [...data.reports]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return AdminPage(
      subtitle:
          'Reports never suspend anyone automatically. Review the errand '
          '(receipt, timeline, chat) before taking action. Every decision is '
          'recorded in the audit log.',
      children: [
        AdminTable<ReportModel>(
          items: reports,
          pageSize: 8,
          searchHint: 'Search reason or Student ID',
          search: (r, q) =>
              r.reason.toLowerCase().contains(q) ||
              r.details.toLowerCase().contains(q) ||
              data.sid(r.reporterId).contains(q) ||
              data.sid(r.reportedId).contains(q) ||
              (byId[r.errandId]?.number.toLowerCase().contains(q) ?? false),
          filters: [
            ('Needs action', (r) => r.needsAction),
            ('Errand reports', (r) => r.isErrandReport),
            ('Security', (r) => r.type == AppConstants.reportTypeSecurity),
            ('Under review', (r) => r.isUnderReview),
            ('Disputes', (r) => r.type == 'dispute'),
            ('Closed', (r) => !r.needsAction),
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
            DataCell(Pill(_typeLabel(r), _typeColor(r))),
            DataCell(
              SizedBox(width: 200, child: _cellText(r.reason, bold: true)),
            ),
            DataCell(_cellText(data.sid(r.reporterId))),
            DataCell(_cellText(data.sid(r.reportedId))),
            DataCell(_cellText(byId[r.errandId]?.number ?? '—')),
            DataCell(Pill(_statusLabel(r.status), _statusColor(r.status))),
            DataCell(_cellText(fmtDateTime(r.createdAt))),
          ],
          card: (context, r) => CardBox(
            onTap: () => _showReport(context, r, byId[r.errandId]),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Pill(_typeLabel(r), _typeColor(r)),
                    Pill(_statusLabel(r.status), _statusColor(r.status)),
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
                  '${byId[r.errandId]?.number ?? ''}${byId[r.errandId] == null ? '' : ' · '}${r.reason}',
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
  }

  void _showReport(BuildContext context, ReportModel r, ErrandModel? e) {
    final requester = e?.requesterId ?? r.reportedId;
    final runner = e?.runnerId;
    bool canSuspend(String? uid) =>
        uid != null &&
        uid.isNotEmpty &&
        !(data.students[uid]?.suspended ?? true);

    // Each action closes this dialog first, then runs its own confirmation.
    Widget action(
      BuildContext c,
      String label,
      IconData icon,
      VoidCallback run, {
      bool danger = false,
    }) => OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: danger ? AppColors.danger : AppColors.primary,
        side: BorderSide(
          color: danger ? AppColors.danger : AppColors.border,
        ),
      ),
      onPressed: () {
        Navigator.pop(c);
        run();
      },
      icon: Icon(icon, size: 18),
      label: Text(label),
    );

    showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        title: Row(
          children: [
            Expanded(
              child: Text(
                _typeLabel(r),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            Pill(_statusLabel(r.status), _statusColor(r.status)),
          ],
        ),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                KeyValueRow('Reason', r.reason, bold: true),
                KeyValueRow('Reporter', _who(r.reporterId)),
                KeyValueRow(
                  r.isErrandReport ? 'Requester' : 'Reported',
                  _who(r.reportedId),
                ),
                if (runner != null) KeyValueRow('Runner', _who(runner)),
                KeyValueRow('Filed', fmtDateTime(r.createdAt)),
                if (r.reviewedBy != null)
                  KeyValueRow(
                    'Handled by',
                    r.reviewedBy == AuthService.instance.currentUser?.uid
                        ? 'You'
                        : 'Another administrator',
                  ),
                const Divider(),
                Text(
                  r.details.isEmpty ? 'No additional details.' : r.details,
                  style: const TextStyle(height: 1.4),
                ),
                if (r.resolution.isNotEmpty) ...[
                  const Divider(),
                  Text(
                    'Outcome: ${r.resolution}',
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
                ] else if (r.errandId != null)
                  InfoBox.text('The reported errand was deleted.'),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (r.isOpen)
                      action(
                        c,
                        'Mark under review',
                        Icons.manage_search_rounded,
                        () => markUnderReviewFlow(context, r),
                      ),
                    if (e != null &&
                        FirestoreService.removableStatuses.contains(e.status))
                      action(
                        c,
                        'Remove errand',
                        Icons.delete_outline_rounded,
                        () => removeErrandFlow(context, e, report: r),
                        danger: true,
                      ),
                    if (canSuspend(requester))
                      action(
                        c,
                        e != null ? 'Suspend requester' : 'Suspend reported user',
                        Icons.block_rounded,
                        () => suspendFlow(
                          context,
                          data,
                          requester,
                          role: e != null ? 'requester' : 'student',
                          report: r,
                        ),
                        danger: true,
                      ),
                    if (canSuspend(runner) && runner != r.reporterId)
                      action(
                        c,
                        'Suspend runner',
                        Icons.block_rounded,
                        () => suspendFlow(
                          context,
                          data,
                          runner!,
                          role: 'runner',
                          report: r,
                        ),
                        danger: true,
                      ),
                    if (e != null && e.status == AppConstants.statusDisputed) ...[
                      action(
                        c,
                        'Cancel errand',
                        Icons.cancel_outlined,
                        () => _settleDispute(
                          context,
                          e,
                          AppConstants.statusCancelled,
                        ),
                      ),
                      action(
                        c,
                        'Mark completed',
                        Icons.task_alt_rounded,
                        () => _settleDispute(
                          context,
                          e,
                          AppConstants.statusHandedOff,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Close'),
          ),
          if (r.needsAction) ...[
            TextButton(
              onPressed: () {
                Navigator.pop(c);
                dismissReportFlow(context, r);
              },
              child: const Text('Dismiss'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(c);
                resolveReportFlow(context, r);
              },
              child: const Text('Resolve'),
            ),
          ],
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
          child: DownloadCsvButton(data: data),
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

  Future<void> _revoke(BuildContext context, Map<String, dynamic> a) async {
    final reason = await promptText(
      context,
      title: 'Revoke admin access?',
      message:
          '${a['fullName'] ?? a['email'] ?? 'This administrator'} will lose '
          'access to the admin console immediately. Their login remains but '
          'opens no admin screens.',
      hint: 'Reason (e.g. term ended, left the office)',
      confirm: 'Revoke access',
      danger: true,
    );
    if (reason == null || !context.mounted) return;
    await _guard(
      context,
      () => FirestoreService.instance.revokeAdmin(
        '${a['uid']}',
        adminId: data.adminUid,
        reason: reason,
      ),
      'Admin access revoked.',
    );
  }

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
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ChangePasswordScreen(role: 'admin'),
                    ),
                  ),
                  icon: const Icon(Icons.lock_outline_rounded),
                  label: const Text('Change password'),
                ),
              ],
            ),
          );
        },
      ),
      StreamBuilder<List<Map<String, dynamic>>>(
        stream: FirestoreService.instance.watchAdmins(),
        builder: (context, snap) {
          final admins = snap.data ?? const [];
          return CardBox(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Administrators',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Remove access as soon as someone leaves USG/OSA. You cannot '
                  'revoke yourself, so one admin always remains.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 13),
                ),
                if (snap.hasError) ErrorState(snap.error!),
                for (final a in admins)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.admin_panel_settings_outlined),
                    title: Text('${a['fullName'] ?? 'Admin'}'),
                    subtitle: Text(
                      '${a['office'] ?? ''} · ${a['email'] ?? ''}',
                      overflow: TextOverflow.ellipsis,
                    ),
                    trailing: a['uid'] == data.adminUid
                        ? const Pill('You', AppColors.primary)
                        : TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: AppColors.danger,
                            ),
                            onPressed: () => _revoke(context, a),
                            child: const Text('Revoke'),
                          ),
                  ),
              ],
            ),
          );
        },
      ),
      _RosterCard(data: data),
      const CardBox(
        padding: EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Backup & recovery',
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
            ),
            SizedBox(height: 8),
            Text(
              'The Spark plan has no automatic Firestore backups, so the '
              'responsible administrator runs one weekly from the project '
              'folder:\n'
              '  python tool/firestore_backup.py backup\n'
              'Backups are saved under backups/ (kept off GitHub). To restore '
              'after data loss:\n'
              '  python tool/firestore_backup.py restore backups/<file>.json\n'
              'Store copies somewhere safe (e.g. the office Google Drive); '
              'they contain personal data.',
              style: TextStyle(height: 1.45),
            ),
          ],
        ),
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
            KeyValueRow('New errands', 'Need admin approval'),
            KeyValueRow('Hand-off code validity', '10 minutes, single use'),
            KeyValueRow('Minimum / maximum reward', '₱10 / ₱500'),
            KeyValueRow('Points per recognition hour', '100'),
            KeyValueRow('Starting points', '500'),
            KeyValueRow('Only verified students may', 'post & accept'),
          ],
        ),
      ),
      const SectionLabel('Data management'),
      AdminDatabase(data: data),
    ],
  );
}

/// Official Student ID roster: import IDs and require them at registration.
class _RosterCard extends StatefulWidget {
  final AdminData data;
  const _RosterCard({required this.data});
  @override
  State<_RosterCard> createState() => _RosterCardState();
}

class _RosterCardState extends State<_RosterCard> {
  final _ids = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _ids.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    if (_ids.text.trim().isEmpty) {
      showMsg(context, 'Paste at least one Student ID.');
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await FirestoreService.instance.importRoster(
        _ids.text,
        adminId: widget.data.adminUid,
      );
      if (!mounted) return;
      _ids.clear();
      showMsg(
        context,
        'Added ${r.added} Student ID${r.added == 1 ? '' : 's'}.'
        '${r.invalid.isEmpty ? '' : ' Skipped ${r.invalid.length} invalid line(s): ${r.invalid.take(3).join(', ')}'}',
      );
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggle(bool on, int count) async {
    if (on && count == 0) {
      showMsg(context, 'Import the roster first, or nobody could register.');
      return;
    }
    final ok = await confirmDialog(
      context,
      title: on ? 'Require the roster?' : 'Stop requiring the roster?',
      message: on
          ? 'Only Student IDs on the roster ($count) will be able to register. '
                'Existing accounts are not affected.'
          : 'Any 10-digit Student ID will be able to register again (ID photo '
                'verification still applies).',
      confirm: on ? 'Require roster' : 'Turn off',
    );
    if (!ok || !mounted) return;
    await _guard(
      context,
      () => FirestoreService.instance.setRosterRequired(
        on,
        adminId: widget.data.adminUid,
      ),
      on ? 'Roster check is on.' : 'Roster check is off.',
    );
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<int>(
    stream: FirestoreService.instance.watchRosterCount(),
    builder: (context, cSnap) => StreamBuilder<bool>(
      stream: FirestoreService.instance.watchRosterRequired(),
      builder: (context, rSnap) {
        final count = cSnap.data ?? 0;
        final on = rSnap.data ?? false;
        return CardBox(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Student ID roster',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 4),
              Text(
                '$count Student IDs on file. When required, only these IDs can '
                'register; others are told to contact USG/OSA.',
                style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Require roster at registration'),
                value: on,
                onChanged: (v) => _toggle(v, count),
              ),
              TextField(
                controller: _ids,
                minLines: 3,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Add Student IDs',
                  hintText:
                      'One per line: 2024123456, Full Name, Program (name and '
                      'program optional). Paste from the registrar\'s list.',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _import,
                  icon: const Icon(Icons.upload_rounded),
                  label: Text(_busy ? 'Importing…' : 'Import IDs'),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}
