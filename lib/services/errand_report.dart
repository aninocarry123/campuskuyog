import 'dart:convert';
import 'dart:typed_data';

import '../models/errand_model.dart';
import '../models/student_model.dart';
import '../models/transaction_model.dart';
import '../utils/ui.dart';

/// The admin errand report (Analytics & Reports → Download CSV).
///
/// One row per errand document, every status, archived ones included, read
/// from the live database. Built only from what is stored; nothing is
/// invented. Hand-off PINs, PIN guesses and receipt photos are never
/// exported. Student names appear only when the student allowed sharing
/// (as everywhere else in the admin panel); otherwise "Name hidden".
class ErrandReport {
  final List<ErrandModel> errands;
  final Map<String, StudentModel> students;

  /// Payment records by errand id.
  final Map<String, TransactionModel> tx;

  const ErrandReport({
    required this.errands,
    required this.students,
    this.tx = const {},
  });

  static const columns = [
    // A. errand
    'Errand ID', 'Record ID', 'Title', 'Category', 'Description',
    'Additional instructions', 'Status', 'Status code', 'Overdue',
    'Cancellation requested', 'With USG/OSA for review', 'Urgency',
    'Created', 'Last activity', 'Deadline', 'Expired at',
    // B / C. people
    'Requester name', 'Requester Student ID', 'Runner name',
    'Runner Student ID',
    // D. locations
    'Pickup location', 'Drop-off location',
    // E. money
    'Estimated item cost (PHP)', 'Spending limit (PHP)',
    'Actual cost (PHP)', 'Runner reward (PHP)', 'Receipt required',
    'Receipt uploaded', 'Item paid with', 'Reward paid with',
    'Recognition hours',
    // F. progress
    'Accepted', 'Started', 'Delivered', 'Completed',
    // G. cancellation
    'Cancelled at', 'Cancelled by', 'Cancellation reason',
    'Cancel request by', 'Cancel request reason', 'Cancel requested at',
    'Sent to USG/OSA at', 'Sent to USG/OSA because', 'USG/OSA decision',
    'USG/OSA decision note', 'USG/OSA decided at',
    'Expense settlement', 'Expense settlement note', 'Expense settled at',
    // H. review and history
    'Approval reviewed at', 'Approval review note', 'Dispute reason',
    'Times renewed', 'Reposted as', 'Archived', 'Archived at',
  ];

  /// Rows in [columns] order, newest errand first.
  List<List<String>> rows() {
    final byId = {for (final e in errands) e.id: e};
    final list = [...errands]
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return [for (final e in list) _row(e, byId)];
  }

  List<String> _row(ErrandModel e, Map<String, ErrandModel> byId) {
    final t = tx[e.id];
    String role(String? uid) => uid == null || uid.isEmpty
        ? ''
        : uid == 'system'
        ? 'Automatic'
        : uid == e.requesterId
        ? 'Requester'
        : uid == e.runnerId
        ? 'Runner'
        : 'USG/OSA';
    return [
      e.number,
      e.id,
      e.displayTitle,
      categoryLong(e.category),
      e.details,
      e.instructions,
      statusLabel(e.displayStatus),
      e.status,
      _yes(e.isOverdue),
      _yes(e.hasCancelRequest),
      _yes(e.isEscalated),
      urgencyLabel(e.urgency),
      _date(e.createdAt),
      _date(lastActivity(e)),
      _date(e.deadline),
      _date(e.expiredAt),
      _name(e.requesterId),
      _sid(e.requesterId),
      _name(e.runnerId),
      _sid(e.runnerId),
      e.pickup,
      e.dropoff,
      '${e.itemCost}',
      '${e.spendLimit}',
      e.actualCost?.toString() ?? '',
      '${e.serviceFee}',
      _yes(e.receiptRequired),
      _yes(e.hasReceipt),
      t?.itemPayMethod ?? '',
      t?.feePayMethod ?? '',
      t == null ? '' : '${t.hoursEarned}',
      _date(e.acceptedAt),
      _date(e.startedAt),
      _date(e.deliveredAt),
      _date(e.completedAt),
      _date(e.cancelledAt),
      e.cancelledByAdmin ? 'USG/OSA' : role(e.cancelledBy),
      e.cancelReason,
      role(e.cancelRequestedBy),
      e.cancelRequestReason,
      _date(e.cancelRequestedAt),
      _date(e.cancelEscalatedAt),
      switch (e.cancelEscalation) {
        'no_response' => 'No answer in time',
        'agreed_after_purchase' => 'Both agreed after money was spent',
        final String other => other,
        null => '',
      },
      e.cancelResolution ?? '',
      e.cancelResolutionNote,
      _date(e.cancelResolvedAt),
      switch (e.settlementStatus) {
        'pending' => 'Waiting for USG/OSA',
        'settled' => 'Settled',
        final String other => other,
        null => '',
      },
      e.settlementNote,
      _date(e.settledAt),
      _date(e.reviewedAt),
      e.reviewNote,
      e.disputeReason,
      '${e.renewCount}',
      e.repostedAs == null ? '' : byId[e.repostedAs]?.number ?? e.repostedAs!,
      _yes(e.archived),
      _date(e.archivedAt),
    ];
  }

  /// The latest recorded step of the errand (errands keep no separate
  /// "updated" time, so this is the newest of their own timestamps).
  static int lastActivity(ErrandModel e) => [
    e.createdAt,
    e.acceptedAt,
    e.startedAt,
    e.deliveredAt,
    e.completedAt,
    e.cancelledAt,
    e.cancelRequestedAt,
    e.cancelEscalatedAt,
    e.cancelResolvedAt,
    e.expiredAt,
    e.renewedAt,
    e.reviewedAt,
    e.archivedAt,
    e.settlementRequestedAt,
    e.settledAt,
  ].whereType<int>().reduce((a, b) => a > b ? a : b);

  String _name(String? uid) {
    if (uid == null || uid.isEmpty) return '';
    final s = students[uid];
    if (s == null) return 'Unknown';
    return s.shareDetails ? s.fullName : 'Name hidden';
  }

  String _sid(String? uid) =>
      uid == null || uid.isEmpty ? '' : students[uid]?.studentId ?? '';

  static String _yes(bool b) => b ? 'Yes' : 'No';

  /// Local time, sortable: 2026-12-05 14:09.
  static String _date(int? ms) {
    if (ms == null || ms <= 0) return '';
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)} '
        '${two(d.hour)}:${two(d.minute)}';
  }

  /// RFC 4180 CSV with CRLF line ends. Cells that a spreadsheet would run
  /// as a formula (=, +, -, @, tab, CR) are prefixed with ' so text typed
  /// by students can never execute in Excel or Sheets.
  String toCsv() {
    final b = StringBuffer();
    void line(List<String> cells) {
      b.write(cells.map(cell).join(','));
      b.write('\r\n');
    }

    line(columns);
    rows().forEach(line);
    return b.toString();
  }

  static String cell(String v) {
    var s = v;
    if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
    if (s.contains(RegExp('[",\r\n]'))) {
      s = '"${s.replaceAll('"', '""')}"';
    }
    return s;
  }

  /// UTF-8 with a byte-order mark, so Excel shows ₱ and accented names.
  Uint8List toBytes() =>
      Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode(toCsv())]);

  /// campuskuyog-errands-2026-12-05-1409 (the extension is added on save).
  static String fileName(DateTime now) {
    String two(int n) => n.toString().padLeft(2, '0');
    return 'campuskuyog-errands-${now.year}-${two(now.month)}-'
        '${two(now.day)}-${two(now.hour)}${two(now.minute)}';
  }
}
