import 'package:flutter/material.dart';

import '../../models/social_models.dart';
import '../../services/auth_service.dart';
import '../../services/push_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../errands/errand_actions.dart';

class ChatScreen extends StatefulWidget {
  final String chatId; // = errand id
  final String title;
  final String otherUid;

  /// Overrides the signed-in user so tests can act as either participant.
  @visibleForTesting
  final String? meUid;

  const ChatScreen({
    super.key,
    required this.chatId,
    required this.title,
    required this.otherUid,
    this.meUid,
  });
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  late final String _me =
      widget.meUid ?? AuthService.instance.currentUser!.uid;
  bool _sending = false;
  int _lastCount = 0;

  @override
  void initState() {
    super.initState();
    SocialService.instance.markChatRead(widget.chatId, _me);
    PushService.instance.enterChat(widget.chatId);
  }

  @override
  void dispose() {
    PushService.instance.leaveChat(widget.chatId);
    SocialService.instance.markChatRead(widget.chatId, _me);
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final t = _text.text.trim();
    if (t.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await SocialService.instance.sendMessage(
        chatId: widget.chatId,
        senderId: _me,
        toUid: widget.otherUid,
        text: t,
      );
      _text.clear();
      _toBottom();
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// The list is bottom-anchored (`reverse: true`), so offset 0 is the
  /// latest message.
  bool get _nearBottom => !_scroll.hasClients || _scroll.offset < 120;

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients && _scroll.offset > 0) {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// A timestamp separates messages more than 10 minutes apart.
  static bool _startsTimeBlock(List<ChatMessage> msgs, int i) =>
      i == 0 || msgs[i].createdAt - msgs[i - 1].createdAt > 600000;

  /// A new bubble group starts on a sender change or a timestamp.
  static bool _startsGroup(List<ChatMessage> msgs, int i) =>
      _startsTimeBlock(msgs, i) || msgs[i].senderId != msgs[i - 1].senderId;

  @override
  Widget build(BuildContext context) {
    return AppShell(
      title: 'Chat',
      showBack: true,
      maxWidth: 760,
      actions: [
        IconButton(
          tooltip: 'Open errand',
          onPressed: () => openErrand(context, widget.chatId),
          icon: const Icon(Icons.assignment_outlined),
        ),
      ],
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            color: AppColors.primaryLight,
            child: Text(
              widget.title,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.primary,
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<List<ChatMessage>>(
              stream: SocialService.instance.watchMessages(widget.chatId),
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(child: Text(errText(snap.error!)));
                }
                if (!snap.hasData) return const Loading();
                final msgs = snap.data!; // oldest → newest
                if (msgs.length != _lastCount) {
                  final grew = msgs.length > _lastCount;
                  _lastCount = msgs.length;
                  SocialService.instance.markChatRead(widget.chatId, _me);
                  // Follow new messages only when they are mine or the
                  // reader is already at the bottom; never yank someone
                  // who scrolled up to read history.
                  if (grew && (msgs.last.senderId == _me || _nearBottom)) {
                    _toBottom();
                  }
                }
                if (msgs.isEmpty) {
                  return const EmptyState(
                    icon: Icons.forum_outlined,
                    title: 'Say hello',
                    message:
                        'Coordinate pickup details here. Keep it about the errand '
                        'and never share passwords or OTPs.',
                  );
                }
                // `reverse` only anchors the list to the bottom edge (like
                // Messenger): the conversation still reads oldest at the top
                // to newest at the bottom, and it opens on the latest message.
                return ListView.builder(
                  controller: _scroll,
                  reverse: true,
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  itemCount: msgs.length,
                  itemBuilder: (context, r) {
                    final i = msgs.length - 1 - r;
                    final m = msgs[i];
                    final showTime = _startsTimeBlock(msgs, i);
                    return _MessageRow(
                      message: m,
                      mine: m.senderId == _me,
                      showTime: showTime,
                      firstInGroup: _startsGroup(msgs, i),
                      lastInGroup:
                          i == msgs.length - 1 || _startsGroup(msgs, i + 1),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(top: BorderSide(color: AppColors.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 1000,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: const InputDecoration(
                        hintText: 'Type a message',
                        counterText: '',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'Send',
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// One chat bubble, plus the timestamp above it when it opens a time block.
/// Consecutive bubbles from the same sender sit close together and share
/// tighter inner corners, Messenger-style.
class _MessageRow extends StatelessWidget {
  final ChatMessage message;
  final bool mine;
  final bool showTime;
  final bool firstInGroup;
  final bool lastInGroup;

  const _MessageRow({
    required this.message,
    required this.mine,
    required this.showTime,
    required this.firstInGroup,
    required this.lastInGroup,
  });

  @override
  Widget build(BuildContext context) {
    const big = Radius.circular(18);
    const small = Radius.circular(5);
    final radius = mine
        ? BorderRadius.only(
            topLeft: big,
            bottomLeft: big,
            topRight: firstInGroup ? big : small,
            bottomRight: lastInGroup ? big : small,
          )
        : BorderRadius.only(
            topRight: big,
            bottomRight: big,
            topLeft: firstInGroup ? big : small,
            bottomLeft: lastInGroup ? big : small,
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showTime)
          Padding(
            padding: const EdgeInsets.only(top: 14, bottom: 6),
            child: Text(
              fmtDateTime(message.createdAt),
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: AppColors.textMuted,
              ),
            ),
          ),
        Padding(
          padding: EdgeInsets.only(
            top: firstInGroup && !showTime ? 10 : 2,
            left: mine ? 56 : 0,
            right: mine ? 0 : 56,
          ),
          child: Align(
            alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: mine ? AppColors.primary : Colors.white,
                borderRadius: radius,
                border: mine ? null : Border.all(color: AppColors.border),
              ),
              child: Text(
                message.text,
                style: TextStyle(
                  color: mine ? Colors.white : AppColors.text,
                  height: 1.35,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Opens the conversation [chatId] for [uid] (used when a message
/// notification is tapped). Shows a message if the chat is not available.
Future<void> openChatById(
  BuildContext context,
  String chatId,
  String uid,
) async {
  try {
    final c = await SocialService.instance.getChat(chatId);
    if (!context.mounted) return;
    if (c == null || !c.participants.contains(uid)) {
      showMsg(context, 'This conversation is no longer available.');
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ChatScreen(
          chatId: c.id,
          title: '${c.errandNumber} · ${c.errandTitle}',
          otherUid: c.participants.firstWhere((p) => p != uid, orElse: () => ''),
        ),
      ),
    );
  } catch (e) {
    if (context.mounted) showMsg(context, errText(e));
  }
}
