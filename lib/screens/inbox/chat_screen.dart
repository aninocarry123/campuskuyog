import 'package:flutter/material.dart';

import '../../models/social_models.dart';
import '../../services/auth_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../errands/errand_actions.dart';

class ChatScreen extends StatefulWidget {
  final String chatId; // = errand id
  final String title;
  final String otherUid;
  const ChatScreen({
    super.key,
    required this.chatId,
    required this.title,
    required this.otherUid,
  });
  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  late final String _me = AuthService.instance.currentUser!.uid;
  bool _sending = false;
  int _lastCount = 0;

  @override
  void initState() {
    super.initState();
    SocialService.instance.markChatRead(widget.chatId, _me);
  }

  @override
  void dispose() {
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
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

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
                final msgs = snap.data!;
                if (msgs.length != _lastCount) {
                  _lastCount = msgs.length;
                  _toBottom();
                  SocialService.instance.markChatRead(widget.chatId, _me);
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
                return ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.all(16),
                  itemCount: msgs.length,
                  itemBuilder: (context, i) {
                    final m = msgs[i];
                    final mine = m.senderId == _me;
                    final showTime =
                        i == 0 || m.createdAt - msgs[i - 1].createdAt > 600000;
                    return Column(
                      children: [
                        if (showTime)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Text(
                              fmtDateTime(m.createdAt),
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ),
                        Align(
                          alignment: mine
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Container(
                            constraints: const BoxConstraints(maxWidth: 420),
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            decoration: BoxDecoration(
                              color: mine ? AppColors.primary : Colors.white,
                              borderRadius: BorderRadius.only(
                                topLeft: const Radius.circular(18),
                                topRight: const Radius.circular(18),
                                bottomLeft: Radius.circular(mine ? 18 : 4),
                                bottomRight: Radius.circular(mine ? 4 : 18),
                              ),
                              border: mine
                                  ? null
                                  : Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              m.text,
                              style: TextStyle(
                                color: mine ? Colors.white : AppColors.text,
                                height: 1.35,
                              ),
                            ),
                          ),
                        ),
                      ],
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
