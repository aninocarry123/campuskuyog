import 'package:flutter/material.dart';

import '../../services/firestore_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/responsive.dart';
import '../../utils/ui.dart';
import '../../widgets/admin_table.dart';
import '../../widgets/common.dart';
import '../../widgets/errand_widgets.dart';
import '../student/settings_screens.dart' show activityIcon, activityLabel;
import 'admin_pages.dart' show AdminPage;
import 'admin_tabs.dart';

/// Security monitoring for USG/OSA: every admin decision (immutable audit
/// log) and every account sign-in / failed sign-in / sign-out / password
/// change, with the patterns worth a closer look flagged automatically.
class ActivityLogPage extends StatefulWidget {
  final AdminData data;
  const ActivityLogPage({super.key, required this.data});
  @override
  State<ActivityLogPage> createState() => _ActivityLogPageState();
}

class _ActivityLogPageState extends State<ActivityLogPage> {
  late var _logs = FirestoreService.instance.watchAdminLogs();
  late var _activity = FirestoreService.instance.watchAllActivity();

  void _resubscribe() => setState(() {
    _logs = FirestoreService.instance.watchAdminLogs();
    _activity = FirestoreService.instance.watchAllActivity();
  });
  int _view = 0;

  static const _day = 24 * 60 * 60 * 1000;

  static String actionLabel(String a) => switch (a) {
    'approve_errand' => 'Approved errand',
    'decline_errand' => 'Rejected errand',
    'remove_errand' => 'Removed errand',
    'review_report' => 'Started reviewing report',
    'dismiss_report' => 'Dismissed report',
    'resolve_report' => 'Resolved report',
    'suspend_account' => 'Suspended account',
    'reinstate_account' => 'Reactivated account',
    'revoke_admin' => 'Revoked admin access',
    'bootstrap_super_admin' => 'Became the Super Admin (setup)',
    'invite_admin' => 'Invited an administrator',
    'revoke_invitation' => 'Revoked an admin invitation',
    'admin_registered' => 'Registered as administrator',
    'deactivate_admin' => 'Deactivated an administrator',
    'activate_admin' => 'Activated an administrator',
    'link_email' => 'Added login email (older account)',
    'resolve_cancel' => 'Settled a cancellation request',
    'settle_expense' => 'Settled an errand expense',
    'export_errands' => 'Downloaded the errand report (CSV)',
    'roster_import' => 'Imported Student ID roster',
    'roster_required_on' => 'Turned roster check on',
    'roster_required_off' => 'Turned roster check off',
    _ => a,
  };

  String _who(String? uid) {
    final s = widget.data.students[uid];
    if (s != null) return '${s.fullName} (${s.studentId})';
    if (uid == widget.data.adminUid) return 'You';
    return 'Admin ${(uid ?? '').length > 6 ? uid!.substring(0, 6) : uid}';
  }

  /// Email fingerprint -> student, to name the account a failed sign-in
  /// was aimed at (the record never holds the email itself).
  late final Map<String, String> _byEmailHash = {
    for (final st in widget.data.students.values)
      if (st.email.isNotEmpty) FirestoreService.emailHash(st.email): st.uid,
  };

  /// The account an activity entry is about. A failed sign-in names the
  /// student whose email it matches; otherwise the masked email is shown
  /// (an admin account, or an email with no account).
  String _account(Map<String, dynamic> a) {
    if (a['uid'] != null) return _who('${a['uid']}');
    final uid = _byEmailHash['${a['emailHash']}'];
    if (uid != null) return _who(uid);
    return '${a['role'] == 'admin' ? 'Admin login' : 'No student account'} '
        '(${a['emailHint'] ?? 'unknown email'})';
  }

  static int _at(Map<String, dynamic> a) => ((a['at'] ?? 0) as num).toInt();

  static String _reason(Map<String, dynamic> a) => switch (a['reason']) {
    'disabled' => 'account disabled',
    'too_many' => 'too many tries, blocked for a while',
    _ => 'wrong password',
  };

  static String _event(Map<String, dynamic> a) => a['type'] == 'sign_in_failed'
      ? '${activityLabel('sign_in_failed')} (${_reason(a)})'
      : activityLabel('${a['type']}');

  String _target(Map<String, dynamic> l) {
    final id = '${l['targetId'] ?? ''}';
    switch (l['targetType']) {
      case 'errand':
        final e = widget.data.errands.where((x) => x.id == id);
        return e.isEmpty ? 'Errand (deleted)' : 'Errand ${e.first.number}';
      case 'student':
        return _who(id);
      case 'report':
        return 'Report';
      case 'conversion':
        return 'Hours conversion CV-${id.length > 8 ? id.substring(0, 8).toUpperCase() : id.toUpperCase()}';
      default:
        return id;
    }
  }

  /// Patterns worth reviewing in the last 24 hours.
  List<(String, String)> _flags(List<Map<String, dynamic>> activity) {
    final now = DateTime.now().millisecondsSinceEpoch;
    final recent = activity.where((a) => now - _at(a) < _day);
    final signIns = <String, int>{};
    final platforms = <String, Set<String>>{};
    final failed = <String, int>{};
    final failedFrom = <String, Set<String>>{};
    final failedTimes = <(int, String)>[];
    final out = <(String, String)>[];
    for (final a in recent) {
      final uid = '${a['uid']}';
      if (a['type'] == 'sign_in_failed') {
        final who = _account(a);
        failed[who] = (failed[who] ?? 0) + 1;
        if (a['source'] != null) {
          failedFrom.putIfAbsent('${a['source']}', () => {}).add(who);
        }
        failedTimes.add((_at(a), who));
        continue;
      }
      if (a['type'] == 'sign_in') {
        signIns[uid] = (signIns[uid] ?? 0) + 1;
        platforms.putIfAbsent(uid, () => {}).add('${a['platform']}');
        if (widget.data.students[uid]?.suspended ?? false) {
          out.add(('Suspended account signed in', _who(uid)));
        }
      }
      if (a['type'] == 'password_change') {
        out.add(('Password changed', _who(uid)));
      }
    }
    signIns.forEach((uid, n) {
      if (n >= 10) out.add(('$n sign-ins in 24 hours', _who(uid)));
    });
    // Possible password guessing on one account.
    failed.forEach((who, n) {
      if (n >= 5) out.add(('$n failed sign-ins in 24 hours', who));
    });
    // One network trying many different accounts.
    failedFrom.forEach((source, accounts) {
      if (accounts.length >= 3) {
        out.add((
          'Failed sign-ins on ${accounts.length} accounts from one network',
          accounts.take(3).join(', ') + (accounts.length > 3 ? ', …' : ''),
        ));
      }
    });
    // Many different accounts failing within 10 minutes: one person
    // trying a list of emails.
    failedTimes.sort((x, y) => x.$1.compareTo(y.$1));
    for (var i = 0; i < failedTimes.length; i++) {
      final burst = {
        for (final f in failedTimes.skip(i))
          if (f.$1 - failedTimes[i].$1 <= 10 * 60000) f.$2,
      };
      if (burst.length >= 3) {
        out.add((
          'Failed sign-ins on ${burst.length} accounts within 10 minutes',
          burst.take(3).join(', ') + (burst.length > 3 ? ', …' : ''),
        ));
        break;
      }
    }
    platforms.forEach((uid, p) {
      if (p.length >= 3) {
        out.add(('Signed in from ${p.length} device types', _who(uid)));
      }
    });
    // Accounts that share one Student ID (possible duplicate / impostor).
    final byId = <String, int>{};
    for (final s in widget.data.students.values) {
      byId[s.studentId] = (byId[s.studentId] ?? 0) + 1;
    }
    byId.forEach((sid, n) {
      if (n > 1) out.add(('$n accounts share Student ID', sid));
    });
    return out.toSet().toList();
  }

  @override
  Widget build(
    BuildContext context,
  ) => StreamBuilder<List<Map<String, dynamic>>>(
    stream: _activity,
    builder: (context, aSnap) => StreamBuilder<List<Map<String, dynamic>>>(
      stream: _logs,
      builder: (context, lSnap) {
        final err = aSnap.error ?? lSnap.error;
        if (err != null) {
          return AdminPage(children: [ErrorState(err, onRetry: _resubscribe)]);
        }
        if (!aSnap.hasData || !lSnap.hasData) return const Loading();
        final activity = aSnap.data!;
        final logs = lSnap.data!;
        final flags = _flags(activity);
        return AdminPage(
          subtitle:
              'Admin decisions are recorded automatically and cannot be '
              'edited or deleted. Account activity shows sign-ins, failed '
              'sign-ins, sign-outs and password changes (latest 500). A failed '
              'sign-in is reported by the app and means someone typed a wrong '
              'password; it is not proof of an attack on its own.',
          children: [
            ResponsiveGrid(
              minItemWidth: 220,
              spacing: 16,
              children: [
                DashStatCard(
                  icon: Icons.gavel_rounded,
                  value: '${logs.length}',
                  label: 'Admin actions logged',
                  onTap: () => setState(() => _view = 0),
                ),
                DashStatCard(
                  icon: Icons.login_rounded,
                  value:
                      '${activity.where((a) => a['type'] == 'sign_in' && DateTime.now().millisecondsSinceEpoch - ((a['at'] ?? 0) as num).toInt() < _day).length}',
                  label: 'Sign-ins in 24 hours',
                  color: AppColors.info,
                  onTap: () => setState(() => _view = 1),
                ),
                DashStatCard(
                  icon: Icons.gpp_maybe_outlined,
                  value:
                      '${activity.where((a) => a['type'] == 'sign_in_failed' && DateTime.now().millisecondsSinceEpoch - _at(a) < _day).length}',
                  label: 'Failed sign-ins in 24 hours',
                  color: AppColors.warning,
                  onTap: () => setState(() => _view = 1),
                ),
                DashStatCard(
                  icon: Icons.warning_amber_rounded,
                  value: '${flags.length}',
                  label: 'Items to review',
                  color: flags.isEmpty ? AppColors.success : AppColors.danger,
                ),
              ],
            ),
            const SizedBox(height: 16),
            CardBox(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Needs a closer look',
                    style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                  const SizedBox(height: 6),
                  if (flags.isEmpty)
                    const Text(
                      'Nothing unusual in the last 24 hours.',
                      style: TextStyle(color: AppColors.textMuted),
                    ),
                  for (final f in flags)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.warning_amber_rounded,
                        color: AppColors.danger,
                      ),
                      title: Text(f.$1),
                      subtitle: Text(f.$2),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  icon: Icon(Icons.gavel_rounded),
                  label: Text('Admin actions'),
                ),
                ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.manage_accounts_outlined),
                  label: Text('Account activity'),
                ),
              ],
              selected: {_view},
              onSelectionChanged: (v) => setState(() => _view = v.first),
            ),
            const SizedBox(height: 12),
            if (_view == 0)
              AdminTable<Map<String, dynamic>>(
                key: const ValueKey('logs'),
                items: logs,
                searchHint: 'Search action, reason or Student ID',
                search: (l, q) =>
                    actionLabel('${l['action']}').toLowerCase().contains(q) ||
                    '${l['reason']}'.toLowerCase().contains(q) ||
                    _target(l).toLowerCase().contains(q),
                filters: [
                  ('All', (l) => true),
                  ('Errands', (l) => l['targetType'] == 'errand'),
                  (
                    'Accounts',
                    (l) =>
                        l['targetType'] == 'student' ||
                        l['targetType'] == 'admin',
                  ),
                  ('Reports', (l) => l['targetType'] == 'report'),
                ],
                columns: const ['When', 'Admin', 'Action', 'Target', 'Reason'],
                cells: (l) => [
                  DataCell(Text(fmtDateTime(((l['at'] ?? 0) as num).toInt()))),
                  DataCell(Text(_who('${l['adminId']}'))),
                  DataCell(
                    Text(
                      actionLabel('${l['action']}'),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  DataCell(Text(_target(l))),
                  DataCell(
                    SizedBox(
                      width: 260,
                      child: Text(
                        '${l['reason'] ?? ''}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                card: (context, l) => CardBox(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        actionLabel('${l['action']}'),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      KeyValueRow('Target', _target(l)),
                      KeyValueRow('By', _who('${l['adminId']}')),
                      KeyValueRow(
                        'When',
                        fmtDateTime(((l['at'] ?? 0) as num).toInt()),
                      ),
                      if ('${l['reason'] ?? ''}'.isNotEmpty)
                        KeyValueRow('Reason', '${l['reason']}'),
                    ],
                  ),
                ),
              )
            else
              AdminTable<Map<String, dynamic>>(
                key: const ValueKey('activity'),
                items: activity,
                searchHint: 'Search Student ID or name',
                search: (a, q) => _account(a).toLowerCase().contains(q),
                filters: [
                  ('All', (a) => true),
                  ('Sign-ins', (a) => a['type'] == 'sign_in'),
                  ('Failed sign-ins', (a) => a['type'] == 'sign_in_failed'),
                  ('Password changes', (a) => a['type'] == 'password_change'),
                  ('Admins', (a) => a['role'] == 'admin'),
                ],
                columns: const ['When', 'Account', 'Event', 'Device'],
                cells: (a) => [
                  DataCell(Text(fmtDateTime(((a['at'] ?? 0) as num).toInt()))),
                  DataCell(Text(_account(a))),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(activityIcon('${a['type']}'), size: 16),
                        const SizedBox(width: 6),
                        Text(_event(a)),
                      ],
                    ),
                  ),
                  DataCell(Text('${a['platform'] ?? ''}')),
                ],
                card: (context, a) => CardBox(
                  child: Row(
                    children: [
                      Icon(
                        activityIcon('${a['type']}'),
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${_event(a)} · ${_account(a)}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${fmtDateTime(((a['at'] ?? 0) as num).toInt())} · ${a['platform'] ?? ''}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}
