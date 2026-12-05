import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/student_model.dart';
import '../../services/auth_service.dart';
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
///   declines within [AppConstants.cancelResponseMinutes] minutes. No
///   answer, or money already spent: USG/OSA reviews it and decides
///   ([AdminCancelReviewCard]).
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
      _notifyOther(notifyTitle, notifyBody);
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
          'The $_otherRole has ${AppConstants.cancelResponseMinutes} minutes '
          'to answer. If they do not, USG/OSA reviews it. Money already '
          'spent is settled by USG/OSA after a cancellation.',
      confirm: 'Send request',
    );
    if (r == null || !mounted) return;
    await _run(
      () => FirestoreService.instance.requestCancel(e.id, widget.uid, r),
      done: 'Request sent. The $_otherRole will be asked to approve.',
      notifyTitle: 'Cancellation requested for ${e.number}',
      notifyBody:
          'Reason: $r. Please approve or decline within '
          '${AppConstants.cancelResponseMinutes} minutes, or USG/OSA will '
          'review it.',
    );
  }

  Future<void> _answer({required bool approve}) async {
    if (approve) {
      final ok = await confirmDialog(
        context,
        title: e.purchaseRecorded
            ? 'Agree to cancel?'
            : 'Approve cancellation?',
        message: e.purchaseRecorded
            ? 'The delivery of ${e.number} is cancelled now and the runner '
                  'is free for other errands. The ₱${e.actualCost ?? 0} '
                  'already spent stays on record and USG/OSA settle it '
                  'separately, after checking the receipt.'
            : '${e.number} will be cancelled for both of you. This cannot be '
                  'undone.',
        confirm: e.purchaseRecorded
            ? 'Agree to cancel'
            : 'Approve cancellation',
        cancel: 'Not yet',
        danger: true,
      );
      if (!ok || !mounted) return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await FirestoreService.instance.answerCancel(
        e.id,
        widget.uid,
        approve: approve,
      );
      final (done, title, body) = switch (r) {
        CancelAnswer.cancelled => (
          '${e.number} was cancelled.',
          '${e.number} was cancelled',
          'Your cancellation request was approved.',
        ),
        CancelAnswer.cancelledExpensePending => (
          '${e.number} was cancelled. USG/OSA will settle the ₱'
              '${e.actualCost ?? 0} spent.',
          '${e.number} was cancelled',
          'The $_otherRole agreed to cancel. The delivery is over; USG/OSA '
              'will settle the ₱${e.actualCost ?? 0} already spent.',
        ),
        CancelAnswer.withdrawn => (
          'Request withdrawn.',
          'Cancellation request withdrawn',
          '${e.number} continues as planned.',
        ),
        CancelAnswer.declined => (
          'Request declined. The errand continues.',
          'Cancellation declined',
          'The $_otherRole wants to continue ${e.number}. If you cannot, '
              'raise a dispute.',
        ),
      };
      _notifyOther(title, body);
      if (mounted) showMsg(context, done);
    } catch (err) {
      if (mounted) showMsg(context, errText(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _finishAgreed() => _run(
    () => FirestoreService.instance.finishAgreedCancel(e.id, widget.uid),
    done:
        '${e.number} was cancelled. USG/OSA will settle the ₱'
        '${e.actualCost ?? 0} spent.',
    notifyTitle: '${e.number} was cancelled',
    notifyBody:
        'The cancellation you both agreed to is done. USG/OSA will settle '
        'the ₱${e.actualCost ?? 0} already spent.',
  );

  void _notifyOther(String title, String body) => SocialService.instance.notify(
    toUid: _other,
    fromUid: widget.uid,
    type: 'system',
    title: title,
    body: body,
    errandId: e.id,
  );

  Future<void> _escalate() => _run(
    () => FirestoreService.instance.escalateCancel(e.id, widget.uid),
    done: 'Sent to USG/OSA. They will review it and contact you both.',
    notifyTitle: 'Cancellation sent to USG/OSA · ${e.number}',
    notifyBody:
        'The cancellation request was not answered within '
        '${AppConstants.cancelResponseMinutes} minutes, so USG/OSA will '
        'review it.',
  );

  /// The request and where it stands: waiting for an answer (with the
  /// deadline), or with USG/OSA.
  List<Widget> _requestSection() {
    final mine = e.cancelRequestedBy == widget.uid;
    final replyBy = e.cancelReplyBy;
    final out = <Widget>[
      InfoBox.text(
        mine
            ? 'You asked to cancel: "${e.cancelRequestReason}".'
            : 'The $_otherRole asked to cancel: "${e.cancelRequestReason}".',
        tone: InfoTone.warning,
        icon: Icons.help_outline_rounded,
      ),
      const SizedBox(height: 12),
    ];
    if (e.agreedAwaitingFinish) {
      final mayFinish = {
        e.cancelRequestedBy,
        e.cancelAgreedBy,
      }.contains(widget.uid);
      out.addAll([
        InfoBox.text(
          'Both of you agreed to cancel. Finish the cancellation to end the '
          'delivery now; the ₱${e.actualCost ?? 0} already spent stays on '
          'record and USG/OSA settle it separately.',
          icon: Icons.support_agent_rounded,
        ),
        const SizedBox(height: 12),
        if (mayFinish)
          CustomButton(
            label: 'Finish cancellation',
            icon: Icons.check_rounded,
            color: AppColors.danger,
            isLoading: _busy,
            onPressed: _finishAgreed,
          ),
      ]);
      return out;
    }
    if (e.isEscalated) {
      final agreed = e.cancelEscalation == 'agreed_after_purchase';
      out.addAll([
        InfoBox.text(
          '${agreed ? 'Both of you agreed to cancel, but money was already spent.' : 'No answer within ${AppConstants.cancelResponseMinutes} minutes.'} '
          'USG/OSA is reviewing it since ${fmtDateTime(e.cancelEscalatedAt!)}'
          '${e.purchaseRecorded ? ' and will check the cost and receipt' : ''}. '
          'Nothing is cancelled until they decide; you both get a '
          'notification.',
          icon: Icons.support_agent_rounded,
        ),
        const SizedBox(height: 12),
      ]);
      if (mine) {
        out.add(
          CustomButton(
            label: 'Withdraw request',
            outlined: true,
            isLoading: _busy,
            onPressed: () => _answer(approve: false),
          ),
        );
      }
      return out;
    }
    if (replyBy != null) {
      out.addAll([
        Text(
          e.canEscalateCancel
              ? 'No answer by ${fmtDateTime(replyBy)}. Send it to USG/OSA so '
                    'they can settle it.'
              : mine
              ? 'The $_otherRole has until ${fmtDateTime(replyBy)} to answer. '
                    'If they do not, USG/OSA takes over.'
              : 'Please answer by ${fmtDateTime(replyBy)}. After that, '
                    'USG/OSA takes over.',
          style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
        const SizedBox(height: 10),
      ]);
    }
    if (e.canEscalateCancel) {
      out.addAll([
        CustomButton(
          label: 'Send to USG/OSA',
          icon: Icons.support_agent_rounded,
          isLoading: _busy,
          onPressed: _escalate,
        ),
        const SizedBox(height: 10),
      ]);
    }
    if (mine) {
      out.add(
        CustomButton(
          label: 'Withdraw request',
          outlined: true,
          onPressed: _busy ? null : () => _answer(approve: false),
        ),
      );
    } else {
      out.addAll([
        CustomButton(
          label: e.purchaseRecorded
              ? 'Agree to cancel'
              : 'Approve cancellation',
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
    return out;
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
      children.addAll(_requestSection());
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
              ? 'Money was already spent. If you both agree to cancel, the '
                    'delivery ends at once and USG/OSA settle the expense.'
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

/// Shows [child] only to USG/OSA admins.
class AdminOnly extends StatelessWidget {
  final String uid;
  final Widget child;
  const AdminOnly({super.key, required this.uid, required this.child});

  @override
  Widget build(BuildContext context) => uid.isEmpty
      ? const SizedBox.shrink()
      : StreamBuilder<bool>(
          stream: AuthService.instance.watchIsAdmin(uid),
          builder: (_, snap) =>
              snap.data == true ? child : const SizedBox.shrink(),
        );
}

/// USG/OSA view of an overdue errand or a cancellation request: who asked,
/// why and when, the money involved, and, once the case was sent to them,
/// the decision (cancel / continue / completed) with a note both students
/// see. Every decision is written with an audit entry.
class AdminCancelReviewCard extends StatefulWidget {
  final ErrandModel errand;
  final String adminUid;
  const AdminCancelReviewCard({
    super.key,
    required this.errand,
    required this.adminUid,
  });

  @override
  State<AdminCancelReviewCard> createState() => _AdminCancelReviewCardState();
}

class _AdminCancelReviewCardState extends State<AdminCancelReviewCard> {
  bool _busy = false;

  ErrandModel get e => widget.errand;

  String _who(String? uid) => uid == null
      ? '—'
      : uid == 'system'
      ? 'Automatic (no answer in time)'
      : uid == e.requesterId
      ? 'Requester'
      : uid == e.runnerId
      ? 'Runner'
      : 'Someone else';

  Future<void> _decide(String outcome) async {
    final (title, confirm, message) = switch (outcome) {
      'cancelled' => (
        'Cancel ${e.number}?',
        'Cancel errand',
        e.purchaseRecorded
            ? 'The runner spent ₱${e.actualCost ?? 0}. Write how it is settled '
                  '(e.g. "Requester pays ₱${e.actualCost ?? 0} for the items '
                  'in cash"). The runner is freed and the requester can repost.'
            : 'The runner is freed and the requester can repost.',
      ),
      'completed' => (
        'Mark ${e.number} completed?',
        'Mark completed',
        'Use this when the items were delivered. The requester is then '
            'asked to pay the item cost and reward.',
      ),
      _ => (
        'Keep ${e.number} going?',
        'Continue errand',
        'The request is closed and the runner continues the errand.',
      ),
    };
    final note = await promptText(
      context,
      title: title,
      hint: 'Decision note (both students see this)',
      message: message,
      confirm: confirm,
      danger: outcome == 'cancelled',
    );
    if (note == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await FirestoreService.instance.resolveCancel(
        e.id,
        adminId: widget.adminUid,
        outcome: outcome,
        note: note,
      );
      final (t, b) = switch (outcome) {
        'cancelled' => (
          '${e.number} was cancelled by USG/OSA',
          'Decision: $note',
        ),
        'completed' => (
          '${e.number} was marked completed by USG/OSA',
          'Decision: $note',
        ),
        _ => ('${e.number} continues', 'USG/OSA decided: $note'),
      };
      for (final to in [e.requesterId, e.runnerId ?? '']) {
        SocialService.instance.notify(
          toUid: to,
          fromUid: widget.adminUid,
          type: 'system',
          title: t,
          body: b,
          errandId: e.id,
        );
      }
      if (mounted) showMsg(context, 'Decision saved. Both students were told.');
    } catch (err) {
      if (mounted) showMsg(context, errText(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[
      if (e.isOverdue)
        KeyValueRow('Deadline', '${fmtDateTime(e.deadline)} (overdue)'),
      if (e.hasCancelRequest) ...[
        KeyValueRow('Asked by', _who(e.cancelRequestedBy)),
        KeyValueRow('Reason', e.cancelRequestReason),
        if (e.cancelRequestedAt != null)
          KeyValueRow('Asked at', fmtDateTime(e.cancelRequestedAt!)),
        if (e.cancelReplyBy != null)
          KeyValueRow('Answer due', fmtDateTime(e.cancelReplyBy!)),
      ],
      if (e.isEscalated) ...[
        KeyValueRow(
          'Sent to USG/OSA',
          '${fmtDateTime(e.cancelEscalatedAt!)} · '
              '${e.cancelEscalation == 'agreed_after_purchase' ? 'both agreed, money spent' : 'no answer'}',
        ),
        KeyValueRow('Sent by', _who(e.cancelEscalatedBy)),
      ],
      KeyValueRow('Spending limit', '₱${e.spendLimit}'),
      KeyValueRow(
        'Actual cost',
        e.actualCost == null ? 'Not recorded' : '₱${e.actualCost}',
        bold: e.actualCost != null,
      ),
      KeyValueRow('Receipt', e.hasReceipt ? 'Uploaded (see below)' : 'None'),
      if (e.cancelResolution != null && e.cancelResolutionNote.isNotEmpty)
        KeyValueRow(
          'Last decision',
          '${e.cancelResolution}: ${e.cancelResolutionNote}',
        ),
    ];
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'USG/OSA review',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 10),
          ...rows,
          const SizedBox(height: 12),
          if (!e.isEscalated)
            InfoBox.text(
              e.hasCancelRequest
                  ? 'Waiting for the other student to answer. If they do not '
                        'by the due time, the case comes to you here.'
                  : 'Overdue, no cancellation request yet. Both students '
                        'were notified and can ask to cancel.',
              icon: Icons.hourglass_top_rounded,
            )
          else ...[
            CustomButton(
              label: 'Cancel errand',
              icon: Icons.cancel_outlined,
              color: AppColors.danger,
              isLoading: _busy,
              onPressed: () => _decide('cancelled'),
            ),
            const SizedBox(height: 10),
            CustomButton(
              label: 'Continue errand',
              outlined: true,
              onPressed: _busy ? null : () => _decide('continue'),
            ),
            const SizedBox(height: 10),
            CustomButton(
              label: 'Mark completed (delivered)',
              outlined: true,
              onPressed: _busy ? null : () => _decide('completed'),
            ),
          ],
        ],
      ),
    );
  }
}

/// USG/OSA settles money spent on an errand cancelled by agreement: the
/// cost and receipt (shown on the page) are checked, and the note says who
/// pays whom. The delivery is already cancelled; this only closes the
/// expense. Written with an audit entry; both students are told.
class AdminSettlementCard extends StatefulWidget {
  final ErrandModel errand;
  final String adminUid;
  const AdminSettlementCard({
    super.key,
    required this.errand,
    required this.adminUid,
  });

  @override
  State<AdminSettlementCard> createState() => _AdminSettlementCardState();
}

class _AdminSettlementCardState extends State<AdminSettlementCard> {
  bool _busy = false;

  Future<void> _settle() async {
    final e = widget.errand;
    final note = await promptText(
      context,
      title: 'Settle ₱${e.actualCost ?? 0} for ${e.number}?',
      hint: 'How is it settled? (both students see this)',
      message:
          'For example: "Requester pays the runner ₱${e.actualCost ?? 0} in '
          'cash for the items." Check the receipt first.',
      confirm: 'Record settlement',
    );
    if (note == null || !mounted) return;
    setState(() => _busy = true);
    try {
      await FirestoreService.instance.settleExpense(
        e.id,
        adminId: widget.adminUid,
        note: note,
      );
      for (final to in [e.requesterId, e.runnerId ?? '']) {
        SocialService.instance.notify(
          toUid: to,
          fromUid: widget.adminUid,
          type: 'system',
          title: 'Expense settled · ${e.number}',
          body: 'USG/OSA: $note',
          errandId: e.id,
        );
      }
      if (mounted) {
        showMsg(context, 'Settlement saved. Both students were told.');
      }
    } catch (err) {
      if (mounted) showMsg(context, errText(err));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.errand;
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'USG/OSA · expense settlement',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 10),
          KeyValueRow('Actual cost', '₱${e.actualCost ?? 0}', bold: true),
          KeyValueRow('Spending limit', '₱${e.spendLimit}'),
          KeyValueRow(
            'Receipt',
            e.hasReceipt ? 'Uploaded (see below)' : 'None',
          ),
          KeyValueRow('Cancelled', e.cancelReason),
          if (e.settlementRequestedAt != null)
            KeyValueRow('Waiting since', fmtDateTime(e.settlementRequestedAt!)),
          if (!e.settlementPending) KeyValueRow('Settled', e.settlementNote),
          const SizedBox(height: 12),
          if (e.settlementPending)
            CustomButton(
              label: 'Record settlement',
              icon: Icons.receipt_long_rounded,
              isLoading: _busy,
              onPressed: _settle,
            ),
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
        : e.cancelledByAdmin
        ? ' by USG/OSA'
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
          if (e.settlementStatus != null) ...[
            const SizedBox(height: 12),
            InfoBox.text(
              e.settlementPending
                  ? 'Expense ₱${e.actualCost ?? 0}: USG/OSA is checking the '
                        'receipt and will record how it is settled.'
                  : 'Expense ₱${e.actualCost ?? 0} settled by USG/OSA'
                        '${e.settledAt == null ? '' : ' on ${fmtDateTime(e.settledAt!)}'}'
                        ': ${e.settlementNote}',
              tone: e.settlementPending ? InfoTone.warning : InfoTone.success,
              icon: Icons.receipt_long_rounded,
            ),
          ],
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
