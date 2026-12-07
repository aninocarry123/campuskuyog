import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/social_models.dart';
import '../../models/student_model.dart';
import '../../models/transaction_model.dart';
import '../../services/admin_service.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/adaptive_nav.dart';
import '../../widgets/common.dart';
import '../../widgets/page_fade.dart';
import 'activity_log_page.dart';
import 'admin_management_page.dart';
import 'admin_pages.dart';
import 'admin_tabs.dart';

/// Administrator console. Access is decided by AuthGate (admins/{uid}
/// exists) and every write is re-checked by the Firestore rules.
class AdminShell extends StatefulWidget {
  const AdminShell({super.key});
  @override
  State<AdminShell> createState() => _AdminShellState();
}

class _AdminShellState extends State<AdminShell> {
  int _tab = 0;

  static const _items = [
    (Icons.dashboard_outlined, Icons.dashboard_rounded, 'Dashboard'),
    (Icons.people_outline_rounded, Icons.people_rounded, 'User Management'),
    (Icons.badge_outlined, Icons.badge_rounded, 'Student Verification'),
    (Icons.assignment_outlined, Icons.assignment_rounded, 'Errand Management'),
    (
      Icons.receipt_long_outlined,
      Icons.receipt_long_rounded,
      'Transaction Monitoring',
    ),
    (Icons.gavel_outlined, Icons.gavel_rounded, 'Reports & Disputes'),
    (Icons.star_outline_rounded, Icons.star_rounded, 'Ratings & Feedback'),
    (
      Icons.workspace_premium_outlined,
      Icons.workspace_premium,
      'Recognition Hours',
    ),
    (Icons.insights_outlined, Icons.insights_rounded, 'Analytics & Reports'),
    (Icons.settings_outlined, Icons.settings_rounded, 'System Settings'),
    (Icons.policy_outlined, Icons.policy_rounded, 'Activity Log'),
  ];

  /// Shown to the Super Admin only (index 11).
  static const _adminMgmt = (
    Icons.manage_accounts_outlined,
    Icons.manage_accounts_rounded,
    'Admin Management',
  );

  late final _role = AuthService.instance.watchAdminRole(
    AuthService.instance.currentUser?.uid ?? '',
  );

  late final _errands = FirestoreService.instance.watchAllErrands();
  late final _students = FirestoreService.instance.watchAllStudents();
  late final _tx = FirestoreService.instance.watchAllTransactions();
  late final _verifs = SocialService.instance.watchVerifications();
  late final _reports = SocialService.instance.watchAllReports();

  Future<void> _logout() async {
    final ok = await confirmDialog(
      context,
      title: 'Log out?',
      message: 'You will leave the administrator console.',
      confirm: 'Log out',
    );
    if (ok) await AuthService.instance.logout(role: 'admin');
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<String?>(
    stream: _role,
    builder: (context, roleSnap) => _build(
      context,
      roleSnap.data == AdminService.superAdmin,
    ),
  );

  Widget _build(BuildContext context, bool isSuper) {
    final items = [..._items, if (isSuper) _adminMgmt];
    if (_tab >= items.length) _tab = 0;
    return StreamBuilder<List<ErrandModel>>(
      stream: _errands,
      builder: (context, eSnap) => StreamBuilder<List<StudentModel>>(
        stream: _students,
        builder: (context, sSnap) => StreamBuilder<List<TransactionModel>>(
          stream: _tx,
          builder: (context, tSnap) =>
              StreamBuilder<List<Map<String, dynamic>>>(
                stream: _verifs,
                builder: (context, vSnap) => StreamBuilder<List<ReportModel>>(
                  stream: _reports,
                  builder: (context, rSnap) {
                    final err = eSnap.error ?? sSnap.error ?? tSnap.error;
                    final pendingV = vSnap.data?.length ?? 0;
                    final openR =
                        rSnap.data?.where((r) => r.needsAction).length ?? 0;
                    // New errand requests are the admin's "errand submitted"
                    // alert: this badge updates live as students post.
                    final pendingE =
                        eSnap.data
                            ?.where((e) => e.isPendingReview && !e.archived)
                            .length ??
                        0;
                    final attention = pendingV + openR + pendingE;
                    Widget body;
                    if (err != null) {
                      body = Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: ErrorState(err),
                        ),
                      );
                    } else if (!eSnap.hasData ||
                        !sSnap.hasData ||
                        !tSnap.hasData) {
                      body = const Loading();
                    } else {
                      final data = AdminData(
                        errands: eSnap.data!,
                        students: {for (final s in sSnap.data!) s.uid: s},
                        tx: {for (final t in tSnap.data!) t.errandId: t},
                        reports: rSnap.data ?? const [],
                        adminUid: AuthService.instance.currentUser?.uid ?? '',
                      );
                      body = switch (_tab) {
                        0 => AdminDashboardPage(
                          data: data,
                          pendingVerifications: pendingV,
                          openReports: openR,
                          pendingErrands: pendingE,
                          onNavigate: (i) => setState(() => _tab = i),
                        ),
                        1 => UserManagementPage(data: data),
                        2 => VerificationPage(data: data),
                        3 => ErrandManagementPage(data: data),
                        4 => TransactionsPage(data: data),
                        5 => ReportsPage(data: data),
                        6 => RatingsPage(data: data),
                        7 => AdminOverview(data: data),
                        8 => AnalyticsPage(data: data),
                        10 => ActivityLogPage(data: data),
                        11 => AdminManagementPage(myUid: data.adminUid),
                        _ => SystemSettingsPage(data: data),
                      };
                    }
                    final hoursPending =
                        eSnap.data
                            ?.where(
                              (e) =>
                                  e.status == AppConstants.statusHoursPending,
                            )
                            .length ??
                        0;
                    return AdaptiveNavScaffold(
                      title: items[_tab].$3,
                      brandSubtitle: 'USG / OSA Admin',
                      selectedIndex: _tab,
                      onSelect: (i) => setState(() => _tab = i),
                      body: PageFadeIn(key: ValueKey(_tab), child: body),
                      items: [
                        for (final (i, it) in items.indexed)
                          NavItem(
                            it.$1,
                            it.$2,
                            it.$3,
                            badge: switch (i) {
                              2 => pendingV,
                              3 => pendingE,
                              5 => openR,
                              7 => hoursPending,
                              _ => 0,
                            },
                          ),
                      ],
                      topActions: [
                        if (attention > 0)
                          IconButton(
                            tooltip: 'Items need attention',
                            onPressed: () => setState(
                              () => _tab = pendingE > 0
                                  ? 3
                                  : (openR > 0 ? 5 : 2),
                            ),
                            icon: Badge(
                              label: Text('$attention'),
                              backgroundColor: AppColors.danger,
                              child: const Icon(
                                Icons.notifications_none_rounded,
                              ),
                            ),
                          ),
                        PopupMenuButton<String>(
                          tooltip: 'Account',
                          offset: const Offset(0, 48),
                          onSelected: (v) {
                            if (v == 'settings') setState(() => _tab = 9);
                            if (v == 'logout') _logout();
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              enabled: false,
                              child: Text(
                                AuthService.instance.currentUser?.email ??
                                    'Admin',
                                style: const TextStyle(color: AppColors.text),
                              ),
                            ),
                            const PopupMenuDivider(),
                            const PopupMenuItem(
                              value: 'settings',
                              child: Text('System settings'),
                            ),
                            const PopupMenuItem(
                              value: 'logout',
                              child: Text('Log out'),
                            ),
                          ],
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 8),
                            child: CircleAvatar(
                              radius: 18,
                              backgroundColor: AppColors.primary,
                              child: Icon(
                                Icons.admin_panel_settings_rounded,
                                color: AppColors.accent,
                                size: 20,
                              ),
                            ),
                          ),
                        ),
                      ],
                      sidebarFooter: TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: Colors.white70,
                        ),
                        onPressed: _logout,
                        icon: const Icon(Icons.logout_rounded),
                        label: const Text('Log out'),
                      ),
                    );
                  },
                ),
              ),
        ),
      ),
    );
  }
}
