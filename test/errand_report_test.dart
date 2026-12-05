// Admin errand report (Analytics & Reports → Download CSV): every errand
// record, every status, safe CSV, privacy rules, and the button itself.
import 'dart:convert';
import 'dart:typed_data';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/models/student_model.dart';
import 'package:my_app/models/transaction_model.dart';
import 'package:my_app/screens/admin/admin_pages.dart';
import 'package:my_app/screens/admin/admin_tabs.dart';
import 'package:my_app/services/errand_report.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/services/report_saver.dart';
import 'package:my_app/utils/app_constants.dart';

const _min = 60000;
final _t0 = DateTime(2026, 12, 5, 9).millisecondsSinceEpoch;

ErrandModel _e(
  String id,
  String status, {
  String? runnerId = 'run',
  bool archived = false,
  Map<String, dynamic> extra = const {},
}) => ErrandModel.fromMap({
  ...ErrandModel(
    id: id,
    number: 'E${id.toUpperCase()}',
    requesterId: archived ? '' : 'req',
    runnerId: runnerId,
    category: AppConstants.catFood,
    title: 'Adobo rice',
    details: '1 rice meal',
    pickup: 'Main Canteen',
    dropoff: 'Library',
    itemCost: 95,
    spendLimit: 120,
    serviceFee: 20,
    urgency: AppConstants.urgencyNow,
    timeLimitMinutes: 30,
    deadlineAt: _t0 + 30 * _min,
    status: status,
    handoffPin: '482913',
    archived: archived,
    createdAt: _t0,
  ).toMap(),
  ...extra,
});

const _students = {
  'req': StudentModel(
    uid: 'req',
    studentId: '2024000001',
    fullName: 'Maya Santos',
    shareDetails: true,
    createdAt: 0,
  ),
  'run': StudentModel(
    uid: 'run',
    studentId: '2024000002',
    fullName: 'Paolo Reyes',
    createdAt: 0,
  ),
};

/// Every status the app stores, plus an archived record and an unknown
/// legacy status, so nothing is silently dropped.
final _all = [
  _e('p1', AppConstants.statusPendingReview, runnerId: null),
  _e('o1', AppConstants.statusPosted, runnerId: null),
  _e(
    'x1',
    AppConstants.statusExpired,
    runnerId: null,
    extra: {'expiredAt': _t0 + 31 * _min},
  ),
  _e('a1', AppConstants.statusAccepted),
  _e('i1', AppConstants.statusInProgress),
  _e(
    'w1',
    AppConstants.statusAwaiting,
    extra: {
      'actualCost': 110,
      'hasReceipt': true,
      'cancelRequestedBy': 'run',
      'cancelRequestReason': 'Shop closed',
      'cancelRequestedAt': _t0 + 40 * _min,
      'cancelEscalatedAt': _t0 + 71 * _min,
      'cancelEscalation': 'no_response',
    },
  ),
  _e('h1', AppConstants.statusHandedOff),
  _e('f1', AppConstants.statusFulfilled),
  _e('y1', AppConstants.statusPaid),
  _e('q1', AppConstants.statusHoursPending),
  _e('v1', AppConstants.statusApproved),
  _e('r1', AppConstants.statusRejected),
  _e(
    'c1',
    AppConstants.statusCancelled,
    extra: {
      'cancelledBy': 'admin1',
      'cancelledAt': _t0 + 90 * _min,
      'cancelResolvedBy': 'admin1',
      'cancelResolution': 'cancelled',
      'cancelReason': 'Cancelled by USG/OSA: Requester pays P110',
    },
  ),
  _e('d1', AppConstants.statusDeclined, runnerId: null),
  _e('m1', AppConstants.statusRemoved),
  _e('s1', AppConstants.statusDisputed),
  _e('z1', AppConstants.statusFulfilled, archived: true),
  _e('l1', 'legacy_status'),
];

/// Minimal RFC 4180 reader, to check the file parses back exactly.
List<List<String>> _parse(String csv) {
  final rows = <List<String>>[];
  var row = <String>[], cell = StringBuffer();
  var quoted = false;
  for (var i = 0; i < csv.length; i++) {
    final c = csv[i];
    if (quoted) {
      if (c == '"' && i + 1 < csv.length && csv[i + 1] == '"') {
        cell.write('"');
        i++;
      } else if (c == '"') {
        quoted = false;
      } else {
        cell.write(c);
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',') {
      row.add('$cell');
      cell = StringBuffer();
    } else if (c == '\r') {
      // part of CRLF
    } else if (c == '\n') {
      row.add('$cell');
      rows.add(row);
      row = [];
      cell = StringBuffer();
    } else {
      cell.write(c);
    }
  }
  return rows;
}

void main() {
  group('report contents', () {
    final report = ErrandReport(
      errands: _all,
      students: _students,
      tx: {
        'v1': TransactionModel(
          id: 'v1',
          errandId: 'v1',
          requesterId: 'req',
          runnerId: 'run',
          itemCost: 95,
          serviceFee: 20,
          itemPayMethod: 'cash',
          feePayMethod: 'points',
          hoursEarned: 0.25,
          createdAt: _t0,
        ),
      },
    );
    final table = _parse(report.toCsv());
    final head = table.first;
    Map<String, String> row(String number) {
      final r = table.firstWhere((r) => r.first == number);
      return {for (var i = 0; i < head.length; i++) head[i]: r[i]};
    }

    test('one row per errand: every status, archived and unknown too', () {
      expect(table.length, _all.length + 1);
      expect(head, ErrandReport.columns);
      for (final r in table) {
        expect(r.length, head.length);
      }
      final codes = table.skip(1).map((r) => r[head.indexOf('Status code')]);
      expect(codes.toSet(), _all.map((e) => e.status).toSet());
      expect(row('EZ1')['Archived'], 'Yes');
      expect(row('EL1')['Status'], 'legacy_status');
    });

    test('expired, overdue, cancellation and review shown as stored', () {
      expect(row('EX1')['Status'], 'Expired');
      expect(row('EX1')['Expired at'], '2026-12-05 09:31');
      final w = row('EW1');
      expect(w['Status'], 'Awaiting delivery');
      expect(w['Cancellation requested'], 'Yes');
      expect(w['With USG/OSA for review'], 'Yes');
      expect(w['Sent to USG/OSA because'], 'No answer in time');
      expect(w['Cancel request by'], 'Runner');
      expect(w['Actual cost (PHP)'], '110');
      expect(w['Receipt uploaded'], 'Yes');
      expect(w['Last activity'], '2026-12-05 10:11');
      expect(row('EC1')['Cancelled by'], 'USG/OSA');
      expect(row('EP1')['Status'], 'Awaiting approval');
      expect(row('EO1')['Runner name'], '');
    });

    test('names only when the student allowed sharing', () {
      final a = row('EA1');
      expect(a['Requester name'], 'Maya Santos');
      expect(a['Requester Student ID'], '2024000001');
      expect(a['Runner name'], 'Name hidden');
      expect(a['Runner Student ID'], '2024000002');
    });

    test('payment record joined; PINs never exported', () {
      final v = row('EV1');
      expect(v['Item paid with'], 'cash');
      expect(v['Reward paid with'], 'points');
      expect(v['Recognition hours'], '0.25');
      expect(report.toCsv(), isNot(contains('482913')));
    });

    test('UTF-8 with BOM, CRLF lines, dated file name', () {
      final bytes = report.toBytes();
      expect(bytes.take(3), [0xEF, 0xBB, 0xBF]);
      expect(utf8.decode(bytes.sublist(3)), report.toCsv());
      expect(report.toCsv(), contains('\r\n'));
      expect(
        ErrandReport.fileName(DateTime(2026, 12, 5, 14, 9)),
        'campuskuyog-errands-2026-12-05-1409',
      );
    });
  });

  group('CSV safety', () {
    test('commas, quotes and line breaks round-trip', () {
      final e = _e(
        'k1',
        AppConstants.statusPosted,
        runnerId: null,
        extra: {
          'details': 'Rice, egg\nand "extra" sauce',
          'instructions': 'Room 2,\r\n3rd floor',
        },
      );
      final t = _parse(ErrandReport(errands: [e], students: _students).toCsv());
      final h = t.first;
      expect(t[1][h.indexOf('Description')], 'Rice, egg\nand "extra" sauce');
      expect(
        t[1][h.indexOf('Additional instructions')],
        'Room 2,\r\n3rd floor',
      );
    });

    test('spreadsheet formulas typed by students cannot run', () {
      for (final bad in ['=HYPERLINK("x")', '+1+1', '-2+3', '@SUM(A1)']) {
        final back = _parse('${ErrandReport.cell(bad)}\n').single.single;
        expect(back, "'$bad");
      }
      expect(ErrandReport.cell('Plain text'), 'Plain text');
      expect(ErrandReport.cell('110'), '110');
    });
  });

  group('Download CSV button', () {
    late FakeFirebaseFirestore db;
    setUp(() {
      db = FakeFirebaseFirestore();
      FirestoreService.testDb = db;
    });
    tearDown(() => ReportSaver.debugSave = null);

    Widget host(AdminData d) => MaterialApp(
      home: Scaffold(
        body: Center(child: DownloadCsvButton(data: d)),
      ),
    );

    testWidgets('saves a real file, shows progress, ignores extra taps', (
      t,
    ) async {
      final saved = <(String, Uint8List)>[];
      ReportSaver.debugSave = (name, bytes) async {
        saved.add((name, bytes));
        await Future<void>.delayed(const Duration(milliseconds: 300));
        return SavedTo.downloads;
      };
      await t.pumpWidget(
        host(
          AdminData(
            errands: _all,
            students: _students,
            tx: const {},
            adminUid: 'admin1',
          ),
        ),
      );
      expect(find.text('Download CSV'), findsOne);
      expect(find.byIcon(Icons.download_rounded), findsOne);
      await t.tap(find.text('Download CSV'));
      await t.pump();
      expect(find.text('Preparing CSV…'), findsOne);
      await t.tap(find.text('Preparing CSV…'), warnIfMissed: false);
      await t.pump(const Duration(milliseconds: 400));
      await t.pumpAndSettle();
      expect(saved.length, 1, reason: 'one download per tap while working');
      expect(saved.single.$1, startsWith('campuskuyog-errands-'));
      final csv = utf8.decode(saved.single.$2.sublist(3));
      expect(_parse(csv).length, _all.length + 1);
      expect(find.textContaining('${_all.length} errands exported'), findsOne);
      expect(find.textContaining('Downloads folder'), findsOne);
      expect(find.text('Download CSV'), findsOne);
      final log = (await db.collection('adminLogs').get()).docs.single.data();
      expect(log['action'], 'export_errands');
      expect(log['adminId'], 'admin1');
    });

    testWidgets('failure: error message, button usable again', (t) async {
      ReportSaver.debugSave = (_, _) async => throw StateError('Disk full');
      await t.pumpWidget(
        host(AdminData(errands: _all, students: _students, tx: const {})),
      );
      await t.tap(find.text('Download CSV'));
      await t.pumpAndSettle();
      expect(find.textContaining('Could not create the report'), findsOne);
      expect(find.text('Download CSV'), findsOne);
      expect((await db.collection('adminLogs').get()).docs, isEmpty);
    });

    testWidgets('cancelled save dialog: nothing logged', (t) async {
      ReportSaver.debugSave = (_, _) async => SavedTo.cancelled;
      await t.pumpWidget(
        host(AdminData(errands: _all, students: _students, tx: const {})),
      );
      await t.tap(find.text('Download CSV'));
      await t.pumpAndSettle();
      expect(find.text('Download cancelled.'), findsOne);
      expect((await db.collection('adminLogs').get()).docs, isEmpty);
    });
  });
}
