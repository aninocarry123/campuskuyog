import 'package:flutter/material.dart';

import '../models/hours_conversion.dart';
import '../models/hours_submission.dart';
import '../utils/app_colors.dart';
import '../utils/ui.dart';

/// The processing history of one community service submission:
/// Submitted -> USG/OSA validation (approved or rejected) -> Settled
/// (official school processing confirmed). Steps not reached yet are grey.
class SubmissionTimeline extends StatelessWidget {
  final SubmissionStatus status;
  final int submittedAt;
  final int? reviewedAt;
  final String remarks;
  final int? settledAt;
  final String settlementRemark;

  /// Where the points went when rejected.
  final String rejectedNote;

  /// First step's title ("Submitted" or "Converted").
  final String startLabel;

  SubmissionTimeline(HoursSubmission sub, {super.key})
    : status = sub.status,
      submittedAt = sub.submittedAt,
      reviewedAt = sub.reviewedAt,
      remarks = sub.remarks,
      settledAt = sub.settledAt,
      settlementRemark = sub.settlementRemark,
      rejectedNote = 'Points returned to the requester',
      startLabel = 'Submitted';

  SubmissionTimeline.conversion(HoursConversion c, {super.key})
    : status = c.status,
      submittedAt = c.createdAt,
      reviewedAt = c.reviewedAt,
      remarks = c.remarks,
      settledAt = c.settledAt,
      settlementRemark = c.settlementRemark,
      rejectedNote = 'Points returned to your earned balance',
      startLabel = 'Converted and sent to USG/OSA';

  @override
  Widget build(BuildContext context) {
    final st = status;
    final decided = st != SubmissionStatus.pending;
    final rejected = st == SubmissionStatus.rejected;
    final settled = st == SubmissionStatus.settled;
    final steps = <_Step>[
      _Step(
        startLabel,
        fmtDateTime(submittedAt),
        done: true,
        color: AppColors.primary,
        icon: Icons.upload_rounded,
      ),
      if (!decided)
        const _Step(
          'Waiting for USG/OSA validation',
          '',
          done: false,
          color: AppColors.warning,
          icon: Icons.hourglass_top_rounded,
          current: true,
        )
      else
        _Step(
          rejected ? 'Rejected by USG/OSA' : 'Approved by USG/OSA',
          [
            if (reviewedAt != null) fmtDateTime(reviewedAt!),
            if (remarks.isNotEmpty) 'Remarks: $remarks',
            if (rejected) rejectedNote,
          ].join('\n'),
          done: true,
          color: rejected ? AppColors.danger : AppColors.success,
          icon: rejected ? Icons.block_rounded : Icons.verified_rounded,
        ),
      if (!rejected)
        settled
            ? _Step(
                'Settled: official school processing completed',
                [
                  if (settledAt != null) fmtDateTime(settledAt!),
                  if (settlementRemark.isNotEmpty) 'Remark: $settlementRemark',
                ].join('\n'),
                done: true,
                color: AppColors.primary,
                icon: Icons.task_alt_rounded,
              )
            : _Step(
                'Settlement',
                decided
                    ? 'Waiting for official school processing'
                    : 'After approval',
                done: false,
                color: AppColors.textMuted,
                icon: Icons.account_balance_outlined,
                current: decided,
              ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, s) in steps.indexed) _row(s, i == steps.length - 1),
      ],
    );
  }

  Widget _row(_Step s, bool last) => IntrinsicHeight(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Column(
          children: [
            Container(
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: s.done || s.current
                    ? s.color.withAlpha(30)
                    : AppColors.border.withAlpha(80),
              ),
              child: Icon(
                s.icon,
                size: 15,
                color: s.done || s.current ? s.color : AppColors.textMuted,
              ),
            ),
            if (!last)
              Expanded(
                child: Container(
                  width: 2,
                  margin: const EdgeInsets.symmetric(vertical: 2),
                  color: s.done ? s.color.withAlpha(90) : AppColors.border,
                ),
              ),
          ],
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Padding(
            padding: EdgeInsets.only(top: 3, bottom: last ? 0 : 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.title,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: s.done || s.current
                        ? AppColors.text
                        : AppColors.textMuted,
                  ),
                ),
                if (s.detail.isNotEmpty)
                  Text(
                    s.detail,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textMuted,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _Step {
  final String title;
  final String detail;
  final bool done;
  final bool current;
  final Color color;
  final IconData icon;
  const _Step(
    this.title,
    this.detail, {
    required this.done,
    required this.color,
    required this.icon,
    this.current = false,
  });
}
