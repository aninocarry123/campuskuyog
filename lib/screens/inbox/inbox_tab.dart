import 'package:flutter/material.dart';

import '../../models/social_models.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/responsive.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/errand_widgets.dart';
import '../errands/errand_actions.dart';
import 'chat_screen.dart';

/// Inbox: Messages (conversation list) + Notifications.
class InboxTab extends StatefulWidget {
  final String uid;
  final int initialTab;
  const InboxTab({super.key, required this.uid, this.initialTab = 0});
  @override
  State<InboxTab> createState() => _InboxTabState();
}

class _InboxTabState extends State<InboxTab> {
  late int _tab = widget.initialTab;

  @override
  Widget build(BuildContext context) {
    return ContentWidth(
      maxWidth: 820,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
              Responsive.gutter(context),
              12,
              Responsive.gutter(context),
              8,
            ),
            child: PillToggle(
              labels: const ['Messages', 'Notifications'],
              index: _tab,
              onChanged: (i) => setState(() => _tab = i),
            ),
          ),
          Expanded(
            child: _tab == 0
                ? ConversationList(uid: widget.uid)
                : NotificationList(uid: widget.uid),
          ),
        ],
      ),
    );
  }
}

class ConversationList extends StatefulWidget {
  final String uid;
  const ConversationList({super.key, required this.uid});

  @override
  State<ConversationList> createState() => _ConversationListState();
}

class _ConversationListState extends State<ConversationList> {
  // Made once, not on every rebuild of the inbox (that re-subscribed and
  // flashed the loading skeleton).
  late Stream<List<ChatThread>> _chats = SocialService.instance.watchChats(
    widget.uid,
  );

  @override
  void didUpdateWidget(ConversationList old) {
    super.didUpdateWidget(old);
    if (old.uid != widget.uid) {
      _chats = SocialService.instance.watchChats(widget.uid);
    }
  }

  String get uid => widget.uid;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<ChatThread>>(
    stream: _chats,
    builder: (context, snap) {
      final g = Responsive.gutter(context);
      if (snap.hasError) {
        return ListView(
          padding: EdgeInsets.all(g),
          children: [
            ErrorState(
              snap.error!,
              onRetry: () => setState(
                () => _chats = SocialService.instance.watchChats(uid),
              ),
            ),
          ],
        );
      }
      if (!snap.hasData) return const SkeletonList();
      final list = snap.data!;
      if (list.isEmpty) {
        return ListView(
          padding: EdgeInsets.all(g),
          children: const [
            CardBox(
              child: EmptyState(
                icon: Icons.forum_outlined,
                title: 'No conversations yet',
                message: 'A chat opens automatically when a runner accepts an errand.',
              ),
            ),
          ],
        );
      }
      return ListView.builder(
        padding: EdgeInsets.fromLTRB(g, 4, g, 24),
        itemCount: list.length,
        itemBuilder: (context, i) {
          final c = list[i];
          final unread = c.unreadFor(uid);
          final other = c.participants.firstWhere(
            (p) => p != uid,
            orElse: () => '',
          );
          return CardBox(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => ChatScreen(
                  chatId: c.id,
                  title: '${c.errandNumber} · ${c.errandTitle}',
                  otherUid: other,
                ),
              ),
            ),
            child: Row(
              children: [
                const IconBadge(Icons.chat_bubble_rounded, size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${c.errandNumber} · ${c.errandTitle}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontWeight: unread
                              ? FontWeight.w800
                              : FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        c.lastMessage.isEmpty
                            ? 'No messages yet'
                            : '${c.lastSender == uid ? 'You: ' : ''}${c.lastMessage}',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: unread ? AppColors.text : AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      timeAgo(c.lastAt),
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    if (unread) ...[
                      const SizedBox(height: 6),
                      Container(
                        width: 10,
                        height: 10,
                        decoration: const BoxDecoration(
                          color: AppColors.danger,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

class NotificationList extends StatelessWidget {
  final String uid;
  const NotificationList({super.key, required this.uid});

  static (IconData, Color) _style(String type) => switch (type) {
    'accepted' => (Icons.how_to_reg_rounded, AppColors.success),
    'started' => (Icons.directions_run_rounded, AppColors.info),
    'receipt' => (Icons.receipt_long_rounded, AppColors.warning),
    'delivered' => (Icons.local_shipping_outlined, AppColors.info),
    'completed' => (Icons.task_alt_rounded, AppColors.success),
    'payment' => (Icons.payments_outlined, AppColors.success),
    'message' => (Icons.chat_bubble_outline_rounded, AppColors.primary),
    'dispute' => (Icons.gavel_rounded, AppColors.danger),
    'verification' => (Icons.verified_user_outlined, AppColors.primary),
    'hours' => (Icons.workspace_premium_outlined, AppColors.success),
    'new_errand' => (Icons.campaign_outlined, AppColors.accentDark),
    'expired' => (Icons.timer_off_outlined, AppColors.warning),
    _ => (Icons.notifications_none_rounded, AppColors.primary),
  };

  @override
  Widget build(BuildContext context) => StreamBuilder<List<AppNotification>>(
    stream: SocialService.instance.watchNotifications(uid),
    builder: (context, snap) {
      final g = Responsive.gutter(context);
      if (snap.hasError) {
        return ListView(
          padding: EdgeInsets.all(g),
          children: [ErrorState(snap.error!)],
        );
      }
      if (!snap.hasData) return const SkeletonList();
      final list = snap.data!;
      final unread = list.where((n) => !n.read).length;
      return ListView(
        padding: EdgeInsets.fromLTRB(g, 4, g, 24),
        children: [
          if (unread > 0)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => runWithProgress(
                  context,
                  () => SocialService.instance.markAllRead(list),
                  success: 'All notifications marked as read.',
                ),
                icon: const Icon(Icons.done_all_rounded, size: 18),
                label: Text('Mark $unread as read'),
              ),
            ),
          if (list.isEmpty)
            const CardBox(
              child: EmptyState(
                icon: Icons.notifications_none_rounded,
                title: 'You are all caught up',
                message:
                    'Updates about your errands (accepted, receipt uploaded, '
                    'delivered, completed) will appear here.',
              ),
            ),
          for (final n in list)
            CardBox(
              onTap: () {
                if (!n.read) SocialService.instance.markRead(n.id);
                if (n.errandId != null) openErrand(context, n.errandId!);
              },
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconBadge(_style(n.type).$1, color: _style(n.type).$2),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          n.title,
                          style: TextStyle(
                            fontWeight: n.read
                                ? FontWeight.w600
                                : FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          n.body,
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          timeAgo(n.createdAt),
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!n.read)
                    Container(
                      margin: const EdgeInsets.only(top: 6, left: 8),
                      width: 9,
                      height: 9,
                      decoration: const BoxDecoration(
                        color: AppColors.danger,
                        shape: BoxShape.circle,
                      ),
                    ),
                ],
              ),
            ),
        ],
      );
    },
  );
}

/// Stand-alone notification center (opened from the bell icon).
class NotificationCenterScreen extends StatelessWidget {
  final String uid;
  const NotificationCenterScreen({super.key, required this.uid});
  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Notifications',
    showBack: true,
    maxWidth: 760,
    body: NotificationList(uid: uid),
  );
}
