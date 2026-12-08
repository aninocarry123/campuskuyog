// Loading, success and failure feedback: the shared "Please wait" helper,
// the automatic "Try again" on failed lists, and marking many
// notifications read.
import 'dart:async';

import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/social_models.dart';
import 'package:my_app/services/social_service.dart';
import 'package:my_app/utils/ui.dart';
import 'package:my_app/widgets/common.dart';

Widget _host(void Function(BuildContext) onTap) => MaterialApp(
  home: Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(
          onPressed: () => onTap(context),
          child: const Text('go'),
        ),
      ),
    ),
  ),
);

void main() {
  group('runWithProgress', () {
    testWidgets('shows "Please wait" while working, then the success message', (
      t,
    ) async {
      final done = Completer<void>();
      bool? result;
      await t.pumpWidget(
        _host((c) async {
          result = await runWithProgress(
            c,
            () => done.future,
            success: 'Saved.',
          );
        }),
      );
      await t.tap(find.text('go'));
      await t.pump();
      expect(find.text('Please wait…'), findsOne);
      expect(find.byType(CircularProgressIndicator), findsOne);

      done.complete();
      await t.pumpAndSettle();
      expect(find.text('Please wait…'), findsNothing);
      expect(find.text('Saved.'), findsOne);
      expect(result, isTrue);
    });

    testWidgets('blocks a second tap while the first action runs', (t) async {
      final done = Completer<void>();
      var runs = 0;
      await t.pumpWidget(
        _host(
          (c) => runWithProgress(c, () {
            runs++;
            return done.future;
          }),
        ),
      );
      await t.tap(find.text('go'));
      await t.pump();
      // The dialog's barrier covers the button.
      await t.tap(find.text('go'), warnIfMissed: false);
      await t.pump();
      expect(runs, 1);
      done.complete();
      await t.pumpAndSettle();
    });

    testWidgets('shows a readable error, never the raw exception', (t) async {
      bool? result;
      await t.pumpWidget(
        _host((c) async {
          result = await runWithProgress(
            c,
            () async =>
                throw StateError('This errand can no longer be edited.'),
          );
        }),
      );
      await t.tap(find.text('go'));
      await t.pumpAndSettle();
      expect(find.text('This errand can no longer be edited.'), findsOne);
      expect(find.text('Please wait…'), findsNothing);
      expect(result, isFalse);
    });

    testWidgets('never waits forever: stops after the timeout', (t) async {
      bool? result;
      await t.pumpWidget(
        _host((c) async {
          result = await runWithProgress(
            c,
            () => Completer<void>().future, // never finishes
            timeout: const Duration(seconds: 5),
          );
        }),
      );
      await t.tap(find.text('go'));
      await t.pump();
      expect(find.text('Please wait…'), findsOne);
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(find.text('Please wait…'), findsNothing);
      expect(find.textContaining('too slow or offline'), findsOne);
      expect(result, isFalse);
    });
  });

  group('failed lists offer "Try again"', () {
    testWidgets('a list made inside build subscribes again on retry', (
      t,
    ) async {
      var subscriptions = 0;
      var fail = true;
      Stream<int> source() {
        subscriptions++;
        return fail
            ? Stream.error(StateError('Could not load.'))
            : Stream.value(7);
      }

      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => StreamBuilder<int>(
                stream: source(),
                builder: (context, snap) {
                  if (snap.hasError) return ErrorState(snap.error!);
                  if (!snap.hasData) return const Loading();
                  return Text('value ${snap.data}');
                },
              ),
            ),
          ),
        ),
      );
      await t.pump();
      expect(find.text('Could not load.'), findsOne);
      expect(find.text('Try again'), findsOne);

      fail = false;
      await t.tap(find.text('Try again'));
      await t.pump();
      await t.pump();
      expect(subscriptions, 2);
      expect(find.text('value 7'), findsOne);
    });

    testWidgets('an explicit retry is used when given', (t) async {
      var retried = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ErrorState(StateError('x'), onRetry: () => retried++),
          ),
        ),
      );
      await t.tap(find.text('Try again'));
      expect(retried, 1);
    });

    test('a timeout is explained in plain words', () {
      expect(
        errText(TimeoutException('slow')),
        contains('too slow or offline'),
      );
    });
  });

  test('marks more than 500 notifications read (several batches)', () async {
    final db = FakeFirebaseFirestore();
    SocialService.testDb = db;
    final list = <AppNotification>[];
    for (var i = 0; i < 620; i++) {
      final ref = db.collection('notifications').doc('n$i');
      final n = AppNotification(
        id: ref.id,
        toUid: 'u1',
        fromUid: 'u2',
        type: 'system',
        title: 'T',
        body: 'B',
        read: false,
        createdAt: i,
      );
      await ref.set(n.toMap());
      list.add(n);
    }
    await SocialService.instance.markAllRead(list);
    final unread = await db
        .collection('notifications')
        .where('read', isEqualTo: false)
        .get();
    expect(unread.docs, isEmpty);
    expect((await db.collection('notifications').get()).docs, hasLength(620));
    SocialService.testDb = null;
  });
}
