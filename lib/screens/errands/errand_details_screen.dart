import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/social_models.dart';
import '../../models/student_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/image_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/responsive.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/errand_widgets.dart';
import '../inbox/chat_screen.dart';
import 'attachment_widgets.dart';
import 'errand_exit_cards.dart';
import 'expired_errand_card.dart';
import '../qr/handoff.dart';
import '../ratings/rating_screens.dart';
import '../student/post_errand_screen.dart';
import 'payment_panel.dart';

class ErrandDetailsScreen extends StatelessWidget {
  final String errandId;
  const ErrandDetailsScreen({super.key, required this.errandId});

  @override
  Widget build(BuildContext context) {
    final uid = AuthService.instance.currentUser?.uid ?? '';
    return StreamBuilder<ErrandModel?>(
      stream: FirestoreService.instance.watchErrand(errandId),
      builder: (context, snap) {
        final e = snap.data;
        Widget body;
        if (snap.hasError) {
          body = ListView(
            padding: const EdgeInsets.all(20),
            children: [ErrorState(snap.error!)],
          );
        } else if (snap.connectionState == ConnectionState.waiting) {
          body = const Loading();
        } else if (e == null) {
          body = const Center(child: Text('This errand no longer exists.'));
        } else {
          body = StreamBuilder<StudentModel?>(
            stream: AuthService.instance.watchStudent(uid),
            builder: (context, sSnap) =>
                _Details(errand: e, me: sSnap.data, uid: uid),
          );
        }
        return AppShell(
          title: e == null ? 'Errand' : 'Errand ${e.number}',
          showBack: true,
          maxWidth: 1100,
          body: body,
        );
      },
    );
  }
}

class _Details extends StatelessWidget {
  final ErrandModel errand;
  final StudentModel? me;
  final String uid;
  const _Details({required this.errand, required this.me, required this.uid});

  bool get _isRequester => errand.requesterId == uid;
  bool get _isRunner => errand.runnerId == uid;

  @override
  Widget build(BuildContext context) {
    // The errand's documents (e.g. the file to print).
    final Widget files = _isRequester || _isRunner || uid.isEmpty
        ? ErrandAttachmentsCard(errand: errand, viewerUid: uid)
        : StreamBuilder<bool>(
            stream: AuthService.instance.watchIsAdmin(uid),
            builder: (_, s) => ErrandAttachmentsCard(
              errand: errand,
              viewerUid: uid,
              isAdmin: s.data == true,
            ),
          );
    final info = <Widget>[
      _HeaderCard(errand: errand, roleLabel: _roleLabel),
      _InfoCard(errand: errand),
      files,
      if (errand.hasReceipt)
        _isRequester || _isRunner
            ? _ReceiptCard(errandId: errand.id)
            // USG/OSA check the receipt when settling a cancellation.
            : AdminOnly(
                uid: uid,
                child: _ReceiptCard(errandId: errand.id),
              ),
      const SectionLabel('Progress'),
      CardBox(padding: const EdgeInsets.all(18), child: StatusTimeline(errand)),
    ];
    final actions = <Widget>[
      ..._actionWidgets(context),
      if (_isRequester || _isRunner)
        _ParticipantTools(errand: errand, uid: uid),
    ];

    return ResponsiveBuilder(
      builder: (context, size) {
        if (size == ScreenSize.mobile) {
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            // On phones the documents come right after the header, so a
            // runner finds the file to print without scrolling past
            // every action.
            children: [
              info.first,
              files,
              ...actions,
              ...info.skip(1).where((w) => !identical(w, files)),
            ],
          );
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 6, child: Column(children: info)),
              const SizedBox(width: 20),
              Expanded(flex: 5, child: Column(children: actions)),
            ],
          ),
        );
      },
    );
  }

  String get _roleLabel {
    if (_isRequester) return 'You requested this';
    if (_isRunner) return 'You are the runner';
    return 'Viewing';
  }

  List<Widget> _actionWidgets(BuildContext context) {
    final e = errand;
    final s = e.status;
    final out = <Widget>[];

    if (_isRequester) {
      if (s == AppConstants.statusPendingReview) {
        out.add(
          InfoBox.text(
            'Your errand request has been submitted and is waiting for admin '
            'approval. Runners will see it once USG/OSA approves it.',
            icon: Icons.fact_check_outlined,
          ),
        );
        if (e.canEdit && me != null) {
          out.add(_EditButton(errand: e, student: me!));
        }
        out.add(_CancelButton(errand: e));
      }
      if (s == AppConstants.statusDeclined) {
        out.add(
          InfoBox.text(
            'USG/OSA did not approve this request'
            '${e.reviewNote.isEmpty ? '.' : ': ${e.reviewNote}'} '
            'You can post a corrected request anytime.',
            tone: InfoTone.danger,
          ),
        );
      }
      if (e.isExpired) {
        out.add(ExpiredErrandCard(errand: e, student: me));
      } else if (s == AppConstants.statusPosted) {
        out.add(
          InfoBox.text(
            'Waiting for a runner. You will be notified when someone accepts.',
            icon: Icons.hourglass_top_rounded,
          ),
        );
        if (e.canEdit && me != null) {
          out.add(_EditButton(errand: e, student: me!));
        }
        out.add(_CancelButton(errand: e));
      }
      if (e.isRunning) {
        if (s == AppConstants.statusAwaiting || !e.receiptRequired) {
          out.add(HandoffCodeCard(errand: e));
        } else {
          out.add(
            InfoBox.text(
              'Your hand-off QR code appears once the runner records the '
              'receipt and heads to the drop-off.',
              icon: Icons.qr_code_2_rounded,
            ),
          );
        }
        if (e.involvesPurchase) out.add(_RaiseLimitCard(errand: e));
      }
      if (s == AppConstants.statusHandedOff && me != null) {
        out.add(PaymentPanel(errand: e, student: me!));
      }
    }

    if (_isRunner) {
      if (s == AppConstants.statusAccepted) out.add(_StartCard(errand: e));
      if ((s == AppConstants.statusAccepted ||
              s == AppConstants.statusInProgress) &&
          (e.involvesPurchase || e.receiptRequired)) {
        out.add(_PurchaseCard(errand: e, uid: uid));
      }
      if ((s == AppConstants.statusAccepted ||
              s == AppConstants.statusInProgress) &&
          !e.involvesPurchase &&
          !e.receiptRequired) {
        out.add(_OnTheWayCard(errand: e));
      }
      if (e.readyForHandoff) out.add(_ConfirmCard(errand: e, uid: uid));
      if (s == AppConstants.statusHandedOff) {
        out.add(
          InfoBox.text(
            'Hand-off confirmed. Waiting for the requester to settle payment.',
            tone: InfoTone.success,
          ),
        );
      }
      if (s == AppConstants.statusPaid) out.add(LogHoursPanel(errand: e));
    }

    final party = _isRequester || _isRunner;
    // Ways out of an accepted / overdue errand, for both sides.
    if (party && e.isRunning) {
      out.add(RunningErrandExitCard(errand: e, uid: uid));
    }
    if (party && s == AppConstants.statusCancelled) {
      out.add(CancelledErrandCard(errand: e, uid: uid, student: me));
    }

    if (!_isRequester && e.isExpired) {
      out.add(
        InfoBox.text(
          'This errand expired before anyone accepted it. It is no longer '
          'available.',
          icon: Icons.timer_off_outlined,
        ),
      );
    }
    if (s == AppConstants.statusRemoved && (_isRequester || _isRunner)) {
      out.add(
        InfoBox.text(
          'Removed by USG/OSA'
          '${e.reviewNote.isEmpty ? '.' : ': ${e.reviewNote}'}',
          tone: InfoTone.danger,
        ),
      );
    }
    // Anyone other than the requester can flag a suspicious errand.
    if (!_isRequester &&
        uid.isNotEmpty &&
        !AppConstants.hiddenStatuses.contains(s)) {
      out.add(
        CardBox(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: ListTile(
            leading: const Icon(Icons.flag_outlined, color: AppColors.danger),
            title: const Text('Report this errand'),
            subtitle: const Text(
              'Fake, misleading or suspicious? Tell USG/OSA.',
            ),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openReportErrand(context, e),
          ),
        ),
      );
    }
    if (s == AppConstants.statusDisputed) {
      out.add(
        InfoBox.text(
          'Disputed: ${e.disputeReason.isEmpty ? 'under review' : e.disputeReason}. '
          'USG/OSA will review and contact both parties.',
          tone: InfoTone.danger,
        ),
      );
    }
    if (!party && e.settlementStatus != null) {
      out.add(
        AdminOnly(
          uid: uid,
          child: AdminSettlementCard(errand: e, adminUid: uid),
        ),
      );
    }
    if (!party && (e.hasCancelRequest || e.isOverdue)) {
      out.add(
        AdminOnly(
          uid: uid,
          child: AdminCancelReviewCard(errand: e, adminUid: uid),
        ),
      );
    }
    if (!_isRequester && !_isRunner) {
      out.add(InfoBox.text(statusHelp(s)));
    }
    if (party && e.canHide) out.add(HideErrandTile(errand: e, uid: uid));
    return out;
  }
}

// ---------------------------------------------------------------- sections

class _HeaderCard extends StatelessWidget {
  final ErrandModel errand;
  final String roleLabel;
  const _HeaderCard({required this.errand, required this.roleLabel});
  @override
  Widget build(BuildContext context) {
    final e = errand;
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CategoryBadge(e.category, size: 52),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.displayTitle,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${categoryLong(e.category)} · ${e.number}',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12.5,
                      ),
                    ),
                  ],
                ),
              ),
              RewardPill(e.serviceFee, large: true),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StatusPill(e.displayStatus),
              Pill(roleLabel, AppColors.primary),
              if (e.urgency != AppConstants.urgencyWait && !e.isExpired)
                Pill(urgencyLabel(e.urgency), urgencyColor(e.urgency)),
              if (e.isOpen) Countdown(endMillis: e.deadline),
              // A runner already has it: past the time limit it is late,
              // not expired.
              if (e.isRunning)
                Countdown(endMillis: e.deadline, endedText: 'Overdue'),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            statusHelp(e.displayStatus),
            style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  final ErrandModel errand;
  const _InfoCard({required this.errand});
  @override
  Widget build(BuildContext context) {
    final e = errand;
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RouteLines(pickup: e.pickup, dropoff: e.dropoff),
          if (e.details.isNotEmpty && e.details != e.title) ...[
            const Divider(height: 26),
            const Text(
              'Description',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(e.details, style: const TextStyle(height: 1.45)),
          ],
          if (e.instructions.isNotEmpty) ...[
            const SizedBox(height: 12),
            const Text(
              'Additional instructions',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(e.instructions, style: const TextStyle(height: 1.45)),
          ],
          const Divider(height: 26),
          KeyValueRow('Estimated item cost', '₱${e.itemCost}'),
          KeyValueRow('Approved spending limit', '₱${e.spendLimit}'),
          if (e.actualCost != null)
            KeyValueRow(
              'Actual cost',
              '₱${e.actualCost}',
              valueColor: e.actualCost! > e.spendLimit
                  ? AppColors.danger
                  : AppColors.text,
            ),
          KeyValueRow(
            'Receipt',
            e.receiptRequired ? 'Required' : 'Not required',
          ),
          KeyValueRow('Deadline', fmtDateTime(e.deadline)),
          KeyValueRow(
            'Runner reward',
            '₱${e.serviceFee}',
            bold: true,
            valueColor: AppColors.success,
          ),
        ],
      ),
    );
  }
}

class _ReceiptCard extends StatelessWidget {
  final String errandId;
  const _ReceiptCard({required this.errandId});
  @override
  Widget build(BuildContext context) => CardBox(
    padding: const EdgeInsets.all(18),
    child: FutureBuilder<String?>(
      future: FirestoreService.instance.getReceipt(errandId),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const SizedBox(height: 80, child: Loading());
        }
        final img = snap.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.receipt_long_rounded, color: AppColors.primary),
                SizedBox(width: 8),
                Text(
                  'Receipt proof',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (img == null)
              const Text(
                'Receipt not available.',
                style: TextStyle(color: AppColors.textMuted),
              )
            else
              GestureDetector(
                onTap: () => showDialog<void>(
                  context: context,
                  builder: (c) => Dialog(
                    child: InteractiveViewer(
                      child: Image.memory(base64Decode(img)),
                    ),
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260),
                    child: Image.memory(
                      base64Decode(img),
                      fit: BoxFit.cover,
                      width: double.infinity,
                      // The preview is at most 260 high: no need to decode
                      // the full photo. Tapping opens it at full size.
                      cacheWidth: 800,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

// ------------------------------------------------------------ requester UI

/// Opens the posting form filled with this errand, for changes before a
/// runner takes it. Saving sends the errand back to USG/OSA review.
class _EditButton extends StatelessWidget {
  final ErrandModel errand;
  final StudentModel student;
  const _EditButton({required this.errand, required this.student});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: CustomButton(
      label: 'Edit errand',
      icon: Icons.edit_outlined,
      outlined: true,
      onPressed: () => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PostErrandScreen(student: student, editOf: errand),
        ),
      ),
    ),
  );
}

class _CancelButton extends StatelessWidget {
  final ErrandModel errand;
  const _CancelButton({required this.errand});
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: CustomButton(
      label: 'Cancel request',
      icon: Icons.close_rounded,
      outlined: true,
      color: AppColors.danger,
      onPressed: () async {
        final ok = await confirmDialog(
          context,
          title: 'Cancel this request?',
          message:
              'Runners will no longer see it. You can post a new one anytime.',
          confirm: 'Cancel request',
          cancel: 'Keep it',
          danger: true,
        );
        if (!ok || !context.mounted) return;
        await runWithProgress(
          context,
          () => FirestoreService.instance.cancelErrand(
            errand.id,
            by: errand.requesterId,
          ),
          success: 'Request cancelled.',
        );
      },
    ),
  );
}

class _RaiseLimitCard extends StatelessWidget {
  final ErrandModel errand;
  const _RaiseLimitCard({required this.errand});

  Future<void> _raise(BuildContext context) async {
    final v = await promptText(
      context,
      title: 'Approve a higher limit',
      hint: 'New maximum in ₱ (now ₱${errand.spendLimit})',
      confirm: 'Approve',
    );
    if (v == null) return;
    final n = int.tryParse(v.replaceAll(RegExp(r'[^0-9]'), ''));
    if (n == null || n <= errand.spendLimit) {
      if (context.mounted) {
        showMsg(context, 'Enter an amount above ₱${errand.spendLimit}.');
      }
      return;
    }
    try {
      await FirestoreService.instance.approveSpendLimit(errand.id, n);
      SocialService.instance.notify(
        toUid: errand.runnerId ?? '',
        fromUid: errand.requesterId,
        type: 'system',
        title: 'Spending limit raised',
        body: '${errand.number}: you may now spend up to ₱$n.',
        errandId: errand.id,
      );
      if (context.mounted) showMsg(context, 'Spending limit raised to ₱$n.');
    } catch (e) {
      if (context.mounted) showMsg(context, errText(e));
    }
  }

  @override
  Widget build(BuildContext context) => CardBox(
    child: Row(
      children: [
        const IconBadge(Icons.price_change_outlined, color: AppColors.warning),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            'Spending limit ₱${errand.spendLimit}. Runners cannot claim more '
            'unless you approve it.',
            style: const TextStyle(fontSize: 13),
          ),
        ),
        TextButton(
          onPressed: () => _raise(context),
          child: const Text('Raise'),
        ),
      ],
    ),
  );
}

// --------------------------------------------------------------- runner UI

class _StartCard extends StatefulWidget {
  final ErrandModel errand;
  const _StartCard({required this.errand});
  @override
  State<_StartCard> createState() => _StartCardState();
}

class _StartCardState extends State<_StartCard> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) => CardBox(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Step 1 · Start the errand',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 4),
        Text(
          'Head to ${widget.errand.pickup.isEmpty ? 'the pickup point' : widget.errand.pickup}. '
          'The requester is notified when you start.',
          style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
        const SizedBox(height: 12),
        CustomButton(
          label: 'Start errand',
          icon: Icons.directions_run_rounded,
          isLoading: _busy,
          onPressed: () async {
            setState(() => _busy = true);
            try {
              await FirestoreService.instance.startErrand(widget.errand.id);
              SocialService.instance.notify(
                toUid: widget.errand.requesterId,
                fromUid: widget.errand.runnerId ?? '',
                type: 'started',
                title: 'Errand started',
                body: '${widget.errand.number}: your runner is on it.',
                errandId: widget.errand.id,
              );
            } catch (e) {
              if (context.mounted) showMsg(context, errText(e));
            } finally {
              if (mounted) setState(() => _busy = false);
            }
          },
        ),
      ],
    ),
  );
}

class _PurchaseCard extends StatefulWidget {
  final ErrandModel errand;
  final String uid;
  const _PurchaseCard({required this.errand, required this.uid});
  @override
  State<_PurchaseCard> createState() => _PurchaseCardState();
}

class _PurchaseCardState extends State<_PurchaseCard> {
  late final _cost = TextEditingController(
    text: '${widget.errand.actualCost ?? widget.errand.itemCost}',
  );
  bool _uploading = false;
  bool _saving = false;

  @override
  void dispose() {
    _cost.dispose();
    super.dispose();
  }

  Future<void> _upload(bool camera) async {
    setState(() => _uploading = true);
    try {
      final img = await ImageService.instance.pick(camera: camera);
      if (img == null) return;
      await FirestoreService.instance.uploadReceipt(
        widget.errand.id,
        widget.uid,
        img,
      );
      await FirestoreService.instance.setHasReceipt(widget.errand.id);
      SocialService.instance.notify(
        toUid: widget.errand.requesterId,
        fromUid: widget.uid,
        type: 'receipt',
        title: 'Receipt uploaded',
        body: '${widget.errand.number}: your runner uploaded the receipt.',
        errandId: widget.errand.id,
      );
      if (mounted) showMsg(context, 'Receipt uploaded.');
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _continue() async {
    final e = widget.errand;
    final cost = int.tryParse(_cost.text.trim());
    if (cost == null || cost < 0) {
      showMsg(context, 'Enter the actual amount you paid.');
      return;
    }
    if (cost > e.spendLimit) {
      showMsg(
        context,
        '₱$cost is above the approved limit ₱${e.spendLimit}. Message the '
        'requester to approve a higher limit first.',
      );
      return;
    }
    setState(() => _saving = true);
    try {
      await FirestoreService.instance.markAwaitingDelivery(e, cost);
      SocialService.instance.notify(
        toUid: e.requesterId,
        fromUid: widget.uid,
        type: 'delivered',
        title: 'Runner is on the way',
        body:
            '${e.number}: bought for ₱$cost. Have your QR code ready at '
            '${e.dropoff.isEmpty ? 'the drop-off' : e.dropoff}.',
        errandId: e.id,
      );
    } catch (err) {
      if (mounted) showMsg(context, errText(err));
    } finally {
      if (mounted) setState(() => _saving = false);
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
          const Text(
            'Step 2 · Record the purchase',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 4),
          Text(
            'Spend at most ₱${e.spendLimit}. '
            '${e.receiptRequired ? 'A receipt photo is required.' : 'A receipt photo is optional.'}',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _cost,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Actual cost (₱)',
              prefixIcon: Icon(Icons.payments_outlined),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Icon(
                e.hasReceipt
                    ? Icons.check_circle_rounded
                    : Icons.receipt_long_outlined,
                color: e.hasReceipt ? AppColors.success : AppColors.textMuted,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  e.hasReceipt ? 'Receipt uploaded' : 'No receipt yet',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (_uploading)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else ...[
                if (!kIsWeb)
                  IconButton(
                    tooltip: 'Take photo',
                    onPressed: () => _upload(true),
                    icon: const Icon(Icons.photo_camera_outlined),
                  ),
                IconButton(
                  tooltip: 'Choose photo',
                  onPressed: () => _upload(false),
                  icon: const Icon(Icons.photo_library_outlined),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          CustomButton(
            label: 'Heading to drop-off',
            icon: Icons.local_shipping_outlined,
            isLoading: _saving,
            onPressed: e.receiptRequired && !e.hasReceipt ? null : _continue,
          ),
        ],
      ),
    );
  }
}

class _OnTheWayCard extends StatefulWidget {
  final ErrandModel errand;
  const _OnTheWayCard({required this.errand});
  @override
  State<_OnTheWayCard> createState() => _OnTheWayCardState();
}

class _OnTheWayCardState extends State<_OnTheWayCard> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) {
    final e = widget.errand;
    if (e.status != AppConstants.statusInProgress) {
      return const SizedBox.shrink();
    }
    return CardBox(
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'Picked up? Let the requester know you are heading to them.',
              style: TextStyle(fontSize: 13),
            ),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    try {
                      await FirestoreService.instance.markAwaitingDelivery(
                        e,
                        0,
                      );
                      SocialService.instance.notify(
                        toUid: e.requesterId,
                        fromUid: e.runnerId ?? '',
                        type: 'delivered',
                        title: 'Runner is on the way',
                        body: '${e.number}: have your QR code ready.',
                        errandId: e.id,
                      );
                    } catch (err) {
                      if (context.mounted) showMsg(context, errText(err));
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
            child: const Text('On my way'),
          ),
        ],
      ),
    );
  }
}

class _ConfirmCard extends StatelessWidget {
  final ErrandModel errand;
  final String uid;
  const _ConfirmCard({required this.errand, required this.uid});
  @override
  Widget build(BuildContext context) => CardBox(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Final step · Confirm hand-off',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 4),
        const Text(
          'Give the items to the requester, then scan their QR code or enter '
          'their 6-digit PIN.',
          style: TextStyle(color: AppColors.textMuted, fontSize: 13),
        ),
        const SizedBox(height: 12),
        CustomButton(
          label: 'Scan QR / enter PIN',
          icon: Icons.qr_code_scanner_rounded,
          color: AppColors.primary,
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) =>
                  HandoffScanScreen(candidates: [errand], runnerUid: uid),
            ),
          ),
        ),
      ],
    ),
  );
}

// ------------------------------------------------------------ both parties

class _ParticipantTools extends StatelessWidget {
  final ErrandModel errand;
  final String uid;
  const _ParticipantTools({required this.errand, required this.uid});

  String get _other =>
      errand.requesterId == uid ? (errand.runnerId ?? '') : errand.requesterId;

  Future<void> _dispute(BuildContext context) async {
    final reason = await promptText(
      context,
      title: 'Raise a dispute',
      hint: 'What went wrong? (e.g. item not received, overcharged)',
      confirm: 'Submit dispute',
      danger: true,
    );
    if (reason == null) return;
    try {
      await FirestoreService.instance.raiseDispute(errand.id, reason);
      await SocialService.instance.submitReport(
        reporterId: uid,
        reportedId: _other,
        errandId: errand.id,
        type: 'dispute',
        reason: 'Errand dispute',
        details: reason,
      );
      SocialService.instance.notify(
        toUid: _other,
        fromUid: uid,
        type: 'dispute',
        title: 'Dispute raised',
        body: '${errand.number} was flagged for USG/OSA review.',
        errandId: errand.id,
      );
      if (context.mounted) showMsg(context, 'Dispute submitted to USG/OSA.');
    } catch (e) {
      if (context.mounted) showMsg(context, errText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final e = errand;
    final hasOther = _other.isNotEmpty;
    final canDispute = {
      AppConstants.statusAccepted,
      AppConstants.statusInProgress,
      AppConstants.statusAwaiting,
      AppConstants.statusHandedOff,
    }.contains(e.status);
    final canRate = e.isCompleted && hasOther;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (canRate) _RatePrompt(errand: e, uid: uid),
        if (hasOther)
          CardBox(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.chat_bubble_outline_rounded),
                  title: Text(
                    'Message ${e.requesterId == uid ? 'runner' : 'requester'}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    // Blocks a second tap while the chat is prepared, and
                    // reports a failure instead of doing nothing.
                    final ok = await runWithProgress(
                      context,
                      () => SocialService.instance.ensureChat(e),
                      label: 'Opening chat…',
                    );
                    if (ok && context.mounted) {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ChatScreen(
                            chatId: e.id,
                            title: '${e.number} · ${e.displayTitle}',
                            otherUid: _other,
                          ),
                        ),
                      );
                    }
                  },
                ),
                if (canDispute)
                  ListTile(
                    leading: const Icon(
                      Icons.gavel_rounded,
                      color: AppColors.danger,
                    ),
                    title: const Text('Raise a dispute'),
                    onTap: () => _dispute(context),
                  ),
                ListTile(
                  leading: const Icon(
                    Icons.flag_outlined,
                    color: AppColors.danger,
                  ),
                  title: const Text('Report user'),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ReportUserScreen(
                        reportedUid: _other,
                        errandId: e.id,
                        errandLabel: '${e.number} · ${e.displayTitle}',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class _RatePrompt extends StatelessWidget {
  final ErrandModel errand;
  final String uid;
  const _RatePrompt({required this.errand, required this.uid});
  @override
  Widget build(BuildContext context) => FutureBuilder<RatingModel?>(
    future: SocialService.instance.getMyRating(errand.id, uid),
    builder: (context, snap) {
      if (snap.connectionState == ConnectionState.waiting) {
        return const SizedBox.shrink();
      }
      final r = snap.data;
      final who = errand.requesterId == uid ? 'runner' : 'requester';
      return CardBox(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            const IconBadge(Icons.star_rounded, color: AppColors.accentDark),
            const SizedBox(width: 12),
            Expanded(
              child: r == null
                  ? Text(
                      'How was your $who?',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'You rated your $who',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        StarRow(r.stars.toDouble()),
                      ],
                    ),
            ),
            if (r == null)
              FilledButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => RatingScreen(errand: errand, raterId: uid),
                  ),
                ),
                child: const Text('Rate'),
              ),
          ],
        ),
      );
    },
  );
}
