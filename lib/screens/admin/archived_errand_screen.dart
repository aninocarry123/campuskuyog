import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/transaction_model.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';

/// One entry in an archived errand's history.
class ArchiveEvent {
  final IconData icon;
  final String title;
  final String? detail;

  /// Null when the event is known from the record but its time was never
  /// saved (for example "Hours approved"). It is then shown without a time.
  final int? at;
  final Color color;
  const ArchiveEvent(
    this.icon,
    this.title, {
    this.detail,
    this.at,
    this.color = AppColors.primary,
  });
}

/// Builds the history of [e] from what the database actually recorded.
/// Nothing is guessed: an event appears only if its timestamp or a final
/// status proves it happened. Events are listed in the order they happen
/// in an errand's life, which is also the order of their timestamps.
List<ArchiveEvent> archiveTimeline(ErrandModel e, TransactionModel? tx) {
  final out = <ArchiveEvent>[
    ArchiveEvent(Icons.edit_note_rounded, 'Errand posted', at: e.createdAt),
  ];
  if (e.reviewedAt != null) {
    final (title, icon, color) = switch (e.status) {
      AppConstants.statusDeclined => (
        'Declined by an admin',
        Icons.block_rounded,
        AppColors.danger,
      ),
      AppConstants.statusRemoved => (
        'Removed by an admin',
        Icons.remove_circle_outline_rounded,
        AppColors.danger,
      ),
      _ => (
        'Approved by an admin',
        Icons.verified_outlined,
        AppColors.primary,
      ),
    };
    out.add(
      ArchiveEvent(
        icon,
        title,
        detail: e.reviewNote.isEmpty ? null : 'Reason: ${e.reviewNote}',
        at: e.reviewedAt,
        color: color,
      ),
    );
  }
  if (e.acceptedAt != null) {
    out.add(
      ArchiveEvent(
        Icons.directions_run_rounded,
        'Accepted by a runner',
        at: e.acceptedAt,
      ),
    );
  }
  if (e.startedAt != null) {
    out.add(
      ArchiveEvent(Icons.play_arrow_rounded, 'Errand started', at: e.startedAt),
    );
  }
  if (e.deliveredAt != null) {
    out.add(
      ArchiveEvent(
        Icons.receipt_long_outlined,
        'Actual cost recorded',
        detail: e.actualCost == null ? null : 'Spent ₱${e.actualCost}',
        at: e.deliveredAt,
      ),
    );
  }
  if (e.completedAt != null) {
    out.add(
      ArchiveEvent(
        Icons.qr_code_scanner_rounded,
        'Hand-off confirmed',
        detail: 'Verified with the requester\'s QR code or PIN',
        at: e.completedAt,
        color: AppColors.success,
      ),
    );
  }
  if (tx != null) {
    out.add(
      ArchiveEvent(
        Icons.payments_outlined,
        'Payment recorded',
        detail:
            'Items: ${payLabel(tx.itemPayMethod)} · '
            'Reward: ${payLabel(tx.feePayMethod)}',
        at: tx.createdAt == 0 ? null : tx.createdAt,
        color: AppColors.success,
      ),
    );
  }
  if (e.disputeReason.isNotEmpty) {
    out.add(
      ArchiveEvent(
        Icons.gavel_rounded,
        'Dispute raised',
        detail: e.disputeReason,
        color: AppColors.warning,
      ),
    );
  }
  final ArchiveEvent? outcome = switch (e.status) {
    AppConstants.statusApproved => ArchiveEvent(
      Icons.workspace_premium_outlined,
      'Recognition hours approved',
      detail: tx != null && tx.hoursEarned > 0
          ? '${fmtHours(tx.hoursEarned)} hr credited'
          : null,
      color: AppColors.success,
    ),
    AppConstants.statusRejected => const ArchiveEvent(
      Icons.cancel_outlined,
      'Recognition hours rejected',
      color: AppColors.danger,
    ),
    AppConstants.statusFulfilled => const ArchiveEvent(
      Icons.check_circle_outline_rounded,
      'Errand settled',
      color: AppColors.success,
    ),
    AppConstants.statusCancelled => ArchiveEvent(
      Icons.cancel_outlined,
      'Errand cancelled',
      detail: e.cancelReason.isEmpty ? null : 'Reason: ${e.cancelReason}',
      color: AppColors.danger,
    ),
    _ => null,
  };
  if (outcome != null) out.add(outcome);
  if (e.archived) {
    out.add(
      ArchiveEvent(
        Icons.archive_outlined,
        'Archived',
        detail: e.archivedAt == null
            ? 'Archived before archive dates were recorded'
            : null,
        at: e.archivedAt,
        color: AppColors.textMuted,
      ),
    );
  }
  return out;
}

String payLabel(String m) => m == AppConstants.payPoints ? 'Points' : 'Cash';

/// Read-only record of an archived errand for admins.
///
/// Archiving removed the requester, the runner and the free-text notes, so
/// this screen says so instead of showing them. They are not looked up
/// again from the payment record either.
class ArchivedErrandScreen extends StatelessWidget {
  final ErrandModel errand;
  final TransactionModel? tx;

  /// Name of the admin who archived it, when known.
  final String? archivedByName;
  const ArchivedErrandScreen({
    super.key,
    required this.errand,
    this.tx,
    this.archivedByName,
  });

  @override
  Widget build(BuildContext context) {
    final e = errand;
    final t = tx;
    return AppShell(
      title: 'Archived errand',
      showBack: true,
      maxWidth: 720,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _Header(errand: e, archivedByName: archivedByName),
          const SizedBox(height: 16),
          _Section(
            title: 'Errand',
            children: [
              KeyValueRow('Errand ID', e.number),
              KeyValueRow('Category', e.category),
              if (e.title.isNotEmpty) KeyValueRow('Title', e.title),
              if (e.pickup.isNotEmpty) KeyValueRow('Pickup', e.pickup),
              if (e.dropoff.isNotEmpty) KeyValueRow('Drop-off', e.dropoff),
              KeyValueRow('Urgency', urgencyLabel(e.urgency)),
              KeyValueRow('Time limit', limitLabel(e.timeLimitMinutes)),
              KeyValueRow('Final status', statusLabel(e.status)),
            ],
          ),
          _Section(
            title: 'People',
            children: const [
              KeyValueRow('Requester', 'Removed when archived'),
              KeyValueRow('Runner', 'Removed when archived'),
              SizedBox(height: 4),
              Text(
                'Names, student IDs and errand notes are removed when an '
                'errand is archived, under the Data Privacy terms.',
                style: TextStyle(
                  fontSize: 12.5,
                  height: 1.4,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          _Section(
            title: 'Payment',
            children: [
              KeyValueRow('Estimated item cost', '₱${e.itemCost}'),
              if (e.spendLimit != e.itemCost)
                KeyValueRow('Spending limit', '₱${e.spendLimit}'),
              if (e.actualCost != null)
                KeyValueRow('Actual item cost', '₱${e.actualCost}'),
              KeyValueRow('Runner reward', '₱${e.serviceFee}'),
              KeyValueRow(
                'Receipt',
                !e.receiptRequired
                    ? 'Not required'
                    : e.hasReceipt
                    ? 'Uploaded'
                    : 'Required, not uploaded',
              ),
              if (t == null)
                const KeyValueRow('Payment record', 'None recorded')
              else ...[
                KeyValueRow('Items paid with', payLabel(t.itemPayMethod)),
                KeyValueRow('Reward paid with', payLabel(t.feePayMethod)),
                if (t.pointsToRunner > 0)
                  KeyValueRow('Points to runner', '${t.pointsToRunner}'),
                if (t.hoursEarned > 0)
                  KeyValueRow(
                    'Recognition hours',
                    '${fmtHours(t.hoursEarned)} hr',
                  ),
              ],
            ],
          ),
          const SectionLabel('Activity log'),
          CardBox(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
            child: _Timeline(events: archiveTimeline(e, t)),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  final ErrandModel errand;
  final String? archivedByName;
  const _Header({required this.errand, this.archivedByName});

  @override
  Widget build(BuildContext context) {
    final e = errand;
    final when = e.archivedAt == null
        ? 'Archive date not recorded'
        : 'Archived ${fmtDateTime(e.archivedAt!)}, ${_year(e.archivedAt!)}'
              '${archivedByName == null ? '' : ' by $archivedByName'}';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconBadge(categoryIcon(e.category), size: 48),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                e.number,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text,
                ),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  StatusPill(e.status),
                  const Pill('Archived', AppColors.textMuted),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                when,
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String _year(int ms) => '${DateTime.fromMillisecondsSinceEpoch(ms).year}';

class _Section extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Section({required this.title, required this.children});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionLabel(title),
      CardBox(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ],
  );
}

class _Timeline extends StatelessWidget {
  final List<ArchiveEvent> events;
  const _Timeline({required this.events});

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < events.length; i++)
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 32,
                child: Column(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: events[i].color.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        events[i].icon,
                        size: 17,
                        color: events[i].color,
                      ),
                    ),
                    if (i < events.length - 1)
                      const Expanded(
                        child: VerticalDivider(
                          width: 2,
                          thickness: 2,
                          color: AppColors.border,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(top: 5, bottom: 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        events[i].title,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        events[i].at == null
                            ? 'Time not recorded'
                            : '${fmtDateTime(events[i].at!)}, '
                                  '${_year(events[i].at!)}',
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                      if (events[i].detail != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          events[i].detail!,
                          style: const TextStyle(fontSize: 13, height: 1.4),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}
