import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/social_models.dart';
import '../../models/student_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/push_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/responsive.dart';
import '../../utils/ui.dart';
import '../../widgets/adaptive_nav.dart';
import '../../widgets/common.dart';
import '../../widgets/student_avatar.dart';
import '../../widgets/page_fade.dart';
import '../errands/errand_actions.dart';
import '../inbox/chat_screen.dart';
import '../inbox/inbox_tab.dart';
import 'dashboard_tab.dart';
import 'my_errands_tab.dart';
import 'post_errand_screen.dart';
import 'profile_tab.dart';
import 'scan_tab.dart';

class StudentShell extends StatefulWidget {
  const StudentShell({super.key});
  @override
  State<StudentShell> createState() => _StudentShellState();
}

/// Asks the open student shell to show the runner feed (used after a
/// runner leaves an errand: "Back to runner feed").
final showRunnerFeed = ValueNotifier<int>(0);

/// Closes every screen above the shell and shows the runner feed.
void openRunnerFeed(BuildContext context) {
  Navigator.of(context).popUntil((r) => r.isFirst);
  showRunnerFeed.value++;
}

class _StudentShellState extends State<StudentShell> {
  static const _feed = 0, _errands = 1, _scan = 2, _profile = 4;
  static const _titles = ['Feed', 'Errands', 'Scan', 'Inbox', 'Profile'];

  int _tab = _feed;
  bool _runnerMode = true;
  StudentModel? _student;

  late final String _uid = AuthService.instance.currentUser!.uid;
  final List<StreamSubscription<dynamic>> _subs = [];
  StreamSubscription<List<ErrandModel>>? _openSub;
  final Set<String> _seenNotifs = {};
  final Set<String> _seenOpen = {};
  bool _notifsPrimed = false;
  bool _openPrimed = false;
  int _unreadNotifs = 0;
  int _unreadChats = 0;

  @override
  void initState() {
    super.initState();
    final social = SocialService.instance;
    PushService.instance.register(_uid);
    _subs.add(
      PushService.instance.onOpened((t) {
        if (!mounted) return;
        if (t.isChat) {
          openChatById(context, t.id, _uid);
        } else {
          openErrand(context, t.id);
        }
      }),
    );
    showRunnerFeed.addListener(_toRunnerFeed);
    _subs.add(social.watchNotifications(_uid).listen(_onNotifications));
    _subs.add(
      social.watchChats(_uid).listen((l) {
        if (!mounted) return;
        setState(() => _unreadChats = l.where((c) => c.unreadFor(_uid)).length);
      }),
    );
  }

  /// Shows a toast for notifications that arrive while the app is open.
  void _onNotifications(List<AppNotification> list) {
    if (!mounted) return;
    setState(() => _unreadNotifs = list.where((n) => !n.read).length);
    final fresh = list.where((n) => !_seenNotifs.contains(n.id)).toList();
    _seenNotifs.addAll(list.map((n) => n.id));
    if (!_notifsPrimed) {
      _notifsPrimed = true;
      return;
    }
    final push = PushService.instance;
    for (final n in fresh.where((n) => !n.read).take(1)) {
      final key = n.type == 'message' ? 'message' : 'errand';
      if (_student != null && !_student!.wantsNotif(key)) continue;
      // The phone already shows it as a push notification.
      if (push.handlesForeground) continue;
      // Already reading that chat.
      if (n.type == 'message' && n.errandId == push.activeChatId) continue;
      _toast(n.title, n.body, n.errandId);
    }
  }

  /// "New errand available" alerts while in runner mode and available.
  void _syncOpenListener() {
    final s = _student;
    final want =
        s != null && _runnerMode && s.available && s.wantsNotif('new_errand');
    if (want && _openSub == null) {
      _openPrimed = false;
      _openSub = FirestoreService.instance.watchOpenErrands().listen((l) {
        final fresh = l
            .where((e) => !_seenOpen.contains(e.id) && e.requesterId != _uid)
            .toList();
        _seenOpen.addAll(l.map((e) => e.id));
        if (!_openPrimed) {
          _openPrimed = true;
          return;
        }
        if (fresh.isNotEmpty && mounted && _tab != _feed) {
          final e = fresh.first;
          _toast(
            'New errand available · ₱${e.serviceFee}',
            e.displayTitle,
            e.id,
          );
        }
      });
    } else if (!want && _openSub != null) {
      _openSub!.cancel();
      _openSub = null;
    }
  }

  void _toast(String title, String body, String? errandId) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          // Short, and it really closes on its own: a SnackBar with an
          // action otherwise stays until tapped. Swipe or × closes it sooner.
          duration: const Duration(seconds: 3),
          persist: false,
          behavior: SnackBarBehavior.floating,
          dismissDirection: DismissDirection.horizontal,
          showCloseIcon: true,
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
              Text(body, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
          ),
          action: errandId == null
              ? null
              : SnackBarAction(
                  label: 'View',
                  textColor: AppColors.accent,
                  onPressed: () => openErrand(context, errandId),
                ),
        ),
      );
  }

  @override
  void dispose() {
    showRunnerFeed.removeListener(_toRunnerFeed);
    for (final s in _subs) {
      s.cancel();
    }
    _openSub?.cancel();
    super.dispose();
  }

  void _toRunnerFeed() {
    if (!mounted) return;
    setState(() => _tab = _feed);
    if (!_runnerMode) _setMode(true);
  }

  void _setMode(bool runner) {
    setState(() => _runnerMode = runner);
    _syncOpenListener();
  }

  Future<void> _logout() async {
    final ok = await confirmDialog(
      context,
      title: 'Log out?',
      message: 'You will need to log in again to use CampusKuyog.',
      confirm: 'Log out',
    );
    if (ok) await AuthService.instance.logout();
  }

  List<Widget> _topActions(StudentModel s) {
    final desktop = !Responsive.isMobile(context);
    return [
      if (desktop && !_runnerMode)
        Padding(
          padding: const EdgeInsets.only(right: 8),
          child: FilledButton.icon(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => PostErrandScreen(student: s)),
            ),
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Post errand'),
          ),
        ),
      IconButton(
        tooltip: 'Notifications',
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => NotificationCenterScreen(uid: _uid),
          ),
        ),
        icon: Badge(
          isLabelVisible: _unreadNotifs > 0,
          label: Text('$_unreadNotifs'),
          backgroundColor: AppColors.danger,
          child: const Icon(Icons.notifications_none_rounded),
        ),
      ),
      if (desktop)
        PopupMenuButton<String>(
          tooltip: 'Account',
          offset: const Offset(0, 48),
          onSelected: (v) {
            if (v == 'profile') setState(() => _tab = _profile);
            if (v == 'errands') setState(() => _tab = _errands);
            if (v == 'logout') _logout();
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              enabled: false,
              child: Text(
                '${s.fullName}\n${s.courseLine}',
                style: const TextStyle(
                  color: AppColors.text,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const PopupMenuDivider(),
            const PopupMenuItem(value: 'profile', child: Text('My profile')),
            const PopupMenuItem(value: 'errands', child: Text('My errands')),
            const PopupMenuItem(value: 'logout', child: Text('Log out')),
          ],
          child: Padding(
            padding: const EdgeInsets.only(left: 8),
            child: Row(
              children: [
                StudentAvatar(uid: s.uid, name: s.fullName, size: 36),
                const SizedBox(width: 8),
                Text(
                  s.firstName,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const Icon(Icons.expand_more_rounded),
              ],
            ),
          ),
        ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<StudentModel?>(
      stream: AuthService.instance.watchStudent(_uid),
      builder: (context, snap) {
        if (snap.hasError) {
          return Scaffold(body: Center(child: ErrorState(snap.error!)));
        }
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Loading());
        }
        final student = snap.data;
        if (student == null) {
          return AppShell(
            title: 'Account',
            onLogout: AuthService.instance.logout,
            body: const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'No student profile found for this login. Log out and register again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted),
                ),
              ),
            ),
          );
        }
        final prevAvail = _student?.available;
        final prevPref = _student?.wantsNotif('new_errand');
        _student = student;
        if (prevAvail != student.available ||
            prevPref != student.wantsNotif('new_errand')) {
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => mounted ? _syncOpenListener() : null,
          );
        }

        final pages = [
          DashboardTab(
            student: student,
            runnerMode: _runnerMode,
            onModeChanged: _setMode,
            onOpenTab: (i) => setState(() => _tab = i),
            unreadNotifications: _unreadNotifs,
          ),
          MyErrandsTab(student: student, runnerMode: _runnerMode),
          ScanTab(
            student: student,
            runnerMode: _runnerMode,
            onModeChanged: _setMode,
          ),
          InboxTab(uid: student.uid),
          ProfileTab(student: student),
        ];

        return AdaptiveNavScaffold(
          title: _tab == _feed
              ? (_runnerMode ? 'Runner dashboard' : 'Requester dashboard')
              : _titles[_tab],
          brandSubtitle: _runnerMode ? 'Runner mode' : 'Requester mode',
          selectedIndex: _tab,
          onSelect: (i) => setState(() => _tab = i),
          raisedIndex: _scan,
          showMobileAppBar: _tab != _feed,
          topActions: _topActions(student),
          sidebarFooter: _SidebarProfile(student: student, onLogout: _logout),
          items: [
            const NavItem(Icons.bolt_outlined, Icons.bolt_rounded, 'Feed'),
            const NavItem(
              Icons.checklist_rounded,
              Icons.checklist_rtl_rounded,
              'Errands',
            ),
            const NavItem(
              Icons.qr_code_scanner_rounded,
              Icons.qr_code_scanner_rounded,
              'Scan',
            ),
            NavItem(
              Icons.chat_bubble_outline_rounded,
              Icons.chat_bubble_rounded,
              'Inbox',
              badge: _unreadChats + _unreadNotifs,
            ),
            const NavItem(
              Icons.person_outline_rounded,
              Icons.person_rounded,
              'Profile',
            ),
          ],
          body: FadeIndexedStack(index: _tab, children: pages),
        );
      },
    );
  }
}

class _SidebarProfile extends StatelessWidget {
  final StudentModel student;
  final VoidCallback onLogout;
  const _SidebarProfile({required this.student, required this.onLogout});
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white.withAlpha(18),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Row(
      children: [
        StudentAvatar(uid: student.uid, name: student.fullName, size: 38),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                student.fullName,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                student.courseLine,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Log out',
          onPressed: onLogout,
          icon: const Icon(Icons.logout_rounded, color: Colors.white70),
        ),
      ],
    ),
  );
}
