import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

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
  final _focus = FocusNode();
  late final String _me = widget.meUid ?? AuthService.instance.currentUser!.uid;

  // Made once per screen (and again on Retry), never on rebuild: a new
  // stream on every rebuild flashed the spinner and lost the scroll spot.
  late Stream<List<ChatMessage>> _messages;
  late Stream<ChatThread?> _thread;
  List<ChatMessage> _latest = const [];
  int _lastCount = 0;
  int _seenUpTo = 0;
  bool _slow = false;
  Timer? _slowTimer;

  @override
  void initState() {
    super.initState();
    _listen();
    _focus.onKeyEvent = _onKey;
    SocialService.instance.markChatRead(widget.chatId, _me);
    PushService.instance.enterChat(widget.chatId);
  }

  void _listen() {
    _messages = SocialService.instance.watchMessages(widget.chatId);
    _thread = SocialService.instance.watchChat(widget.chatId);
    _slow = false;
    _slowTimer?.cancel();
    // Offline with nothing saved on the phone: say so instead of spinning.
    _slowTimer = Timer(const Duration(seconds: 12), () {
      if (mounted && _lastCount == 0 && _latest.isEmpty) {
        setState(() => _slow = true);
      }
    });
  }

  void _retry() => setState(_listen);

  @override
  void dispose() {
    _slowTimer?.cancel();
    PushService.instance.leaveChat(widget.chatId);
    SocialService.instance.markChatRead(
      widget.chatId,
      _me,
      seenUpTo: _seenUpTo,
    );
    _text.dispose();
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Enter sends on a computer keyboard; Shift+Enter starts a new line.
  /// Phone keyboards insert a new line and the Send button sends.
  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is KeyDownEvent &&
        (e.logicalKey == LogicalKeyboardKey.enter ||
            e.logicalKey == LogicalKeyboardKey.numpadEnter) &&
        !HardwareKeyboard.instance.isShiftPressed) {
      _send();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  /// Shows the message at once and clears the box; the save finishes in
  /// the background (also offline). Clearing first means a double tap or a
  /// repeated Enter finds an empty box, so nothing is sent twice.
  void _send() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    _text.clear();
    final last = _latest.isEmpty ? null : _latest.last;
    SocialService.instance
        .sendMessage(
          chatId: widget.chatId,
          senderId: _me,
          toUid: widget.otherUid,
          text: t,
          messageId: SocialService.instance.newMessageId(widget.chatId),
          firstInBurst: last == null || last.senderId != _me,
          errandNumber: widget.title.split(' · ').first,
        )
        .catchError((Object e) {
          if (!mounted) return;
          // Give the text back so it can be sent again.
          if (_text.text.trim().isEmpty) _text.text = t;
          showMsg(context, 'Message not sent. ${errText(e)}');
        });
    _toBottom();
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

  /// Called for every new list of messages (not on other rebuilds).
  void _onMessages(List<ChatMessage> msgs) {
    _latest = msgs;
    if (msgs.length == _lastCount) return;
    final grew = msgs.length > _lastCount;
    _lastCount = msgs.length;
    if (msgs.isEmpty) return;
    for (final m in msgs) {
      if (m.createdAt > _seenUpTo) _seenUpTo = m.createdAt;
    }
    SocialService.instance.markChatRead(
      widget.chatId,
      _me,
      seenUpTo: _seenUpTo,
    );
    // Follow new messages only when they are mine or the reader is already
    // at the bottom; never yank someone who scrolled up to read history.
    if (grew && (msgs.last.senderId == _me || _nearBottom)) _toBottom();
  }

  /// A timestamp separates messages more than 10 minutes apart.
  static bool _startsTimeBlock(List<ChatMessage> msgs, int i) =>
      i == 0 || msgs[i].at - msgs[i - 1].at > 600000;

  /// A new bubble group starts on a sender change or a timestamp.
  static bool _startsGroup(List<ChatMessage> msgs, int i) =>
      _startsTimeBlock(msgs, i) || msgs[i].senderId != msgs[i - 1].senderId;

  /// "Sending…", "Sent" or "Seen" under my latest message, like Messenger.
  String? _status(List<ChatMessage> msgs, int i, ChatThread? chat) {
    final m = msgs[i];
    if (m.senderId != _me) return null;
    if (m.pending) return 'Sending…';
    if (i != msgs.length - 1) return null;
    final seen = chat?.readAt[widget.otherUid] ?? 0;
    return seen >= m.createdAt ? 'Seen' : 'Sent';
  }

  Widget _list(List<ChatMessage> msgs) => StreamBuilder<ChatThread?>(
    stream: _thread,
    builder: (context, tSnap) {
      final chat = tSnap.data;
      return ListView.builder(
        controller: _scroll,
        reverse: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
        itemCount: msgs.length,
        itemBuilder: (context, r) {
          final i = msgs.length - 1 - r;
          final m = msgs[i];
          return _MessageRow(
            key: ValueKey(m.id),
            message: m,
            mine: m.senderId == _me,
            showTime: _startsTimeBlock(msgs, i),
            firstInGroup: _startsGroup(msgs, i),
            lastInGroup: i == msgs.length - 1 || _startsGroup(msgs, i + 1),
            status: _status(msgs, i, chat),
          );
        },
      );
    },
  );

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
              stream: _messages,
              builder: (context, snap) {
                if (snap.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            "Couldn't load messages. ${errText(snap.error!)}",
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: _retry,
                            icon: const Icon(Icons.refresh_rounded),
                            label: const Text('Try again'),
                          ),
                        ],
                      ),
                    ),
                  );
                }
                if (!snap.hasData) {
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const CircularProgressIndicator(),
                        if (_slow) ...[
                          const SizedBox(height: 16),
                          const Text(
                            'Still connecting. Check your internet.',
                            style: TextStyle(color: AppColors.textMuted),
                          ),
                          TextButton(
                            onPressed: _retry,
                            child: const Text('Try again'),
                          ),
                        ],
                      ],
                    ),
                  );
                }
                final msgs = snap.data!; // oldest → newest
                _onMessages(msgs);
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
                return _list(msgs);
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
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _text,
                      focusNode: _focus,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: 1000,
                      keyboardType: TextInputType.multiline,
                      textInputAction: TextInputAction.newline,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(
                        hintText: 'Type a message',
                        counterText: '',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ValueListenableBuilder<TextEditingValue>(
                    valueListenable: _text,
                    builder: (context, v, _) => IconButton.filled(
                      tooltip: 'Send',
                      onPressed: v.text.trim().isEmpty ? null : _send,
                      icon: const Icon(Icons.send_rounded),
                    ),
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

  /// "Sending…", "Sent" or "Seen" (my messages only).
  final String? status;

  const _MessageRow({
    super.key,
    required this.message,
    required this.mine,
    required this.showTime,
    required this.firstInGroup,
    required this.lastInGroup,
    this.status,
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
              fmtDateTime(message.at),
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
                color: mine
                    ? AppColors.primary.withValues(
                        alpha: message.pending ? 0.7 : 1,
                      )
                    : Colors.white,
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
        if (status != null)
          Padding(
            padding: const EdgeInsets.only(top: 3, right: 4),
            child: Text(
              status!,
              textAlign: TextAlign.right,
              style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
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
          otherUid: c.participants.firstWhere(
            (p) => p != uid,
            orElse: () => '',
          ),
        ),
      ),
    );
  } catch (e) {
    if (context.mounted) showMsg(context, errText(e));
  }
}
