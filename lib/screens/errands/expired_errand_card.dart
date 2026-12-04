import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/student_model.dart';
import '../../services/firestore_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../student/post_errand_screen.dart';
import 'errand_actions.dart';

/// What a requester sees on an errand nobody accepted in time: why it
/// expired, and three ways forward (renew, repost, cancel). An expired
/// errand never blocks the account: posting, browsing and everything else
/// keep working.
class ExpiredErrandCard extends StatefulWidget {
  final ErrandModel errand;
  final StudentModel? student;
  const ExpiredErrandCard({super.key, required this.errand, this.student});

  @override
  State<ExpiredErrandCard> createState() => _ExpiredErrandCardState();
}

class _ExpiredErrandCardState extends State<ExpiredErrandCard> {
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Past its deadline but not marked yet (the scheduled job runs every
    // 10 minutes): mark it now so the record matches what the user sees.
    if (widget.errand.status == AppConstants.statusPosted) {
      FirestoreService.instance
          .markExpired(widget.errand)
          .catchError((Object _) {});
    }
  }

  Future<void> _run(Future<void> Function() job) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await job();
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _renew() async {
    final e = widget.errand;
    final minutes = await showDialog<int>(
      context: context,
      builder: (_) => _RenewDialog(errand: e),
    );
    if (minutes == null || !mounted) return;
    await _run(() async {
      await FirestoreService.instance.renewErrand(e.id, minutes: minutes);
      if (mounted) {
        showMsg(
          context,
          '${e.number} is open to runners again for ${limitLabel(minutes)}.',
        );
      }
    });
  }

  Future<void> _repost() async {
    final e = widget.errand;
    final s = widget.student;
    if (s == null) return;
    await _run(() async {
      // The original must be marked expired before it can be linked.
      await FirestoreService.instance.markExpired(e);
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => PostErrandScreen(student: s, repostOf: e),
        ),
      );
    });
  }

  Future<void> _cancel() async {
    final e = widget.errand;
    final ok = await confirmDialog(
      context,
      title: 'Cancel ${e.number}?',
      message:
          'It stays in your history as Cancelled and cannot be renewed '
          'afterwards. You can still post new errands anytime.',
      confirm: 'Cancel errand',
      cancel: 'Keep it',
      danger: true,
    );
    if (!ok || !mounted) return;
    await _run(() async {
      await FirestoreService.instance.markExpired(e);
      await FirestoreService.instance.cancelErrand(
        e.id,
        reason: 'Expired without a runner',
        by: e.requesterId,
      );
      if (mounted) showMsg(context, '${e.number} was cancelled.');
    });
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.errand;
    final left = AppConstants.maxRenewals - e.renewCount;
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(
                  color: AppColors.warningLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.timer_off_outlined,
                  color: Color(0xFFB45309),
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'This errand expired',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Deadline passed ${fmtDateTime(e.deadline)}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Text(
            'No runner accepted it before the deadline. Choose what to do '
            'next. Your other errands and your account are not affected.',
            style: TextStyle(fontSize: 13.5, height: 1.45),
          ),
          const SizedBox(height: 16),
          if (e.repostedAs != null) ...[
            InfoBox.text(
              'You reposted this as a new errand.',
              tone: InfoTone.success,
            ),
            CustomButton(
              label: 'View the new errand',
              icon: Icons.open_in_new_rounded,
              outlined: true,
              onPressed: () => openErrand(context, e.repostedAs!),
            ),
          ] else ...[
            if (e.canRenew) ...[
              CustomButton(
                label: 'Renew errand',
                icon: Icons.refresh_rounded,
                isLoading: _busy,
                onPressed: _busy ? null : _renew,
              ),
              const SizedBox(height: 6),
              Text(
                'Opens it to runners again with a new time limit. '
                '$left renewal${left == 1 ? '' : 's'} left.',
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMuted,
                ),
              ),
            ] else
              InfoBox.text(
                'This errand was renewed ${AppConstants.maxRenewals} times. '
                'Repost it as a new errand instead.',
              ),
            const SizedBox(height: 12),
            CustomButton(
              label: 'Repost as new errand',
              icon: Icons.content_copy_rounded,
              outlined: true,
              onPressed: _busy || widget.student == null ? null : _repost,
            ),
            const SizedBox(height: 6),
            const Text(
              'Starts a new errand from these details. It gets a new ID and '
              'needs USG/OSA approval again.',
              style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
            const SizedBox(height: 12),
            CustomButton(
              label: 'Cancel errand',
              icon: Icons.close_rounded,
              outlined: true,
              color: AppColors.danger,
              onPressed: _busy ? null : _cancel,
            ),
          ],
        ],
      ),
    );
  }
}

/// Picks the new time limit for a renewal.
class _RenewDialog extends StatefulWidget {
  final ErrandModel errand;
  const _RenewDialog({required this.errand});

  @override
  State<_RenewDialog> createState() => _RenewDialogState();
}

class _RenewDialogState extends State<_RenewDialog> {
  late int _minutes = AppConstants.timeLimits.contains(
        widget.errand.timeLimitMinutes,
      )
      ? widget.errand.timeLimitMinutes
      : 30;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Renew ${widget.errand.number}?'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Runners can accept it again until the new deadline. The details '
          'and reward stay the same.',
        ),
        const SizedBox(height: 14),
        const Text(
          'New time limit',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in AppConstants.timeLimits)
              ChoiceChip(
                label: Text(limitLabel(m)),
                selected: _minutes == m,
                onSelected: (_) => setState(() => _minutes = m),
              ),
          ],
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Not now'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _minutes),
        child: Text('Renew for ${limitLabel(_minutes)}'),
      ),
    ],
  );
}
