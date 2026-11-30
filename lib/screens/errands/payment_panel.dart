import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/student_model.dart';
import '../../models/transaction_model.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';

/// Requester settles the item cost and runner reward (cash or points).
/// Points become recognition (service) hours after admin approval.
class PaymentPanel extends StatefulWidget {
  final ErrandModel errand;
  final StudentModel student;
  const PaymentPanel({super.key, required this.errand, required this.student});
  @override
  State<PaymentPanel> createState() => _PaymentPanelState();
}

class _PaymentPanelState extends State<PaymentPanel> {
  String _item = AppConstants.payCash;
  String _fee = AppConstants.payCash;
  bool _loading = false;

  int get _itemAmount => widget.errand.actualCost ?? widget.errand.itemCost;

  int get _pts =>
      (_item == AppConstants.payPoints ? _itemAmount : 0) +
      (_fee == AppConstants.payPoints ? widget.errand.serviceFee : 0);

  Future<void> _pay() async {
    if (_pts > widget.student.points) {
      showMsg(context, 'Not enough points.');
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'Confirm payment?',
      message:
          'Total ₱${_itemAmount + widget.errand.serviceFee}'
          '${_pts > 0 ? ' · $_pts points will be deducted now' : ' in cash'}.',
      confirm: 'Confirm payment',
    );
    if (!ok || !mounted) return;
    setState(() => _loading = true);
    try {
      await FirestoreService.instance.recordPayment(
        errand: widget.errand,
        itemPay: _item,
        feePay: _fee,
      );
      SocialService.instance.notify(
        toUid: widget.errand.runnerId ?? '',
        fromUid: widget.student.uid,
        type: 'payment',
        title: 'Payment recorded',
        body:
            '${widget.errand.number}: the requester settled '
            '${_pts > 0 ? 'with $_pts points' : 'in cash'}.',
        errandId: widget.errand.id,
      );
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Widget _group(
    String label,
    String hint,
    int amount,
    String value,
    ValueChanged<String> on,
  ) {
    final hrs = amount / AppConstants.pointsPerHour;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
            const Spacer(),
            Text(
              '₱$amount',
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                fontSize: 17,
                color: AppColors.primary,
              ),
            ),
          ],
        ),
        Text(
          hint,
          style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
        ),
        const SizedBox(height: 10),
        OptionTile(
          selected: value == AppConstants.payCash,
          title: 'Cash in person',
          subtitle: 'Hand the money to the runner.',
          icon: Icons.payments_outlined,
          color: AppColors.success,
          onTap: () => on(AppConstants.payCash),
        ),
        OptionTile(
          selected: value == AppConstants.payPoints,
          title: 'Points',
          subtitle:
              '$amount pts = ${fmtHours(hrs)} recognition hr for the runner',
          icon: Icons.stars_rounded,
          color: AppColors.accentDark,
          onTap: () => on(AppConstants.payPoints),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.errand;
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Settle payment',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Your points: ${widget.student.points}',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
          const SizedBox(height: 14),
          _group(
            e.actualCost != null ? 'Item cost (actual)' : 'Item cost',
            e.actualCost != null
                ? 'Recorded by the runner${e.hasReceipt ? ' with receipt' : ''}.'
                : 'What the runner paid for you.',
            _itemAmount,
            _item,
            (v) => setState(() => _item = v),
          ),
          const Divider(height: 26),
          _group(
            'Runner reward',
            "The runner's reward for doing the errand.",
            e.serviceFee,
            _fee,
            (v) => setState(() => _fee = v),
          ),
          const SizedBox(height: 6),
          InfoBox.text(
            'Total ₱${_itemAmount + e.serviceFee}. Paying $_pts points gives the runner '
            '${fmtHours(_pts / AppConstants.pointsPerHour)} recognition hour(s) '
            '(${AppConstants.pointsPerHour} points = 1 hour) after USG/OSA approval.',
            tone: InfoTone.warning,
            icon: Icons.stars_rounded,
          ),
          CustomButton(
            label: 'Confirm payment',
            icon: Icons.check_rounded,
            isLoading: _loading,
            onPressed: _pay,
          ),
        ],
      ),
    );
  }
}

/// Runner submits recognition hours after being paid in points.
class LogHoursPanel extends StatefulWidget {
  final ErrandModel errand;
  const LogHoursPanel({super.key, required this.errand});
  @override
  State<LogHoursPanel> createState() => _LogHoursPanelState();
}

class _LogHoursPanelState extends State<LogHoursPanel> {
  bool _loading = false;

  Future<void> _submit() async {
    setState(() => _loading = true);
    try {
      await FirestoreService.instance.submitHours(widget.errand.id);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<TransactionModel?>(
    stream: FirestoreService.instance.watchTransaction(widget.errand.id),
    builder: (context, snap) {
      final t = snap.data;
      if (t == null) return const SizedBox.shrink();
      if (t.pointsToRunner <= 0) {
        return InfoBox.text(
          'Paid in cash. No recognition hours to log for this errand.',
          tone: InfoTone.success,
        );
      }
      return CardBox(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Log recognition hours',
              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            KeyValueRow('Points received', '${t.pointsToRunner}'),
            KeyValueRow(
              'Hours earned',
              fmtHours(t.hoursEarned),
              bold: true,
              valueColor: AppColors.success,
            ),
            const SizedBox(height: 12),
            CustomButton(
              label: 'Submit for USG/OSA validation',
              icon: Icons.upload_rounded,
              isLoading: _loading,
              onPressed: _submit,
            ),
          ],
        ),
      );
    },
  );
}
