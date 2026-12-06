// Errand attachments in the app: local checks, chunked upload with
// progress, retry and clean failure, verified download, the Post New Errand
// picker, the upload dialog and the errand page card (who sees what).
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:my_app/models/errand_model.dart';
import 'package:my_app/models/student_model.dart';
import 'package:my_app/screens/errands/attachment_widgets.dart';
import 'package:my_app/screens/student/post_errand_screen.dart';
import 'package:my_app/services/attachment_service.dart';
import 'package:my_app/services/firestore_service.dart';
import 'package:my_app/services/report_saver.dart';
import 'package:my_app/utils/app_constants.dart';

/// A real-looking .docx header (ZIP) followed by content.
Uint8List _docx([int n = 3000]) => Uint8List.fromList([
  0x50, 0x4b, 0x03, 0x04, //
  ...List.generate(n, (i) => i % 251),
]);

/// In-memory stand-in for the attachments function, same protocol.
class _Server {
  final FakeFirebaseFirestore db;
  final int chunkBytes;
  final calls = <Map<String, dynamic>>[];
  final uploads = <String, Map<String, dynamic>>{};
  final parts = <String, Uint8List>{};
  int failChunks = 0; // next N chunk calls answer 503
  int refuseStart = 0; // HTTP status to refuse start with
  bool corruptDownload = false;
  var _n = 0;
  _Server(this.db) : chunkBytes = 1024;

  late final client = MockClient((req) async {
    expect(req.headers['Authorization'], 'Bearer tok-req');
    final b = jsonDecode(req.body) as Map<String, dynamic>;
    calls.add(b);
    http.Response ok(Object j) => http.Response(jsonEncode(j), 200);
    switch (b['action']) {
      case 'start':
        if (refuseStart != 0) {
          return http.Response('{"error":"Refused by server"}', refuseStart);
        }
        final id = 'a${++_n}';
        final size = b['size'] as int;
        uploads[id] = {...b, 'chunks': (size / chunkBytes).ceil()};
        return ok({
          'attachmentId': id,
          'chunkBytes': chunkBytes,
          'chunks': uploads[id]!['chunks'],
        });
      case 'chunk':
        if (failChunks > 0) {
          failChunks--;
          return http.Response('{"error":"busy"}', 503);
        }
        parts['${b['attachmentId']}/${b['index']}'] = base64Decode(b['data']);
        return ok({'index': b['index']});
      case 'finish':
        final id = b['attachmentId'] as String;
        final u = uploads[id]!;
        final all = BytesBuilder();
        for (var i = 0; i < u['chunks']; i++) {
          all.add(parts['$id/$i']!);
        }
        final bytes = all.takeBytes();
        expect(sha256.convert(bytes).toString(), u['sha256']);
        final att = {
          'id': id,
          'errandId': b['errandId'],
          'name': u['name'],
          'ext': AttachmentRules.extOf(u['name']),
          'mime': AttachmentRules.mimeByExt[AttachmentRules.extOf(u['name'])],
          'size': bytes.length,
          'sha256': u['sha256'],
          'chunks': u['chunks'],
          'uploadedBy': 'req',
          'uploadedAt': 1,
          'status': 'ready',
        };
        await db.doc('errands/${b['errandId']}/attachments/$id').set(att);
        return ok({'attachment': att});
      case 'download':
        final id = b['attachmentId'] as String;
        final i = b['index'] as int;
        var data = parts['$id/$i']!;
        if (corruptDownload) data = Uint8List.fromList([...data]..[0] ^= 1);
        return ok({
          'index': i,
          'chunks': uploads[id]!['chunks'],
          'data': base64Encode(data),
        });
      case 'remove':
        return ok({'removed': true});
    }
    return http.Response('{"error":"Bad request"}', 400);
  });
}

const _req = StudentModel(
  uid: 'req',
  studentId: '2024000001',
  fullName: 'Maya Santos',
  validationStatus: AppConstants.validationApproved,
  createdAt: 0,
);

ErrandModel _errand({String status = 'accepted', int count = 1}) => ErrandModel(
  id: 'e1',
  number: 'E1001',
  requesterId: 'req',
  runnerId: status == 'posted' ? null : 'run',
  category: AppConstants.catPrint,
  title: 'Print thesis',
  details: '2 copies',
  pickup: 'Library',
  dropoff: 'CAS',
  itemCost: 0,
  serviceFee: 5,
  urgency: AppConstants.urgencyWait,
  timeLimitMinutes: 30,
  status: status,
  attachmentCount: count,
  createdAt: 0,
);

void main() {
  late FakeFirebaseFirestore db;
  late _Server server;
  setUp(() {
    db = FakeFirebaseFirestore();
    FirestoreService.testDb = db;
    server = _Server(db);
    AttachmentService.testClient = server.client;
    AttachmentService.testToken = () async => 'tok-req';
  });
  tearDown(() {
    AttachmentPicker.debugPick = null;
    ReportSaver.debugSave = null;
  });

  group('local checks (server checks again)', () {
    test('Word, PDF and images accepted; others refused', () {
      expect(AttachmentRules.problem('a.docx', _docx()), isNull);
      expect(
        AttachmentRules.problem(
          'a.DOC',
          Uint8List.fromList([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]),
        ),
        isNull,
      );
      expect(
        AttachmentRules.problem(
          'a.pdf',
          Uint8List.fromList(utf8.encode('%PDF-1.7')),
        ),
        isNull,
      );
      expect(AttachmentRules.problem('m.docm', _docx()), contains('macros'));
      expect(AttachmentRules.problem('x.exe', _docx()), contains('Only Word'));
      expect(
        AttachmentRules.problem(
          'fake.docx',
          Uint8List.fromList(utf8.encode('hi')),
        ),
        contains('damaged'),
      );
      expect(
        AttachmentRules.problem('e.pdf', Uint8List(0)),
        'This file is empty.',
      );
      expect(
        AttachmentRules.problem(
          'big.docx',
          Uint8List(AttachmentRules.maxFileBytes + 1)
            ..setAll(0, [0x50, 0x4b, 3, 4]),
        ),
        contains('10 MB'),
      );
    });

    test('canteen orders take no files', () {
      expect(AttachmentRules.allowedFor(AppConstants.catFood), isFalse);
      expect(AttachmentRules.allowedFor(AppConstants.catPrint), isTrue);
      expect(AttachmentRules.allowedFor(AppConstants.catDocs), isTrue);
    });
  });

  group('upload and download', () {
    test(
      'chunked upload with progress; download returns identical bytes',
      () async {
        final file = _docx(3000);
        final progress = <double>[];
        final a = await AttachmentService.instance.upload(
          'e1',
          PickedAttachment('Chapter 1.docx', file),
          onProgress: progress.add,
        );
        expect(server.calls.where((c) => c['action'] == 'chunk').length, 3);
        expect(progress.last, 1);
        expect(a.name, 'Chapter 1.docx');
        expect(a.size, file.length);
        final back = await AttachmentService.instance.download(a);
        expect(back, file);
      },
    );

    test('network hiccups are retried; refusals are not', () async {
      server.failChunks = 2;
      await AttachmentService.instance.upload(
        'e1',
        PickedAttachment('a.docx', _docx(500)),
      );
      expect(server.calls.where((c) => c['action'] == 'chunk').length, 3);

      server.refuseStart = 403;
      server.calls.clear();
      await expectLater(
        AttachmentService.instance.upload(
          'e1',
          PickedAttachment('a.docx', _docx(500)),
        ),
        throwsA(
          isA<AttachmentException>().having(
            (e) => e.message,
            'message',
            'Refused by server',
          ),
        ),
      );
      expect(server.calls.length, 1, reason: 'a 403 is final');
    });

    test('a failed upload is cleaned up and never reported as done', () async {
      server.failChunks = 99;
      await expectLater(
        AttachmentService.instance.upload(
          'e1',
          PickedAttachment('a.docx', _docx(500)),
        ),
        throwsA(isA<AttachmentException>()),
      );
      await Future<void>.delayed(Duration.zero);
      expect(server.calls.last['action'], 'remove');
      expect(
        (await db.collection('errands/e1/attachments').get()).docs,
        isEmpty,
      );
    });

    test('a corrupted download is rejected, never saved', () async {
      final a = await AttachmentService.instance.upload(
        'e1',
        PickedAttachment('a.docx', _docx(500)),
      );
      server.corruptDownload = true;
      await expectLater(
        AttachmentService.instance.download(a),
        throwsA(isA<AttachmentException>()),
      );
    });
  });

  group('Post New Errand', () {
    Future<void> open(WidgetTester t) async {
      t.view.physicalSize = const Size(390, 2600);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        const MaterialApp(home: PostErrandScreen(student: _req)),
      );
    }

    testWidgets('printing: attach, see name and size, remove; canteen: none', (
      t,
    ) async {
      await open(t);
      expect(
        find.text('Attach document'),
        findsNothing,
        reason: 'canteen order',
      );
      await t.tap(find.text('Printing / Photocopy Pickup'));
      await t.pump();
      expect(find.text('Document to print'), findsOne);
      AttachmentPicker.debugPick = () async => [
        PickedAttachment('Thesis.docx', _docx(2048)),
        PickedAttachment('virus.exe', _docx(10)),
      ];
      await t.tap(find.text('Attach document'));
      await t.pumpAndSettle();
      expect(find.text('Thesis.docx'), findsOne);
      expect(find.textContaining('Word · .docx · 2 KB'), findsOne);
      expect(find.text('virus.exe'), findsNothing);
      expect(find.textContaining('virus.exe: Only Word'), findsOne);
      await t.tap(find.byTooltip('Remove'));
      await t.pump();
      expect(find.text('Thesis.docx'), findsNothing);
    });

    testWidgets('submit: errand created once, file uploaded and linked', (
      t,
    ) async {
      await open(t);
      await t.tap(find.text('Printing / Photocopy Pickup'));
      await t.pump();
      AttachmentPicker.debugPick = () async => [
        PickedAttachment('Thesis.docx', _docx(2500)),
      ];
      await t.tap(find.text('Attach document'));
      await t.pumpAndSettle();
      Future<void> type(String hint, String text) =>
          t.enterText(find.widgetWithText(TextFormField, hint), text);
      await t.enterText(find.byType(TextFormField).first, 'Print my thesis');
      await type('Item details, quantities, name to claim under…', '2 copies');
      await type('Main Canteen, Stall 4', 'Library');
      await type('Library, 2nd Floor', 'CAS');
      await type('95', '30');
      await type('120', '40');
      await t.ensureVisible(find.text('Review & publish'));
      await t.pumpAndSettle();
      await t.tap(find.text('Review & publish'));
      await t.pumpAndSettle();
      expect(find.textContaining('1 file will be uploaded'), findsOne);
      await t.tap(find.text('Publish'));
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      t.takeException(); // the errand page needs real Firebase Auth
      final errands = (await db.collection('errands').get()).docs;
      expect(errands.length, 1, reason: 'one errand, never duplicated');
      final atts =
          (await db
                  .collection('errands/${errands.single.id}/attachments')
                  .get())
              .docs;
      expect(atts.single.data()['name'], 'Thesis.docx');
      expect(atts.single.data()['errandId'], errands.single.id);
    });

    testWidgets('upload failure: Retry uploads it without a new errand', (
      t,
    ) async {
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (c) => TextButton(
              onPressed: () => showUploadDialog(c, 'e1', [
                PickedAttachment('a.docx', _docx(500)),
              ]),
              child: const Text('go'),
            ),
          ),
        ),
      );
      server.failChunks = 3;
      await t.tap(find.text('go'));
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(find.text('Some files did not upload'), findsOne);
      expect(
        find.text('Upload failed', findRichText: true).evaluate().isNotEmpty ||
            find.textContaining('Upload failed').evaluate().isNotEmpty,
        isTrue,
      );
      server.failChunks = 0;
      await t.tap(find.text('Retry'));
      for (var i = 0; i < 30; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      expect(find.text('Some files did not upload'), findsNothing);
      expect(server.calls.where((c) => c['action'] == 'finish').length, 1);
      expect(
        (await db.collection('errands/e1/attachments').get()).docs.length,
        1,
      );
    });
  });

  group('errand page', () {
    Widget host(ErrandModel e, String uid) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: ErrandAttachmentsCard(errand: e, viewerUid: uid),
        ),
      ),
    );

    testWidgets('other runners only see that files exist', (t) async {
      await t.pumpWidget(host(_errand(status: 'posted', count: 2), 'someone'));
      expect(find.textContaining('2 files attached'), findsOne);
      expect(find.byTooltip('Download document'), findsNothing);
    });

    testWidgets('assigned runner downloads the original file', (t) async {
      final file = _docx(2500);
      late AttachmentModel a;
      await t.runAsync(() async {
        a = await AttachmentService.instance.upload(
          'e1',
          PickedAttachment('Thesis.docx', file),
        );
      });
      final saved = <(String, Uint8List)>[];
      ReportSaver.debugSave = (n, b) async {
        saved.add((n, b));
        return SavedTo.browser;
      };
      await t.pumpWidget(host(_errand(), 'run'));
      await t.pumpAndSettle();
      expect(find.text('Thesis.docx'), findsOne);
      expect(find.textContaining('Word · .docx'), findsOne);
      await t.tap(find.byTooltip('Download document'));
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 100));
      }
      expect(saved.single.$1, 'Thesis.docx');
      expect(saved.single.$2, file);
      expect(a.sha256, sha256.convert(file).toString());
      expect(find.text('Downloaded Thesis.docx.'), findsOne);
      expect(
        find.byTooltip('Remove'),
        findsNothing,
        reason: 'runner cannot remove',
      );
    });
  });
}
