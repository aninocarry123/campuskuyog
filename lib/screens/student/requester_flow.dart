import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../models/errand_model.dart';
import '../../models/student_model.dart';
import '../../models/transaction_model.dart';
import '../../services/firestore_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';

/// Requester view of one errand: posted -> accepted (QR/PIN) -> pay -> done.
class RequesterFlow extends StatelessWidget {
  final String errandId;
  final StudentModel student;
  final VoidCallback onNew;
  const RequesterFlow({
    super.key,
    required this.errandId,
    required this.student,
    required this.onNew,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<ErrandModel?>(
      stream: FirestoreService.instance.watchErrand(errandId),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Loading();
        }
        final e = snap.data;
        if (e == null) {
          return Center(
            child: TextButton(
              onPressed: onNew,
              child: const Text('Errand not found. Start a new one.'),
            ),
          );
        }
        switch (e.status) {
          case AppConstants.statusPosted:
            return _Posted(errand: e, onNew: onNew);
          case AppConstants.statusAccepted:
            return _QrPin(errand: e);
          case AppConstants.statusHandedOff:
            return _PayNow(errand: e, student: student);
          default:
            return _Done(errand: e, onNew: onNew);
        }
      },
    );
  }
}

class _ErrandSummary extends StatelessWidget {
  final ErrandModel errand;
  final bool showCountdown;
  const _ErrandSummary({required this.errand, this.showCountdown = false});

  @override
  Widget build(BuildContext context) {
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(categoryIcon(errand.category), size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      errand.category,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      errand.number,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Pill(
                '${urgencyLabel(errand.urgency)} · ${limitLabel(errand.timeLimitMinutes)}',
                urgencyColor(errand.urgency),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            errand.details,
            style: const TextStyle(fontSize: 14, height: 1.4),
          ),
          const Divider(height: 24),
          KeyValueRow('Item total', '₱${errand.itemCost}'),
          KeyValueRow('Service fee', '₱${errand.serviceFee}'),
          KeyValueRow(
            'Total',
            '₱${errand.itemCost + errand.serviceFee}',
            bold: true,
            valueColor: AppColors.primary,
          ),
          if (showCountdown) ...[
            const Divider(height: 24),
            Row(
              children: [
                const Text(
                  'Time left',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 14),
                ),
                const Spacer(),
                Countdown(
                  endMillis: errand.createdAt + errand.timeLimitMinutes * 60000,
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Posted extends StatelessWidget {
  final ErrandModel errand;
  final VoidCallback onNew;
  const _Posted({required this.errand, required this.onNew});

  Future<void> _cancel(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text(
          'Cancel this request?',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: const Text(
          'Runners will no longer see it. You can post a new one anytime.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Cancel request'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await FirestoreService.instance.cancelErrand(errand.id);
    } catch (e) {
      if (context.mounted) showMsg(context, errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        const Heading(
          tag: 'Requester',
          title: 'Request posted',
          subtitle: 'Runners can now see your request.',
        ),
        StatusCard(errand.status),
        _ErrandSummary(errand: errand, showCountdown: true),
        CustomButton(
          label: 'Start a new errand',
          icon: Icons.add_rounded,
          outlined: true,
          onPressed: onNew,
        ),
        const SizedBox(height: 10),
        CustomButton(
          label: 'Cancel request',
          color: AppColors.danger,
          outlined: true,
          onPressed: () => _cancel(context),
        ),
      ],
    );
  }
}

class _QrPin extends StatelessWidget {
  final ErrandModel errand;
  const _QrPin({required this.errand});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        const Heading(
          tag: 'Requester',
          title: 'Runner accepted',
          subtitle:
              'Show this code at hand-off. It works for this errand only.',
        ),
        StatusCard(errand.status),
        CardBox(
          padding: const EdgeInsets.all(20),
          child: FutureBuilder<String?>(
            future: FirestoreService.instance.getPin(errand.id),
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Padding(
                  padding: EdgeInsets.all(30),
                  child: Loading(),
                );
              }
              final pin = snap.data!;
              return Column(
                children: [
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: AppColors.border),
                    ),
                    child: QrImageView(data: pin, size: 200),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Or read out your 6-digit PIN',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (final ch in pin.split(''))
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          width: 40,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: AppColors.primaryLight,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            ch,
                            style: const TextStyle(
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
        InfoBox.text(
          'How hand-off works:\n'
          '1. Meet the runner and receive your order.\n'
          '2. Show the QR code, or read out the 6-digit PIN.\n'
          '3. The runner types it in. Then you will be asked to pay.',
        ),
      ],
    );
  }
}

class _PayNow extends StatefulWidget {
  final ErrandModel errand;
  final StudentModel student;
  const _PayNow({required this.errand, required this.student});
  @override
  State<_PayNow> createState() => _PayNowState();
}

class _PayNowState extends State<_PayNow> {
  String _item = AppConstants.payCash;
  String _fee = AppConstants.payCash;
  bool _loading = false;

  int get _pts =>
      (_item == AppConstants.payPoints ? widget.errand.itemCost : 0) +
      (_fee == AppConstants.payPoints ? widget.errand.serviceFee : 0);

  Future<void> _pay() async {
    if (_pts > widget.student.points) {
      showMsg(context, 'Not enough points.');
      return;
    }
    setState(() => _loading = true);
    try {
      await FirestoreService.instance.recordPayment(
        errand: widget.errand,
        itemPay: _item,
        feePay: _fee,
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
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              const Spacer(),
              Text(
                '₱$amount',
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            hint,
            style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
          const SizedBox(height: 14),
          OptionTile(
            selected: value == AppConstants.payCash,
            title: 'Cash in person',
            subtitle: 'Hand the money to the runner. No service hours added.',
            icon: Icons.payments_outlined,
            color: AppColors.success,
            onTap: () => on(AppConstants.payCash),
          ),
          OptionTile(
            selected: value == AppConstants.payPoints,
            title: 'Points',
            subtitle:
                '$amount pts from your balance = ${fmtHours(hrs)} service hr for the runner',
            icon: Icons.stars_rounded,
            color: AppColors.warning,
            onTap: () => on(AppConstants.payPoints),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.errand;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        Heading(
          tag: 'Requester',
          title: 'Hand-off done. Pay now',
          subtitle: 'Your points: ${widget.student.points}',
        ),
        StatusCard(e.status),
        InfoBox.text(
          'Pay the item cost and the service fee separately, each in cash or points. '
          'Cash goes straight to the runner. Points are deducted now and become '
          'service hours for the runner once the USG/OSA admin approves.',
        ),
        _group(
          'Item cost',
          'What the runner bought or paid for you.',
          e.itemCost,
          _item,
          (v) => setState(() => _item = v),
        ),
        _group(
          'Service fee',
          "The runner's fee for doing the errand.",
          e.serviceFee,
          _fee,
          (v) => setState(() => _fee = v),
        ),
        InfoBox.text(
          'Total ₱${e.itemCost + e.serviceFee}. Paying $_pts points gives the runner '
          '${fmtHours(_pts / AppConstants.pointsPerHour)} service hour(s) '
          '(${AppConstants.pointsPerHour} points = 1 hour).',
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
    );
  }
}

class _Done extends StatelessWidget {
  final ErrandModel errand;
  final VoidCallback onNew;
  const _Done({required this.errand, required this.onNew});

  @override
  Widget build(BuildContext context) {
    final cancelled = errand.status == AppConstants.statusCancelled;
    final rejected = errand.status == AppConstants.statusRejected;
    final bad = cancelled || rejected;
    return StreamBuilder<TransactionModel?>(
      stream: FirestoreService.instance.watchTransaction(errand.id),
      builder: (context, snap) {
        final t = snap.data;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            CardBox(
              padding: const EdgeInsets.all(24),
              child: Column(
                children: [
                  IconBadge(
                    bad ? Icons.cancel_rounded : Icons.check_circle_rounded,
                    color: bad ? AppColors.danger : AppColors.success,
                    size: 64,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    cancelled
                        ? 'Request cancelled'
                        : (rejected ? 'Hours rejected' : 'All set!'),
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    statusHelp(errand.status),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 14,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 14),
                  StatusPill(errand.status),
                ],
              ),
            ),
            if (t != null)
              CardBox(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Receipt · ${errand.number}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    KeyValueRow('Item ₱${t.itemCost}', t.itemPayMethod),
                    KeyValueRow('Fee ₱${t.serviceFee}', t.feePayMethod),
                    const Divider(height: 18),
                    KeyValueRow(
                      'Total',
                      '₱${t.itemCost + t.serviceFee}',
                      bold: true,
                    ),
                    if (t.pointsToRunner > 0)
                      KeyValueRow(
                        'Runner service hours',
                        fmtHours(t.hoursEarned),
                      ),
                  ],
                ),
              ),
            CustomButton(
              label: 'Start a new errand',
              icon: Icons.add_rounded,
              onPressed: onNew,
            ),
          ],
        );
      },
    );
  }
}
