// Chat layout: Messenger-style flow (oldest at top, newest at the bottom,
// right above the input), sides per sender, and scroll-follow rules,
// exercised as two different users against an in-memory Firestore.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/screens/inbox/chat_screen.dart';
import 'package:my_app/services/social_service.dart';

const _chat = 'E1009';
const _ana = 'ana';
const _ben = 'ben';

Future<void> _say(String from, String text) async {
  // Keep timestamps distinct so ordering is deterministic.
  await Future<void>.delayed(const Duration(milliseconds: 2));
  await SocialService.instance.sendMessage(
    chatId: _chat,
    senderId: from,
    toUid: from == _ana ? _ben : _ana,
    text: text,
  );
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 10; i++) {
    await t.pump(const Duration(milliseconds: 60));
  }
}

Widget _screenFor(String me) => MaterialApp(
  home: ChatScreen(
    chatId: _chat,
    title: 'E1009 · Jollibee',
    otherUid: me == _ana ? _ben : _ana,
    meUid: me,
  ),
);

double _top(WidgetTester t, String text) => t.getTopLeft(find.text(text)).dy;

void main() {
  setUp(() async {
    final db = FakeFirebaseFirestore();
    SocialService.testDb = db;
    // The chat thread exists once an errand is accepted.
    await db.collection('chats').doc(_chat).set({
      'errandNumber': _chat,
      'participants': [_ana, _ben],
    });
  });

  Future<void> open(WidgetTester t, String me, {Size? size}) async {
    t.view.physicalSize = size ?? const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(_screenFor(me));
    await _settle(t);
  }

  testWidgets('short chat sits at the bottom, oldest first, sides per user', (
    t,
  ) async {
    await t.runAsync(() async {
      await _say(_ana, 'tara');
      await _say(_ana, 'pataka ka boi');
      await _say(_ben, 'meet up sumbagay');
    });
    await open(t, _ana);

    // Chronological, top to bottom.
    expect(_top(t, 'tara'), lessThan(_top(t, 'pataka ka boi')));
    expect(_top(t, 'pataka ka boi'), lessThan(_top(t, 'meet up sumbagay')));

    // Latest message hugs the input instead of floating at the top.
    final input = t.getTopLeft(find.byType(TextField)).dy;
    final last = t.getBottomLeft(find.text('meet up sumbagay')).dy;
    expect(input - last, lessThan(60));

    // Ana's on the right, Ben's on the left.
    final mid = 390 / 2;
    expect(t.getCenter(find.text('tara')).dx, greaterThan(mid));
    expect(t.getCenter(find.text('meet up sumbagay')).dx, lessThan(mid));
    expect(t.takeException(), isNull);
  });

  testWidgets('the other user sees the same order on the opposite sides', (
    t,
  ) async {
    await t.runAsync(() async {
      await _say(_ana, 'tara');
      await _say(_ben, 'meet up sumbagay');
    });
    await open(t, _ben);
    expect(_top(t, 'tara'), lessThan(_top(t, 'meet up sumbagay')));
    expect(t.getCenter(find.text('tara')).dx, lessThan(195));
    expect(t.getCenter(find.text('meet up sumbagay')).dx, greaterThan(195));
  });

  testWidgets('long chat opens on the latest message', (t) async {
    await t.runAsync(() async {
      for (var i = 1; i <= 40; i++) {
        await _say(i.isEven ? _ana : _ben, 'message $i');
      }
    });
    await open(t, _ana);
    expect(find.text('message 40'), findsOneWidget);
    expect(find.text('message 1'), findsNothing); // scrolled off the top

    // Scrolling up reveals older history.
    await t.drag(find.byType(ListView), const Offset(0, 3000));
    await _settle(t);
    expect(find.text('message 1'), findsOneWidget);
  });

  testWidgets('sending and receiving land at the bottom', (t) async {
    await t.runAsync(() => _say(_ben, 'hello'));
    await open(t, _ana);

    await t.enterText(find.byType(TextField), 'on my way');
    await t.runAsync(() async {
      await t.tap(find.byTooltip('Send'));
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await _settle(t);
    expect(_top(t, 'hello'), lessThan(_top(t, 'on my way')));

    await t.runAsync(() => _say(_ben, 'ok see you'));
    await _settle(t);
    expect(_top(t, 'on my way'), lessThan(_top(t, 'ok see you')));
    expect(t.getCenter(find.text('ok see you')).dx, lessThan(195));
  });

  testWidgets('reading older messages is not interrupted by new ones', (
    t,
  ) async {
    await t.runAsync(() async {
      for (var i = 1; i <= 40; i++) {
        await _say(_ben, 'message $i');
      }
    });
    await open(t, _ana);
    await t.drag(find.byType(ListView), const Offset(0, 3000));
    await _settle(t);
    expect(find.text('message 1'), findsOneWidget);

    await t.runAsync(() => _say(_ben, 'new one'));
    await _settle(t);
    expect(find.text('new one'), findsNothing); // stayed up in history
  });

  testWidgets('keyboard shrinks the chat and keeps the input visible', (
    t,
  ) async {
    await t.runAsync(() async {
      for (var i = 1; i <= 20; i++) {
        await _say(_ben, 'message $i');
      }
    });
    await open(t, _ana);
    t.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(t.view.resetViewInsets);
    await _settle(t);

    final inputBottom = t.getBottomLeft(find.byType(TextField)).dy;
    expect(inputBottom, lessThanOrEqualTo(844 - 300));
    expect(find.text('message 20'), findsOneWidget);
    expect(
      t.getBottomLeft(find.text('message 20')).dy,
      lessThan(t.getTopLeft(find.byType(TextField)).dy),
    );
    expect(t.takeException(), isNull);
  });
}
