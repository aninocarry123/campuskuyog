import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/social_models.dart';
import '../../models/student_model.dart';
import '../../models/transaction_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import 'student_trace_screen.dart';

class AdminData {
  final List<ErrandModel> errands;
  final Map<String, StudentModel> students;
  final Map<String, TransactionModel> tx; // by errandId
  final List<ReportModel> reports;

  /// The signed-in administrator.
  final String adminUid;
  const AdminData({
    required this.errands,
    required this.students,
    required this.tx,
    this.reports = const [],
    this.adminUid = '',
  });

  /// Errand reports still waiting for a decision, by errand id.
  Map<String, List<ReportModel>> get openErrandReports {
    final out = <String, List<ReportModel>>{};
    for (final r in reports) {
      if (r.isErrandReport && r.needsAction && r.errandId != null) {
        out.putIfAbsent(r.errandId!, () => []).add(r);
      }
    }
    return out;
  }

  List<ErrandModel> get pendingReview =>
      errands.where((e) => e.isPendingReview && !e.archived).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt)); // oldest first

  String sid(String? uid) => students[uid]?.studentId ?? '—';

  /// Names are shown only when the student allowed sharing.
  String label(String? uid) {
    final s = students[uid];
    if (s == null) return 'Unknown';
    return s.shareDetails
        ? '${s.fullName} (${s.studentId})'
        : 'Name hidden (${s.studentId})';
  }
}

Future<void> _guard(BuildContext context, Future<void> Function() job) async {
  try {
    await job();
  } catch (e) {
    if (context.mounted) showMsg(context, errText(e));
  }
}

// ---------------------------------------------------------------- Overview

class AdminOverview extends StatelessWidget {
  final AdminData data;
  const AdminOverview({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final fs = FirestoreService.instance;
    final pending = data.errands
        .where((e) => e.status == AppConstants.statusHoursPending)
        .toList();
    final validated = data.errands
        .where((e) => e.status == AppConstants.statusApproved)
        .toList();
    final hours = validated.fold<double>(
      0,
      (sum, e) => sum + (data.tx[e.id]?.hoursEarned ?? 0),
    );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        HeroCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'USG Admin Panel',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                AuthService.instance.currentUser?.email ?? '',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 4),
              const Text(
                'Validate service hours and trace records.',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
        ),
        StatRow([
          StatTile(
            '${pending.length}',
            'Pending',
            icon: Icons.hourglass_top_rounded,
            color: AppColors.warning,
          ),
          StatTile(
            '${validated.length}',
            'Validated',
            icon: Icons.verified_rounded,
            color: AppColors.success,
          ),
          StatTile(fmtHours(hours), 'Hours', icon: Icons.schedule_rounded),
        ]),
        const SectionLabel('Service hours to validate'),
        if (pending.isEmpty)
          const CardBox(
            child: EmptyState(
              icon: Icons.task_alt_rounded,
              title: 'All caught up',
              message: 'Nothing is waiting for validation.',
            ),
          ),
        for (final e in pending)
          Builder(
            builder: (context) {
              final t = data.tx[e.id];
              if (t == null) return const SizedBox.shrink();
              return CardBox(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IconBadge(categoryIcon(e.category), size: 44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                data.label(e.runnerId),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 15,
                                ),
                              ),
                              Text(
                                '${e.number} · ${e.category}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 22),
                    KeyValueRow(
                      'Hours',
                      fmtHours(t.hoursEarned),
                      bold: true,
                      valueColor: AppColors.success,
                    ),
                    KeyValueRow('Points paid', '${t.pointsToRunner}'),
                    KeyValueRow('Receipt', '₱${t.itemCost + t.serviceFee}'),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: CustomButton(
                            label: 'Reject',
                            outlined: true,
                            color: AppColors.danger,
                            onPressed: () =>
                                _guard(context, () => fs.rejectHours(e, t)),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: CustomButton(
                            label: 'Approve',
                            color: AppColors.success,
                            onPressed: () =>
                                _guard(context, () => fs.approveHours(e, t)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          ),
        const SectionLabel('Validated hours record'),
        if (validated.isEmpty)
          const CardBox(
            child: EmptyState(
              icon: Icons.fact_check_outlined,
              title: 'No records yet',
              message: 'Approved service hours will be listed here.',
            ),
          ),
        for (final e in validated)
          CardBox(
            child: Row(
              children: [
                const IconBadge(
                  Icons.verified_rounded,
                  color: AppColors.success,
                  size: 40,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data.label(e.runnerId),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${e.number} · ${e.category}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                Text(
                  '${fmtHours(data.tx[e.id]?.hoursEarned ?? 0)} hr',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.success,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Accounts

class AdminAccounts extends StatelessWidget {
  final AdminData data;
  const AdminAccounts({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final students = data.students.values.toList()
      ..sort((a, b) => a.studentId.compareTo(b.studentId));
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        const Heading(
          tag: 'Admin',
          title: 'Student accounts',
          subtitle: 'Tap an account to trace its errands.',
        ),
        if (students.isEmpty)
          const CardBox(
            child: EmptyState(
              icon: Icons.people_outline_rounded,
              title: 'No students yet',
              message: 'Registered students will appear here.',
            ),
          ),
        for (final s in students)
          CardBox(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => StudentTraceScreen(uid: s.uid)),
            ),
            child: Row(
              children: [
                InitialsAvatar(s.shareDetails ? s.fullName : '?', size: 46),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.shareDetails ? s.fullName : 'Name hidden',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        'ID ${s.studentId}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${data.errands.where((e) => e.requesterId == s.uid || e.runnerId == s.uid).length} errands',
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (s.deletionRequested) ...[
                        const SizedBox(height: 6),
                        const Pill('Deletion requested', AppColors.danger),
                      ],
                    ],
                  ),
                ),
                const Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 16,
                  color: AppColors.textMuted,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ----------------------------------------------------------------- Errands

class AdminErrands extends StatelessWidget {
  final AdminData data;
  const AdminErrands({super.key, required this.data});

  Future<void> _edit(BuildContext context, ErrandModel e) async {
    // Review states only change through approve / decline / remove, which
    // record the deciding admin (the rules reject anything else).
    if (AppConstants.hiddenStatuses.contains(e.status)) {
      showMsg(
        context,
        '${e.number} is ${statusLabel(e.status).toLowerCase()}. Use Errand '
        'Management to review it.',
      );
      return;
    }
    final details = TextEditingController(text: e.details);
    var status = e.status;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
          ),
          title: Text(
            'Edit ${e.number}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: status,
                items: AppConstants.allStatuses
                    .map(
                      (s) => DropdownMenuItem(
                        value: s,
                        child: Text(statusLabel(s)),
                      ),
                    )
                    .toList(),
                onChanged: (v) => setS(() => status = v!),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: details,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Details'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    final text = details.text;
    details.dispose();
    if (ok == true && context.mounted) {
      await _guard(
        context,
        () => FirestoreService.instance.editErrand(
          e.id,
          status: status,
          details: text,
        ),
      );
    }
  }

  Future<void> _delete(BuildContext context, ErrandModel e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: Text(
          'Delete ${e.number}?',
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        content: const Text('This removes the record completely.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) {
      await _guard(context, () => FirestoreService.instance.deleteErrand(e.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final live = data.errands.where((e) => !e.archived).toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        const Heading(
          tag: 'Admin',
          title: 'All errands',
          subtitle: 'Trace by errand number. Archive or delete finished ones to free space.',
        ),
        if (live.isEmpty)
          const CardBox(
            child: EmptyState(
              icon: Icons.assignment_outlined,
              title: 'No errands yet',
              message: 'Posted errands will appear here.',
            ),
          ),
        for (final e in live)
          CardBox(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    IconBadge(categoryIcon(e.category), size: 44),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${e.number} · ${e.category}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            fmtDate(e.createdAt),
                            style: const TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    StatusPill(e.status),
                  ],
                ),
                const SizedBox(height: 12),
                Text(
                  'Requester ${data.sid(e.requesterId)}  →  Runner ${data.sid(e.runnerId)}',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 14),
                CustomButton(
                  label: 'Edit (admin only)',
                  icon: Icons.edit_outlined,
                  outlined: true,
                  onPressed: () => _edit(context, e),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: CustomButton(
                        label: 'Archive',
                        outlined: true,
                        onPressed: () => _guard(
                          context,
                          () => FirestoreService.instance.archiveErrand(e.id),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: CustomButton(
                        label: 'Delete',
                        color: AppColors.danger,
                        onPressed: () => _delete(context, e),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------- Database

class AdminDatabase extends StatelessWidget {
  final AdminData data;
  const AdminDatabase({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final live = data.errands.where((e) => !e.archived).toList();
    final archived = data.errands.where((e) => e.archived).toList();
    const cap = AppConstants.errandCapacity;
    final ratio = (live.length / cap).clamp(0.0, 1.0);
    final finished = live
        .where((e) => AppConstants.finishedStatuses.contains(e.status))
        .map((e) => e.id)
        .toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        const Heading(tag: 'Admin', title: 'Database storage'),
        CardBox(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const IconBadge(Icons.storage_rounded, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${live.length} / $cap errand records',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        Text(
                          '${(ratio * 100).round()}% used',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: LinearProgressIndicator(
                  value: ratio,
                  minHeight: 12,
                  color: ratio >= 0.8 ? AppColors.warning : AppColors.primary,
                  backgroundColor: AppColors.border,
                ),
              ),
            ],
          ),
        ),
        if (ratio >= 0.8)
          InfoBox.text(
            'Almost full. Time to archive finished errands.',
            tone: InfoTone.warning,
          ),
        CustomButton(
          label: 'Archive all finished errands',
          icon: Icons.archive_outlined,
          onPressed: finished.isEmpty
              ? null
              : () => _guard(
                  context,
                  () => FirestoreService.instance.archiveMany(finished),
                ),
        ),
        const SizedBox(height: 12),
        InfoBox.text(
          'Archive keeps only category, status, hours and date. Names, IDs and other details are removed. '
          'Delete removes a record completely. Personal details show only if the student allowed it, and admins must ask first.',
        ),
        SectionLabel('Archived (${archived.length})'),
        if (archived.isEmpty)
          const CardBox(
            child: EmptyState(
              icon: Icons.archive_outlined,
              title: 'Nothing archived',
              message: 'Archived errands will be listed here.',
            ),
          ),
        for (final e in archived)
          CardBox(
            child: Row(
              children: [
                IconBadge(categoryIcon(e.category), size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${e.number} · ${e.category}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${fmtDate(e.createdAt)}'
                        '${(data.tx[e.id]?.hoursEarned ?? 0) > 0 ? ' · ${fmtHours(data.tx[e.id]!.hoursEarned)} hr' : ''}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                StatusPill(e.status),
              ],
            ),
          ),
      ],
    );
  }
}
