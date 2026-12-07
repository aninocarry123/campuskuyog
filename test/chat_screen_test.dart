// Chat layout: Messenger-style flow (oldest at top, newest at the bottom,
// right above the input), sides per sender, and scroll-follow rules,
// exercised as two different users against an in-memory Firestore.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/models/social_models.dart';
import 'package:my_app/screens/inbox/chat_screen.dart';
import 'package:my_app/services/push_service.dart';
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

late FakeFirebaseFirestore db;

CollectionReference<Map<String, dynamic>> _msgs([String chat = _chat]) =>
    db.collection('chats').doc(chat).collection('messages');

Future<List<Map<String, dynamic>>> _saved(WidgetTester t) async =>
    (await t.runAsync(() => _msgs().get()))!.docs.map((d) => d.data()).toList();

void main() {
  setUp(() async {
    db = FakeFirebaseFirestore();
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
    await t.pump(); // the Send button turns on once there is text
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

  group('sending', () {
    Future<void> typeAndSend(WidgetTester t, String text) async {
      await t.enterText(find.byType(TextField), text);
      await t.pump();
      await t.runAsync(() async {
        await t.tap(find.byTooltip('Send'));
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await _settle(t);
    }

    testWidgets('box clears at once and a double tap sends one message', (
      t,
    ) async {
      await open(t, _ana);
      await t.enterText(find.byType(TextField), 'nasa gate na ko');
      await t.pump();
      await t.runAsync(() async {
        await t.tap(find.byTooltip('Send'));
        await t.tap(find.byTooltip('Send'), warnIfMissed: false);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await _settle(t);
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, '');
      final saved = await _saved(t);
      expect(saved.map((m) => m['text']), ['nasa gate na ko']);
      expect(saved.single['senderId'], _ana);
      expect(saved.single['sentAt'], isA<Timestamp>());
      expect(find.text('nasa gate na ko'), findsOneWidget);
    });

    testWidgets('empty or blank messages cannot be sent', (t) async {
      await open(t, _ana);
      IconButton send() => t.widget<IconButton>(
        find.ancestor(
          of: find.byIcon(Icons.send_rounded),
          matching: find.byType(IconButton),
        ),
      );
      expect(send().onPressed, isNull);
      await t.enterText(find.byType(TextField), '   \n  ');
      await t.pump();
      expect(send().onPressed, isNull);
      await t.runAsync(() async {
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      expect(await _saved(t), isEmpty);
    });

    testWidgets('Enter sends; Shift+Enter starts a new line', (t) async {
      await open(t, _ana);
      await t.tap(find.byType(TextField));
      await t.enterText(find.byType(TextField), 'line one');
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.pump();
      expect(await _saved(t), isEmpty, reason: 'Shift+Enter must not send');
      await t.enterText(find.byType(TextField), 'line one\nline two');
      await t.runAsync(() async {
        await t.sendKeyEvent(LogicalKeyboardKey.enter);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await _settle(t);
      expect((await _saved(t)).single['text'], 'line one\nline two');
      expect(find.text('line one\nline two'), findsOneWidget);
    });

    testWidgets('my latest message says Sent, then Seen once read', (t) async {
      await open(t, _ana);
      await typeAndSend(t, 'andito na ko');
      expect(find.text('Sent'), findsOneWidget);
      expect(find.text('Seen'), findsNothing);
      await t.runAsync(
        () => SocialService.instance.markChatRead(
          _chat,
          _ben,
          seenUpTo: DateTime.now().millisecondsSinceEpoch + 1000,
        ),
      );
      await _settle(t);
      expect(find.text('Seen'), findsOneWidget);
      expect(find.text('Sent'), findsNothing);
    });
  });

  testWidgets('order follows the server time, not a wrong phone clock', (
    t,
  ) async {
    final base = DateTime(2026, 12, 7, 9);
    await t.runAsync(() async {
      // Ben's phone clock is an hour fast: by createdAt his reply would
      // jump above Ana's question.
      await _msgs().doc('a').set({
        'senderId': _ana,
        'text': 'asa ka?',
        'createdAt': base.millisecondsSinceEpoch,
        'sentAt': Timestamp.fromDate(base),
      });
      await _msgs().doc('b').set({
        'senderId': _ben,
        'text': 'library ko',
        'createdAt': base
            .add(const Duration(hours: 1, minutes: 1))
            .millisecondsSinceEpoch,
        'sentAt': Timestamp.fromDate(base.add(const Duration(minutes: 1))),
      });
      // An older message saved before sentAt existed still shows.
      await _msgs().doc('c').set({
        'senderId': _ana,
        'text': 'old one',
        'createdAt': base
            .subtract(const Duration(minutes: 5))
            .millisecondsSinceEpoch,
      });
    });
    await open(t, _ana);
    expect(_top(t, 'old one'), lessThan(_top(t, 'asa ka?')));
    expect(_top(t, 'asa ka?'), lessThan(_top(t, 'library ko')));
  });

  testWidgets('reading clears unread even when the sender clock runs ahead', (
    t,
  ) async {
    final ahead = DateTime.now().millisecondsSinceEpoch + 3600000;
    await t.runAsync(() async {
      await _msgs().doc('x').set({
        'senderId': _ben,
        'text': 'hello from the future',
        'createdAt': ahead,
      });
      await db.collection('chats').doc(_chat).update({
        'lastMessage': 'hello from the future',
        'lastSender': _ben,
        'lastAt': ahead,
        'readAt': <String, int>{},
      });
    });
    await open(t, _ana);
    final chat = await t.runAsync(() => SocialService.instance.getChat(_chat));
    expect(chat!.unreadFor(_ana), isFalse);
  });

  testWidgets('each conversation shows only its own messages', (t) async {
    await t.runAsync(() async {
      await db.collection('chats').doc('E2000').set({
        'errandNumber': 'E2000',
        'participants': [_ana, 'carl'],
      });
      await _say(_ben, 'about E1009');
      await _msgs('E2000').doc('m').set({
        'senderId': 'carl',
        'text': 'about E2000',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      });
    });
    await open(t, _ana);
    expect(find.text('about E1009'), findsOneWidget);
    expect(PushService.instance.activeChatId, _chat);

    final nav = t.state<NavigatorState>(find.byType(Navigator));
    nav.push(
      MaterialPageRoute<void>(
        builder: (_) => const ChatScreen(
          chatId: 'E2000',
          title: 'E2000 · Printing',
          otherUid: 'carl',
          meUid: _ana,
        ),
      ),
    );
    await _settle(t);
    expect(find.text('about E2000'), findsOneWidget);
    expect(find.text('about E1009'), findsNothing);
    expect(PushService.instance.activeChatId, 'E2000');

    nav.pop();
    await _settle(t);
    expect(find.text('about E1009'), findsOneWidget);
    expect(find.text('about E2000'), findsNothing);
    // Back on the first chat: it still counts as open (no pop-ups for it).
    expect(PushService.instance.activeChatId, _chat);
  });

  test('a message still on its way is marked pending and sorts by time', () {
    final m = ChatMessage.fromMap('p', {
      'senderId': _ana,
      'text': 'hi',
      'createdAt': 5,
    }, pending: true);
    expect(m.pending, isTrue);
    expect(m.at, 5);
    final list = [
      ChatMessage.fromMap('b', {'createdAt': 9, 'sentAt': Timestamp(1, 0)}),
      m,
    ]..sort(ChatMessage.compare);
    expect(list.first.id, 'p'); // 5 ms < 1 s
  });
}
