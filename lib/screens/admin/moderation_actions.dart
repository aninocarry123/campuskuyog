import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/social_models.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/errand_widgets.dart';
import 'admin_tabs.dart';

/// Admin moderation flows shared by Errand Management, Reports and User
/// Management. Each one asks for confirmation (and a reason where the
/// affected student deserves one), writes the decision together with its
/// audit-log entry, then notifies whoever is affected.
///
/// The Firestore rules re-check every step: only admins can run these, a
/// pending errand can only become open through a logged approval, and an
/// admin cannot approve their own request.

String get _admin => AuthService.instance.currentUser!.uid;

String _clip(String s, int max) =>
    s.length <= max ? s : '${s.substring(0, max - 1)}…';

Future<bool> _run(
  BuildContext context,
  Future<void> Function() job,
  String done,
) async {
  try {
    await job();
    if (context.mounted) showMsg(context, done);
    return true;
  } catch (e) {
    if (context.mounted) showMsg(context, errText(e));
    return false;
  }
}

// ------------------------------------------------------------------ errands

Future<void> approveErrandFlow(BuildContext context, ErrandModel e) async {
  final ok = await confirmDialog(
    context,
    title: 'Approve ${e.number}?',
    message:
        '"${e.displayTitle}" will appear in the runner feed right away and '
        'the requester will be notified.',
    confirm: 'Approve',
  );
  if (!ok || !context.mounted) return;
  await _run(context, () async {
    final admin = _admin;
    await FirestoreService.instance.approveErrand(e.id, adminId: admin);
    await SocialService.instance.notify(
      toUid: e.requesterId,
      fromUid: admin,
      type: 'errand',
      title: '${e.number} approved',
      body: '"${_clip(e.displayTitle, 80)}" is now visible to runners.',
      errandId: e.id,
    );
  }, '${e.number} approved. Runners can now see it.');
}

Future<void> declineErrandFlow(BuildContext context, ErrandModel e) async {
  final reason = await promptText(
    context,
    title: 'Reject ${e.number}?',
    message:
        'The request will never be shown to runners. The requester will see '
        'your reason.',
    hint: 'Reason for rejecting (required)',
    confirm: 'Reject request',
    danger: true,
  );
  if (reason == null || !context.mounted) return;
  await _run(context, () async {
    final admin = _admin;
    await FirestoreService.instance.declineErrand(
      e.id,
      adminId: admin,
      reason: _clip(reason, 500),
    );
    await SocialService.instance.notify(
      toUid: e.requesterId,
      fromUid: admin,
      type: 'errand',
      title: '${e.number} was not approved',
      body: _clip('Reason: $reason', 500),
      errandId: e.id,
    );
  }, '${e.number} rejected.');
}

/// Takes a live errand down (e.g. after a confirmed report). When [report]
/// is given, that report is closed with the action recorded.
Future<void> removeErrandFlow(
  BuildContext context,
  ErrandModel e, {
  ReportModel? report,
}) async {
  final reason = await promptText(
    context,
    title: 'Remove ${e.number}?',
    message:
        'It disappears from the runner feed immediately.'
        '${e.runnerId != null ? ' The runner on this errand is notified too.' : ''} '
        'This cannot be undone.',
    hint: 'Reason (shown to the requester)',
    confirm: 'Remove errand',
    danger: true,
  );
  if (reason == null || !context.mounted) return;
  await _run(context, () async {
    final admin = _admin;
    final why = _clip(reason, 500);
    await FirestoreService.instance.removeErrand(
      e.id,
      adminId: admin,
      reason: why,
      reportId: report?.id,
    );
    for (final uid in {e.requesterId, ?e.runnerId}) {
      await SocialService.instance.notify(
        toUid: uid,
        fromUid: admin,
        type: 'errand',
        title: '${e.number} was removed by USG/OSA',
        body: _clip('Reason: $why', 500),
        errandId: e.id,
      );
    }
    if (report != null && report.needsAction) {
      await SocialService.instance.resolveReport(
        report.id,
        AppConstants.reportResolved,
        'Errand removed: $why',
        adminId: admin,
        actionTaken: 'errand_removed',
      );
    }
  }, '${e.number} removed.');
}

// ----------------------------------------------------------------- accounts

/// Suspends a student with a reason they are told about. Never automatic:
/// an admin must choose this after reviewing the evidence.
Future<void> suspendFlow(
  BuildContext context,
  AdminData data,
  String uid, {
  String role = 'student',
  ReportModel? report,
}) async {
  final s = data.students[uid];
  if (s == null) {
    showMsg(context, 'That account no longer exists.');
    return;
  }
  final reason = await promptText(
    context,
    title: 'Suspend ${s.studentId}?',
    message:
        'This $role will not be able to post or accept errands until an '
        'admin reactivates the account. They will be notified with your '
        'reason.',
    hint: 'Reason for suspension (required)',
    confirm: 'Suspend account',
    danger: true,
  );
  if (reason == null || !context.mounted) return;
  await _run(context, () async {
    final admin = _admin;
    final why = _clip(reason, 500);
    await FirestoreService.instance.setSuspended(
      uid,
      true,
      adminId: admin,
      reason: why,
      reportId: report?.id,
    );
    await SocialService.instance.notify(
      toUid: uid,
      fromUid: admin,
      type: 'system',
      title: 'Your account was suspended',
      body: _clip('Reason: $why. Contact USG/OSA to appeal.', 500),
    );
    if (report != null && report.needsAction) {
      await SocialService.instance.resolveReport(
        report.id,
        AppConstants.reportResolved,
        'Account suspended ($role): $why',
        adminId: admin,
        actionTaken: '${role}_suspended',
      );
    }
  }, 'Account suspended.');
}

Future<void> reactivateFlow(
  BuildContext context,
  AdminData data,
  String uid,
) async {
  final s = data.students[uid];
  if (s == null) return;
  final ok = await confirmDialog(
    context,
    title: 'Reactivate ${s.studentId}?',
    message: 'They will be able to post and accept errands again.',
    confirm: 'Reactivate',
  );
  if (!ok || !context.mounted) return;
  await _run(context, () async {
    final admin = _admin;
    await FirestoreService.instance.setSuspended(uid, false, adminId: admin);
    await SocialService.instance.notify(
      toUid: uid,
      fromUid: admin,
      type: 'system',
      title: 'Your account was reactivated',
      body: 'You can post and accept errands again.',
    );
  }, 'Account reactivated.');
}

// ------------------------------------------------------------------ reports

Future<void> markUnderReviewFlow(BuildContext context, ReportModel r) => _run(
  context,
  () => SocialService.instance.markReportUnderReview(r.id, adminId: _admin),
  'Marked as under review.',
);

Future<void> dismissReportFlow(BuildContext context, ReportModel r) async {
  final reason = await promptText(
    context,
    title: 'Dismiss this report?',
    message: 'No action is taken. The reporter sees your reason.',
    hint: 'Why is the report invalid? (required)',
    confirm: 'Dismiss report',
  );
  if (reason == null || !context.mounted) return;
  await _run(context, () async {
    final admin = _admin;
    await SocialService.instance.resolveReport(
      r.id,
      AppConstants.reportDismissed,
      _clip(reason, 500),
      adminId: admin,
      actionTaken: 'dismissed',
    );
    await SocialService.instance.notify(
      toUid: r.reporterId,
      fromUid: admin,
      type: 'system',
      title: 'Your report was reviewed',
      body: _clip('No action was taken: $reason', 500),
      errandId: r.errandId,
    );
  }, 'Report dismissed.');
}

Future<void> resolveReportFlow(BuildContext context, ReportModel r) async {
  final note = await promptText(
    context,
    title: 'Resolve report',
    message: 'Close the report with a note for the reporter.',
    hint: 'Resolution notes (visible to the reporter)',
    confirm: 'Resolve',
  );
  if (note == null || !context.mounted) return;
  await _run(context, () async {
    final admin = _admin;
    await SocialService.instance.resolveReport(
      r.id,
      AppConstants.reportResolved,
      _clip(note, 500),
      adminId: admin,
    );
    await SocialService.instance.notify(
      toUid: r.reporterId,
      fromUid: admin,
      type: 'system',
      title: 'Your report was reviewed',
      body: _clip(note, 500),
      errandId: r.errandId,
    );
  }, 'Report resolved.');
}

// ------------------------------------------------------------- review card

/// Everything an admin needs to decide on a pending errand request.
class PendingErrandCard extends StatelessWidget {
  final ErrandModel errand;
  final AdminData data;
  final VoidCallback? onOpen;
  const PendingErrandCard({
    super.key,
    required this.errand,
    required this.data,
    this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final e = errand;
    final requester = data.students[e.requesterId];
    final own = e.requesterId == data.adminUid;
    return CardBox(
      padding: const EdgeInsets.all(18),
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CategoryBadge(e.category, size: 44),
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
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Submitted ${timeAgo(e.createdAt)}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Pill(urgencyLabel(e.urgency), urgencyColor(e.urgency)),
            ],
          ),
          const Divider(height: 24),
          KeyValueRow('Requester', requester?.fullName ?? 'Unknown'),
          KeyValueRow('Student ID', requester?.studentId ?? '—'),
          KeyValueRow('Errand ID', e.number),
          if (e.editedAt != null)
            KeyValueRow(
              'Edited by requester',
              '${fmtDateTime(e.editedAt!)} (${e.editCount}×)',
              valueColor: AppColors.accentDark,
            ),
          KeyValueRow('Category', categoryLong(e.category)),
          KeyValueRow(
            'Item',
            e.details.isEmpty || e.details == e.title
                ? e.displayTitle
                : e.details,
          ),
          KeyValueRow('Pick-up', e.pickup.isEmpty ? '—' : e.pickup),
          KeyValueRow('Drop-off', e.dropoff.isEmpty ? '—' : e.dropoff),
          KeyValueRow(
            'Item cost',
            e.spendLimit > e.itemCost
                ? '₱${e.itemCost} (limit ₱${e.spendLimit})'
                : '₱${e.itemCost}',
          ),
          KeyValueRow('Service fee', '₱${e.serviceFee}', bold: true),
          KeyValueRow('Urgency', urgencyLabel(e.urgency)),
          KeyValueRow('Time limit', '${e.timeLimitMinutes} minutes'),
          KeyValueRow('Submitted', fmtDateTime(e.createdAt)),
          if (e.instructions.isNotEmpty)
            KeyValueRow('Instructions', e.instructions),
          if (requester?.suspended ?? false) ...[
            const SizedBox(height: 8),
            InfoBox.text(
              'This requester is currently suspended.',
              tone: InfoTone.danger,
            ),
          ],
          const SizedBox(height: 14),
          if (own)
            InfoBox.text(
              'You posted this request, so another administrator has to '
              'review it.',
              icon: Icons.info_outline_rounded,
            )
          else
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.danger,
                      side: const BorderSide(color: AppColors.danger),
                      minimumSize: const Size.fromHeight(46),
                    ),
                    onPressed: () => declineErrandFlow(context, e),
                    icon: const Icon(Icons.close_rounded),
                    label: const Text('Reject'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size.fromHeight(46),
                    ),
                    onPressed: () => approveErrandFlow(context, e),
                    icon: const Icon(Icons.check_rounded),
                    label: const Text('Approve'),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
