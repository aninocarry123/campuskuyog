import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/student_model.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/errand_widgets.dart';
import 'errand_details_screen.dart';

void openErrand(BuildContext context, String errandId) => Navigator.push(
  context,
  MaterialPageRoute(builder: (_) => ErrandDetailsScreen(errandId: errandId)),
);

/// Shows the full errand, asks for confirmation, then accepts it.
/// Returns true when this runner won the errand.
Future<bool> acceptWithConfirm(
  BuildContext context,
  ErrandModel e,
  StudentModel runner, {
  bool hasActiveRun = false,
}) async {
  if (!runner.isVerified) {
    showMsg(
      context,
      runner.suspended
          ? 'Your account is suspended. Contact USG/OSA.'
          : 'Verify your student ID before accepting errands.',
    );
    return false;
  }
  if (hasActiveRun) {
    showMsg(context, 'Finish your current errand before accepting another.');
    return false;
  }
  if (!e.isOpen) {
    showMsg(
      context,
      e.isExpired
          ? 'This errand expired before anyone accepted it.'
          : 'This errand is no longer open.',
    );
    return false;
  }
  final ok = await confirmDialog(
    context,
    title: 'Accept this errand?',
    message:
        'You are committing to complete it before the deadline. '
        'Cancelling after accepting may affect your rating.',
    confirm: 'Accept errand',
    body: _ErrandSummaryBox(e),
  );
  if (!ok || !context.mounted) return false;
  try {
    await FirestoreService.instance.acceptErrandOrTimeout(e.id, runner.uid);
    final accepted = ErrandModel.fromMap({
      ...e.toMap(),
      'runnerId': runner.uid,
      'status': 'accepted',
    });
    SocialService.instance.ensureChat(accepted).catchError((_) {});
    SocialService.instance.notify(
      toUid: e.requesterId,
      fromUid: runner.uid,
      type: 'accepted',
      title: 'Runner accepted your request',
      body: '${runner.firstName} accepted ${e.number}: ${e.displayTitle}.',
      errandId: e.id,
    );
    if (context.mounted) {
      showMsg(context, 'Errand accepted. Good luck!');
      openErrand(context, e.id);
    }
    return true;
  } catch (err) {
    if (context.mounted) showMsg(context, errText(err));
    return false;
  }
}

class _ErrandSummaryBox extends StatelessWidget {
  final ErrandModel e;
  const _ErrandSummaryBox(this.e);
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppColors.background,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CategoryBadge(e.category, size: 40),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                e.displayTitle,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            RewardPill(e.serviceFee),
          ],
        ),
        const SizedBox(height: 12),
        RouteLines(pickup: e.pickup, dropoff: e.dropoff, dense: true),
        const Divider(height: 22),
        if (e.details.isNotEmpty && e.details != e.title)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(e.details, style: const TextStyle(fontSize: 13)),
          ),
        KeyValueRow('Estimated item cost', '₱${e.itemCost}'),
        KeyValueRow('Max spending limit', '₱${e.spendLimit}'),
        KeyValueRow(
          'Your reward',
          '₱${e.serviceFee}',
          bold: true,
          valueColor: AppColors.success,
        ),
        KeyValueRow('Deadline', fmtDateTime(e.deadline)),
        if (e.receiptRequired)
          const Padding(
            padding: EdgeInsets.only(top: 6),
            child: Pill('Receipt photo required', AppColors.warning),
          ),
        if (e.instructions.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Note: ${e.instructions}',
            style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
        ],
      ],
    ),
  );
}
