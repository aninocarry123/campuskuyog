import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/student_model.dart';
import '../../models/transaction_model.dart';
import '../../services/firestore_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_textfield.dart';
import '../../widgets/guide.dart';

class RunnerTab extends StatefulWidget {
  final StudentModel student;
  const RunnerTab({super.key, required this.student});
  @override
  State<RunnerTab> createState() => _RunnerTabState();
}

class _RunnerTabState extends State<RunnerTab> {
  final Set<String> _declined = {};

  @override
  Widget build(BuildContext context) {
    final fs = FirestoreService.instance;
    final uid = widget.student.uid;

    return StreamBuilder<List<ErrandModel>>(
      stream: fs.watchMyRuns(uid),
      builder: (context, runSnap) {
        final runs = (runSnap.data ?? []).where((e) => !e.archived).toList();
        final busy = runs.any(
          (e) =>
              e.status == AppConstants.statusAccepted ||
              e.status == AppConstants.statusHandedOff,
        );

        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            const Heading(
              tag: 'Runner',
              title: 'Request feed',
              subtitle: 'Help a fellow student and earn service hours.',
            ),
            const GuideCard(),
            for (final e in runs)
              if (e.status == AppConstants.statusAccepted)
                _HandoffCard(errand: e)
              else if (e.status == AppConstants.statusHandedOff)
                InfoBox.text(
                  '${e.number}: hand-off confirmed. Waiting for the requester to pay.',
                  tone: InfoTone.warning,
                  icon: Icons.hourglass_top_rounded,
                )
              else if (e.status == AppConstants.statusPaid)
                _LogHoursCard(errand: e)
              else if (e.status == AppConstants.statusHoursPending)
                InfoBox.text(
                  '${e.number}: your service-hours log is waiting for USG/OSA admin validation.',
                  tone: InfoTone.warning,
                  icon: Icons.hourglass_top_rounded,
                ),
            if (busy)
              InfoBox.text('Finish your current errand to see new requests.')
            else
              _Feed(
                uid: uid,
                declined: _declined,
                onDecline: (id) => setState(() => _declined.add(id)),
              ),
          ],
        );
      },
    );
  }
}

class _Feed extends StatelessWidget {
  final String uid;
  final Set<String> declined;
  final ValueChanged<String> onDecline;
  const _Feed({
    required this.uid,
    required this.declined,
    required this.onDecline,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<ErrandModel>>(
      stream: FirestoreService.instance.watchOpenErrands(),
      builder: (context, snap) {
        if (snap.hasError) return Text(errText(snap.error!));
        if (!snap.hasData) {
          return const Padding(padding: EdgeInsets.all(30), child: Loading());
        }
        final list = snap.data!
            .where((e) => e.requesterId != uid && !declined.contains(e.id))
            .toList();
        final urgent = list
            .where((e) => e.urgency == AppConstants.urgencyVery)
            .firstOrNull;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Sorted by priority: urgency first, then shortest time limit. '
              'Tap Accept to take an errand. Decline only hides it from your list.',
              style: TextStyle(
                fontSize: 12.5,
                color: AppColors.textMuted,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            if (urgent != null)
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  gradient: AppColors.gradient,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.notifications_active_rounded,
                      color: Colors.white,
                      size: 26,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Push alert',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Very urgent errand request nearby. Time limit: ${limitLabel(urgent.timeLimitMinutes)}.',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            if (list.isEmpty)
              const CardBox(
                child: EmptyState(
                  icon: Icons.inbox_outlined,
                  title: 'No open errands',
                  message: 'New requests from other students will appear here.',
                ),
              ),
            for (final e in list)
              _FeedCard(errand: e, uid: uid, onDecline: onDecline),
          ],
        );
      },
    );
  }
}

class _FeedCard extends StatefulWidget {
  final ErrandModel errand;
  final String uid;
  final ValueChanged<String> onDecline;
  const _FeedCard({
    required this.errand,
    required this.uid,
    required this.onDecline,
  });
  @override
  State<_FeedCard> createState() => _FeedCardState();
}

class _FeedCardState extends State<_FeedCard> {
  bool _busy = false;

  Future<void> _accept() async {
    setState(() => _busy = true);
    try {
      await FirestoreService.instance.acceptErrand(
        widget.errand.id,
        widget.uid,
      );
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBadge(categoryIcon(e.category), size: 46),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.category,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Pill(
                      '${urgencyLabel(e.urgency)} · ${limitLabel(e.timeLimitMinutes)}',
                      urgencyColor(e.urgency),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  const Text(
                    'You earn',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  Text(
                    '₱${e.serviceFee}',
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: AppColors.success,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(e.details, style: const TextStyle(fontSize: 14, height: 1.4)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Item cost ₱${e.itemCost}',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              Countdown(endMillis: e.createdAt + e.timeLimitMinutes * 60000),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: CustomButton(
                  label: 'Decline',
                  outlined: true,
                  color: AppColors.danger,
                  onPressed: _busy ? null : () => widget.onDecline(e.id),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: CustomButton(
                  label: 'Accept',
                  color: AppColors.success,
                  isLoading: _busy,
                  onPressed: _accept,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HandoffCard extends StatefulWidget {
  final ErrandModel errand;
  const _HandoffCard({required this.errand});
  @override
  State<_HandoffCard> createState() => _HandoffCardState();
}

class _HandoffCardState extends State<_HandoffCard> {
  final _pin = TextEditingController();
  bool _loading = false;

  Future<void> _confirm() async {
    setState(() => _loading = true);
    try {
      await FirestoreService.instance.confirmHandoff(
        widget.errand.id,
        _pin.text,
      );
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.errand;
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconBadge(
                Icons.handshake_outlined,
                color: AppColors.success,
                size: 44,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hand-off · ${e.number}',
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      e.category,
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
          const SizedBox(height: 12),
          Text(e.details, style: const TextStyle(fontSize: 14, height: 1.4)),
          const SizedBox(height: 12),
          InfoBox.text(
            'Meet the requester. Ask them to show their QR code or read out the '
            '6-digit PIN from their Request tab, then type it below.',
          ),
          CustomTextField(
            label: 'Requester PIN',
            controller: _pin,
            hint: '6 digits',
            prefixIcon: Icons.pin_outlined,
            keyboardType: TextInputType.number,
            maxLength: 6,
          ),
          CustomButton(
            label: 'Confirm code',
            icon: Icons.check_rounded,
            isLoading: _loading,
            onPressed: _confirm,
          ),
        ],
      ),
    );
  }
}

class _LogHoursCard extends StatefulWidget {
  final ErrandModel errand;
  const _LogHoursCard({required this.errand});
  @override
  State<_LogHoursCard> createState() => _LogHoursCardState();
}

class _LogHoursCardState extends State<_LogHoursCard> {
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
  Widget build(BuildContext context) {
    return StreamBuilder<TransactionModel?>(
      stream: FirestoreService.instance.watchTransaction(widget.errand.id),
      builder: (context, snap) {
        final t = snap.data;
        if (t == null || t.pointsToRunner <= 0) return const SizedBox.shrink();
        return CardBox(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const IconBadge(
                    Icons.schedule_rounded,
                    color: AppColors.warning,
                    size: 44,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Log service hours',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          '${widget.errand.number} · ${widget.errand.category}',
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
              const SizedBox(height: 12),
              KeyValueRow('Points received', '${t.pointsToRunner}'),
              KeyValueRow(
                'Hours earned',
                fmtHours(t.hoursEarned),
                bold: true,
                valueColor: AppColors.success,
              ),
              const SizedBox(height: 12),
              CustomButton(
                label: 'Submit service hours',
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
}
