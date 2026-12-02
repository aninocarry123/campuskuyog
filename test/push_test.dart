// App side of phone push: what the app asks the push backend to send, and
// when it shows a push while open. The backend's own checks (sender,
// chat membership, settings, duplicates, dead tokens) are tested in
// netlify/test/push-core.test.js.
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_app/screens/inbox/chat_screen.dart';
import 'package:my_app/services/push_service.dart';
import 'package:my_app/services/social_service.dart';

void main() {
  late FakeFirebaseFirestore db;
  late List<Map<String, String>> requests;

  setUp(() async {
    db = FakeFirebaseFirestore();
    SocialService.testDb = db;
    requests = [];
    PushService.debugSend = (body) async => requests.add(body);
    await db.collection('chats').doc('e1').set({
      'participants': ['req', 'run'],
      'errandNumber': 'E1009',
      'errandTitle': 'Jollibee',
      'lastSender': '',
    });
  });
  tearDown(() => PushService.debugSend = null);

  Future<void> flush() => Future<void>.delayed(Duration.zero);

  group('what gets pushed', () {
    test('each saved message is pushed by its id', () async {
      final social = SocialService.instance;
      await social.sendMessage(
        chatId: 'e1',
        senderId: 'req',
        toUid: 'run',
        text: 'At the gate',
      );
      await social.sendMessage(
        chatId: 'e1',
        senderId: 'req',
        toUid: 'run',
        text: 'Blue shirt',
      );
      await flush();
      final msgs = await db.collection('chats/e1/messages').get();
      final pushed = requests.where((r) => r['kind'] == 'message').toList();
      expect(pushed, hasLength(2), reason: 'one push per message');
      expect(
        pushed.map((r) => r['messageId']).toSet(),
        msgs.docs.map((d) => d.id).toSet(),
        reason: 'only ids of messages that were actually saved',
      );
      expect(pushed.every((r) => r['chatId'] == 'e1'), isTrue);
      // The request carries ids only, never the sender or the text.
      expect(pushed.first.keys.toSet(), {'kind', 'chatId', 'messageId'});
      // Message notifications are not pushed a second time.
      expect(requests.where((r) => r['kind'] == 'notification'), isEmpty);
    });

    test('an empty message is neither saved nor pushed', () async {
      await SocialService.instance.sendMessage(
        chatId: 'e1',
        senderId: 'req',
        toUid: 'run',
        text: '   ',
      );
      await flush();
      expect(requests, isEmpty);
    });

    test('errand updates are pushed by notification id', () async {
      await SocialService.instance.notify(
        toUid: 'req',
        fromUid: 'run',
        type: 'started',
        title: 'Errand started',
        body: 'E1009: your runner started.',
        errandId: 'e1',
      );
      await flush();
      final saved = await db.collection('notifications').get();
      expect(requests, [
        {'kind': 'notification', 'id': saved.docs.single.id},
      ]);
    });

    test('nothing is pushed to yourself', () async {
      await SocialService.instance.notify(
        toUid: 'req',
        fromUid: 'req',
        type: 'started',
        title: 't',
        body: 'b',
        errandId: 'e1',
      );
      await flush();
      expect(requests, isEmpty);
    });
  });

  group('while the app is open', () {
    test('the chat being read is not announced again', () {
      expect(
        PushService.shouldShowInForeground(
          type: 'message',
          chatId: 'e1',
          activeChatId: 'e1',
        ),
        isFalse,
      );
      expect(
        PushService.shouldShowInForeground(
          type: 'message',
          chatId: 'e2',
          activeChatId: 'e1',
        ),
        isTrue,
        reason: 'another conversation',
      );
      expect(
        PushService.shouldShowInForeground(
          type: 'started',
          chatId: null,
          activeChatId: 'e1',
        ),
        isTrue,
      );
    });

    testWidgets('opening a chat marks it as the one on screen', (t) async {
      final push = PushService.instance;
      await t.pumpWidget(
        const MaterialApp(
          home: ChatScreen(
            chatId: 'e1',
            title: 'E1009 · Jollibee',
            otherUid: 'run',
            meUid: 'req',
          ),
        ),
      );
      await t.pump();
      expect(push.activeChatId, 'e1');
      await t.pumpWidget(const MaterialApp(home: SizedBox()));
      await t.pump();
      expect(push.activeChatId, isNull);
    });
  });

  test('a tapped notification names the right screen', () {
    final chat = PushTarget.fromData({
      'type': 'message',
      'chatId': 'e1',
      'errandId': 'e1',
    })!;
    expect(chat.isChat, isTrue);
    expect(chat.id, 'e1');
    final errand = PushTarget.fromData({'type': 'started', 'errandId': 'e7'})!;
    expect(errand.isChat, isFalse);
    expect(errand.id, 'e7');
    expect(PushTarget.fromData({'type': 'message'}), isNull);
  });
}
