import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/student_model.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../student/post_errand_screen.dart';
import '../student/student_shell.dart';
import 'errand_actions.dart';

/// Ways out of an accepted errand, so neither side is ever stuck:
///
/// * runner, nothing bought yet: **Release errand**
/// * requester, runner 15+ minutes overdue and nothing bought: **Cancel**
/// * anything else: **Request cancellation**, the other side approves or
///   declines (a dispute stays available for disagreements)
///
/// Every way ends in `cancelled`: the errand, its chat and its history are
/// kept, the runner is free to accept other errands and the requester can
/// repost. The Firestore rules enforce the same conditions.
class RunningErrandExitCard extends StatefulWidget {
  final ErrandModel errand;
  final String uid;
  const RunningErrandExitCard({
    super.key,
    required this.errand,
    required this.uid,
  });

  @override
  State<RunningErrandExitCard> createState() => _RunningErrandExitCardState();
}

class _RunningErrandExitCardState extends State<RunningErrandExitCard> {
  bool _busy = false;

  ErrandModel get e => widget.errand;
  bool get _runner => e.runnerId == widget.uid;
  String get _other => _runner ? e.requesterId : (e.runnerId ?? '');
  String get _otherRole => _runner ? 'requester' : 'runner';

  Future<void> _run(
    Future<void> Function() job, {
    required String done,
    required String notifyTitle,
    required String notifyBody,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
      SocialService.instance.notify(
        toUid: _other,
        fromUid: widget.uid,
        type: 'system',
        title: notifyTitle,
        body: notifyBody,
        errandId: e.id,
      );
      if (!mounted) return;
      showMsg(context, done);
    } catch (err) {
      if (mounted) showMsg(context, errText(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _reason(String title, String confirm) => promptText(
    context,
    title: title,
    hint: 'Reason (the $_otherRole will see this)',
    confirm: confirm,
    danger: true,
  );

  Future<void> _release() async {
    final r = await _reason('Release ${e.number}?', 'Release errand');
    if (r == null || !mounted) return;
    await _run(
      () => FirestoreService.instance.releaseErrand(e.id, widget.uid, r),
      done: 'You released ${e.number}. You can accept another errand now.',
      notifyTitle: 'Your runner released ${e.number}',
      notifyBody: 'Reason: $r. You can repost it from the errand page.',
    );
  }

  Future<void> _cancelOverdue() async {
    final r = await _reason('Cancel ${e.number}?', 'Cancel errand');
    if (r == null || !mounted) return;
    await _run(
      () => FirestoreService.instance.cancelOverdue(e.id, widget.uid, r),
      done: '${e.number} was cancelled. You can repost it anytime.',
      notifyTitle: '${e.number} was cancelled',
      notifyBody: 'The requester cancelled the overdue errand. Reason: $r',
    );
  }

  Future<void> _request() async {
    final r = await promptText(
      context,
      title: 'Ask to cancel ${e.number}?',
      hint: 'Why? (the $_otherRole will see this)',
      message:
          'The $_otherRole must agree. If money was already spent, agree on '
          'it in the chat first.',
      confirm: 'Send request',
    );
    if (r == null || !mounted) return;
    await _run(
      () => FirestoreService.instance.requestCancel(e.id, widget.uid, r),
      done: 'Request sent. The $_otherRole will be asked to approve.',
      notifyTitle: 'Cancellation requested for ${e.number}',
      notifyBody: 'Reason: $r. Open the errand to approve or decline.',
    );
  }

  Future<void> _answer({required bool approve}) async {
    final mine = e.cancelRequestedBy == widget.uid;
    if (approve) {
      final ok = await confirmDialog(
        context,
        title: 'Approve cancellation?',
        message:
            '${e.number} will be cancelled for both of you. Settle any money '
            'already spent in the chat first. This cannot be undone.',
        confirm: 'Approve cancellation',
        cancel: 'Not yet',
        danger: true,
      );
      if (!ok || !mounted) return;
    }
    await _run(
      () => FirestoreService.instance.answerCancel(
        e.id,
        widget.uid,
        approve: approve,
      ),
      done: approve
          ? '${e.number} was cancelled.'
          : mine
          ? 'Request withdrawn.'
          : 'Request declined. The errand continues.',
      notifyTitle: approve
          ? '${e.number} was cancelled'
          : mine
          ? 'Cancellation request withdrawn'
          : 'Cancellation declined',
      notifyBody: approve
          ? 'Your cancellation request was approved.'
          : mine
          ? '${e.number} continues as planned.'
          : 'The $_otherRole wants to continue ${e.number}. If you cannot, '
                'raise a dispute.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final by = e.cancelRequestedBy;
    final graceEnd =
        e.deadline + AppConstants.overdueCancelGraceMinutes * 60000;
    final children = <Widget>[];

    if (e.isOverdue) {
      children.add(
        InfoBox.text(
          'Overdue: the deadline was ${fmtDateTime(e.deadline)}. '
          '${_runner ? 'Deliver as soon as you can, or let the requester know in the chat.' : 'Check with the runner in the chat.'}',
          tone: InfoTone.warning,
          icon: Icons.schedule_rounded,
        ),
      );
      children.add(const SizedBox(height: 12));
    }

    if (by != null) {
      final mine = by == widget.uid;
      children.add(
        InfoBox.text(
          mine
              ? 'You asked to cancel: "${e.cancelRequestReason}". Waiting for '
                    'the $_otherRole to approve.'
              : 'The $_otherRole asked to cancel: "${e.cancelRequestReason}".',
          tone: InfoTone.warning,
          icon: Icons.help_outline_rounded,
        ),
      );
      children.add(const SizedBox(height: 12));
      if (mine) {
        children.add(
          CustomButton(
            label: 'Withdraw request',
            outlined: true,
            isLoading: _busy,
            onPressed: () => _answer(approve: false),
          ),
        );
      } else {
        children.addAll([
          CustomButton(
            label: 'Approve cancellation',
            icon: Icons.check_rounded,
            color: AppColors.danger,
            isLoading: _busy,
            onPressed: () => _answer(approve: true),
          ),
          const SizedBox(height: 10),
          CustomButton(
            label: 'Decline, keep the errand',
            outlined: true,
            onPressed: _busy ? null : () => _answer(approve: false),
          ),
        ]);
      }
    } else if (_runner && e.canRunnerRelease) {
      children.addAll([
        const Text(
          "Can't finish this errand? Release it so the requester can repost "
          'it. You can accept another errand right after.',
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
        const SizedBox(height: 10),
        CustomButton(
          label: 'Release errand',
          icon: Icons.logout_rounded,
          outlined: true,
          color: AppColors.danger,
          isLoading: _busy,
          onPressed: _release,
        ),
      ]);
    } else if (!_runner && e.canRequesterCancelOverdue) {
      children.addAll([
        const Text(
          'The runner is overdue and has not bought anything. You can cancel '
          'and repost it.',
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
        const SizedBox(height: 10),
        CustomButton(
          label: 'Cancel overdue errand',
          icon: Icons.cancel_outlined,
          outlined: true,
          color: AppColors.danger,
          isLoading: _busy,
          onPressed: _cancelOverdue,
        ),
      ]);
    } else {
      children.addAll([
        Text(
          e.purchaseRecorded
              ? 'Items were already bought, so cancelling needs both of you to '
                    'agree.'
              : !_runner && e.isOverdue
              ? 'You can cancel on your own after ${fmtDateTime(graceEnd)} '
                    'if nothing is bought by then, or ask the runner now.'
              : 'Need to stop? Ask the $_otherRole to cancel with you.',
          style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
        const SizedBox(height: 10),
        CustomButton(
          label: 'Request cancellation',
          icon: Icons.cancel_outlined,
          outlined: true,
          isLoading: _busy,
          onPressed: _request,
        ),
      ]);
    }

    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Problem with this errand?',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }
}

/// A cancelled errand: why, and what to do next (repost for the requester,
/// back to the feed for the runner).
class CancelledErrandCard extends StatelessWidget {
  final ErrandModel errand;
  final String uid;
  final StudentModel? student;
  const CancelledErrandCard({
    super.key,
    required this.errand,
    required this.uid,
    this.student,
  });

  @override
  Widget build(BuildContext context) {
    final e = errand;
    final requester = e.requesterId == uid;
    final who = e.cancelledBy == null
        ? ''
        : e.cancelledBy == uid
        ? ' by you'
        : e.cancelledBy == e.requesterId
        ? ' by the requester'
        : ' by the runner';
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InfoBox.text(
            'Cancelled$who'
            '${e.cancelledAt == null ? '' : ' on ${fmtDateTime(e.cancelledAt!)}'}'
            '${e.cancelReason.isEmpty ? '.' : '. ${e.cancelReason}'}',
            icon: Icons.block_rounded,
          ),
          const SizedBox(height: 12),
          if (requester && e.repostedAs != null)
            CustomButton(
              label: 'View the reposted errand',
              icon: Icons.open_in_new_rounded,
              outlined: true,
              onPressed: () => openErrand(context, e.repostedAs!),
            )
          else if (requester && student != null && !e.archived)
            CustomButton(
              label: 'Repost errand',
              icon: Icons.replay_rounded,
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) =>
                      PostErrandScreen(student: student!, repostOf: e),
                ),
              ),
            )
          else if (!requester)
            CustomButton(
              label: 'Back to runner feed',
              icon: Icons.bolt_rounded,
              onPressed: () => openRunnerFeed(context),
            ),
        ],
      ),
    );
  }
}

/// "Remove from my list" / "Restore" for a finished errand. Only this
/// person's lists change; the errand and its history stay.
class HideErrandTile extends StatefulWidget {
  final ErrandModel errand;
  final String uid;
  const HideErrandTile({super.key, required this.errand, required this.uid});

  @override
  State<HideErrandTile> createState() => _HideErrandTileState();
}

class _HideErrandTileState extends State<HideErrandTile> {
  bool _busy = false;

  Future<void> _toggle() async {
    final e = widget.errand;
    final hide = !e.hiddenFor(widget.uid);
    if (hide) {
      final ok = await confirmDialog(
        context,
        title: 'Remove ${e.number} from your list?',
        message:
            'It moves to the Archived tab in Errands. Nothing is deleted and '
            'you can restore it anytime.',
        confirm: 'Remove from list',
        cancel: 'Keep it',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await FirestoreService.instance.setHidden(e.id, widget.uid, hidden: hide);
      if (mounted) {
        showMsg(
          context,
          hide
              ? '${e.number} moved to Archived.'
              : '${e.number} is back in your list.',
        );
      }
    } catch (err) {
      if (mounted) showMsg(context, errText(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hidden = widget.errand.hiddenFor(widget.uid);
    return CardBox(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: ListTile(
        enabled: !_busy,
        leading: Icon(
          hidden ? Icons.unarchive_outlined : Icons.archive_outlined,
          color: AppColors.textMuted,
        ),
        title: Text(hidden ? 'Restore to my list' : 'Remove from my list'),
        subtitle: Text(
          hidden
              ? 'Archived: only hidden from your lists.'
              : 'Archive it. Nothing is deleted.',
        ),
        onTap: _toggle,
      ),
    );
  }
}
