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
import 'archived_errand_screen.dart';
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
                isExpanded: true,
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
                        // Only finished errands can be archived.
                        onPressed: FirestoreService.canArchive(e)
                            ? () async {
                                final ok = await confirmDialog(
                                  context,
                                  title: 'Archive ${e.number}?',
                                  message:
                                      'The requester, runner and errand notes '
                                      'are removed. This cannot be undone.',
                                  confirm: 'Archive',
                                );
                                if (!ok || !context.mounted) return;
                                await _guard(
                                  context,
                                  () => FirestoreService.instance.archiveErrand(
                                    e,
                                    adminId: data.adminUid,
                                  ),
                                );
                              }
                            : null,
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

/// Storage use, "Archive all finished errands" and the archived records.
/// Rendered as part of the System Settings page (not its own scroll view).
class AdminDatabase extends StatefulWidget {
  final AdminData data;
  const AdminDatabase({super.key, required this.data});

  @override
  State<AdminDatabase> createState() => _AdminDatabaseState();
}

enum _ArchivedWithin { any, week, month, year }

class _AdminDatabaseState extends State<AdminDatabase> {
  final _search = TextEditingController();
  String? _category;
  String? _status;
  _ArchivedWithin _within = _ArchivedWithin.any;
  bool _newestFirst = true;
  bool _archiving = false;
  late final Stream<List<Map<String, dynamic>>> _admins =
      FirestoreService.instance.watchAdmins();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool get _filtering =>
      _search.text.trim().isNotEmpty ||
      _category != null ||
      _status != null ||
      _within != _ArchivedWithin.any;

  void _clearFilters() => setState(() {
    _search.clear();
    _category = null;
    _status = null;
    _within = _ArchivedWithin.any;
  });

  List<ErrandModel> _visible(List<ErrandModel> archived) {
    final q = _search.text.trim().toUpperCase();
    final now = DateTime.now();
    final since = switch (_within) {
      _ArchivedWithin.any => null,
      _ArchivedWithin.week => now.subtract(const Duration(days: 7)),
      _ArchivedWithin.month => now.subtract(const Duration(days: 30)),
      _ArchivedWithin.year => now.subtract(const Duration(days: 365)),
    }?.millisecondsSinceEpoch;
    final out = archived.where((e) {
      if (q.isNotEmpty && !e.number.toUpperCase().contains(q)) return false;
      if (_category != null && e.category != _category) return false;
      if (_status != null && e.status != _status) return false;
      // Records archived before dates were saved have no archive date, so
      // they never match a date filter.
      if (since != null && (e.archivedAt == null || e.archivedAt! < since)) {
        return false;
      }
      return true;
    }).toList();
    // Undated (older) archives sort by creation date, after dated ones.
    int key(ErrandModel e) => e.archivedAt ?? e.createdAt;
    out.sort(
      (a, b) => _newestFirst ? key(b).compareTo(key(a)) : key(a).compareTo(key(b)),
    );
    return out;
  }

  Future<void> _archiveAll(List<ErrandModel> finished) async {
    if (_archiving || finished.isEmpty) return;
    final n = finished.length;
    final ok = await confirmDialog(
      context,
      title: 'Archive $n finished errand${n == 1 ? '' : 's'}?',
      message:
          'Requester, runner and errand notes are removed from '
          '${n == 1 ? 'this record' : 'these records'}. Category, places, '
          'amounts, status and dates are kept. Payment records and '
          'recognition hours are not changed. This cannot be undone.',
      confirm: 'Archive $n',
    );
    if (!ok || !mounted) return;
    setState(() => _archiving = true);
    try {
      final done = await FirestoreService.instance.archiveMany(
        finished,
        adminId: widget.data.adminUid,
      );
      if (mounted) {
        showMsg(context, 'Archived $done errand${done == 1 ? '' : 's'}.');
      }
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _archiving = false);
    }
  }

  void _open(ErrandModel e, Map<String, String> adminNames) {
    final by = e.archivedBy;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ArchivedErrandScreen(
          errand: e,
          tx: widget.data.tx[e.id],
          archivedByName: by == null
              ? null
              : by == widget.data.adminUid
              ? 'you'
              : adminNames[by],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final live = data.errands.where((e) => !e.archived).toList();
    final archived = data.errands.where((e) => e.archived).toList();
    const cap = AppConstants.errandCapacity;
    final ratio = (live.length / cap).clamp(0.0, 1.0);
    final finished = live.where(FirestoreService.canArchive).toList();
    final shown = _visible(archived);
    final statuses = {for (final e in archived) e.status}.toList()..sort();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
                          '${(ratio * 100).round()}% used · '
                          '${finished.length} finished, ready to archive',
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
                  minHeight: 10,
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
          label: finished.isEmpty
              ? 'No finished errands to archive'
              : 'Archive ${finished.length} finished errand'
                    '${finished.length == 1 ? '' : 's'}',
          icon: Icons.archive_outlined,
          isLoading: _archiving,
          onPressed: finished.isEmpty ? null : () => _archiveAll(finished),
        ),
        const SizedBox(height: 12),
        InfoBox.text(
          'Archiving removes the requester, the runner and the errand notes. '
          'It keeps the errand ID, category, places, amounts, status and '
          'dates for records. Only finished errands can be archived, and '
          'archived records cannot be edited. Delete removes a record '
          'completely.',
        ),
        SectionLabel('Archived (${archived.length})'),
        if (archived.isEmpty)
          const CardBox(
            child: EmptyState(
              icon: Icons.archive_outlined,
              title: 'Nothing archived',
              message:
                  'Finished errands you archive will be listed here. Tap '
                  'one to see its record and activity log.',
            ),
          )
        else ...[
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search by errand ID, e.g. E1008',
              prefixIcon: const Icon(Icons.search_rounded),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Clear search',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () => setState(_search.clear),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _FilterMenu<String?>(
                  label: _category ?? 'All categories',
                  active: _category != null,
                  options: [
                    (null, 'All categories'),
                    for (final c in AppConstants.categories) (c, c),
                  ],
                  onSelected: (v) => setState(() => _category = v),
                ),
                _FilterMenu<String?>(
                  label: _status == null ? 'All statuses' : statusLabel(_status!),
                  active: _status != null,
                  options: [
                    (null, 'All statuses'),
                    for (final s in statuses) (s, statusLabel(s)),
                  ],
                  onSelected: (v) => setState(() => _status = v),
                ),
                _FilterMenu<_ArchivedWithin>(
                  label: switch (_within) {
                    _ArchivedWithin.any => 'Any date',
                    _ArchivedWithin.week => 'Last 7 days',
                    _ArchivedWithin.month => 'Last 30 days',
                    _ArchivedWithin.year => 'Last 12 months',
                  },
                  active: _within != _ArchivedWithin.any,
                  options: const [
                    (_ArchivedWithin.any, 'Any date'),
                    (_ArchivedWithin.week, 'Archived in the last 7 days'),
                    (_ArchivedWithin.month, 'Archived in the last 30 days'),
                    (_ArchivedWithin.year, 'Archived in the last 12 months'),
                  ],
                  onSelected: (v) => setState(() => _within = v),
                ),
                _FilterMenu<bool>(
                  label: _newestFirst ? 'Newest first' : 'Oldest first',
                  icon: Icons.swap_vert_rounded,
                  active: false,
                  options: const [
                    (true, 'Newest first'),
                    (false, 'Oldest first'),
                  ],
                  onSelected: (v) => setState(() => _newestFirst = v),
                ),
              ],
            ),
          ),
          if (_filtering)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${shown.length} of ${archived.length} shown',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _clearFilters,
                  child: const Text('Clear filters'),
                ),
              ],
            ),
          const SizedBox(height: 8),
          if (shown.isEmpty)
            const CardBox(
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'No matching records',
                message: 'Try another errand ID or clear the filters.',
              ),
            )
          else
            StreamBuilder<List<Map<String, dynamic>>>(
              stream: _admins,
              builder: (context, snap) {
                final names = {
                  for (final a in snap.data ?? const <Map<String, dynamic>>[])
                    '${a['uid']}': '${a['fullName'] ?? a['email'] ?? 'an admin'}',
                };
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final e in shown)
                      _ArchivedCard(errand: e, onTap: () => _open(e, names)),
                  ],
                );
              },
            ),
        ],
      ],
    );
  }
}

class _ArchivedCard extends StatelessWidget {
  final ErrandModel errand;
  final VoidCallback onTap;
  const _ArchivedCard({required this.errand, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final e = errand;
    final at = e.archivedAt;
    return Semantics(
      button: true,
      label: 'Open archived errand ${e.number}',
      child: CardBox(
        padding: const EdgeInsets.fromLTRB(14, 14, 8, 14),
        margin: const EdgeInsets.only(bottom: 10),
        onTap: onTap,
        child: Row(
          children: [
            IconBadge(categoryIcon(e.category), size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    e.number,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 15,
                      color: AppColors.text,
                    ),
                  ),
                  Text(
                    e.category,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: AppColors.text),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    at == null
                        ? 'Created ${fmtDate(e.createdAt)} · archive date '
                              'not recorded'
                        : 'Archived ${fmtDate(at)}, '
                              '${DateTime.fromMillisecondsSinceEpoch(at).year}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            StatusPill(e.status),
            const Icon(
              Icons.chevron_right_rounded,
              color: AppColors.textMuted,
            ),
          ],
        ),
      ),
    );
  }
}

/// A compact dropdown used as a filter in the archived list.
class _FilterMenu<T> extends StatelessWidget {
  final String label;
  final bool active;
  final IconData icon;
  final List<(T, String)> options;
  final ValueChanged<T> onSelected;
  const _FilterMenu({
    super.key,
    required this.label,
    required this.active,
    required this.options,
    required this.onSelected,
    this.icon = Icons.expand_more_rounded,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: PopupMenuButton<int>(
      tooltip: label,
      onSelected: (i) => onSelected(options[i].$1),
      itemBuilder: (_) => [
        for (var i = 0; i < options.length; i++)
          PopupMenuItem(value: i, child: Text(options[i].$2)),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active ? AppColors.primaryLight : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? AppColors.primary : AppColors.border,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: active ? AppColors.primary : AppColors.text,
              ),
            ),
            const SizedBox(width: 4),
            Icon(
              icon,
              size: 18,
              color: active ? AppColors.primary : AppColors.textMuted,
            ),
          ],
        ),
      ),
    ),
  );
}
