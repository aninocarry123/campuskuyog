import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/social_models.dart';
import '../../models/student_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/responsive.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/errand_widgets.dart';
import '../../widgets/guide.dart';
import '../../widgets/student_avatar.dart';
import '../auth/verification_screen.dart';
import '../ratings/rating_screens.dart';
import 'points_hours_screen.dart';
import 'settings_screens.dart';

class ProfileTab extends StatelessWidget {
  final StudentModel student;
  const ProfileTab({super.key, required this.student});

  void _push(BuildContext context, Widget page) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => page));

  Future<void> _logout(BuildContext context) async {
    final ok = await confirmDialog(
      context,
      title: 'Log out?',
      message: 'You will need to log in again to use CampusKuyog.',
      confirm: 'Log out',
    );
    if (ok) await AuthService.instance.logout();
  }

  @override
  Widget build(BuildContext context) {
    final s = student;
    final fs = FirestoreService.instance;
    return StreamBuilder<List<ErrandModel>>(
      stream: fs.watchMyRequests(s.uid),
      builder: (context, rq) => StreamBuilder<List<ErrandModel>>(
        stream: fs.watchMyRuns(s.uid),
        builder: (context, rn) => StreamBuilder<RatingStats>(
          stream: SocialService.instance.watchRatingStats(s.uid),
          builder: (context, rt) {
            final reqs = rq.data ?? const <ErrandModel>[];
            final runs = rn.data ?? const <ErrandModel>[];
            final rating = (rt.data ?? RatingStats.empty).all;
            final rewards = runs
                .where((e) => e.isCompleted)
                .fold<int>(0, (a, e) => a + e.serviceFee);

            final header = CardBox(
              padding: const EdgeInsets.all(20),
              child: Column(
                children: [
                  EditableAvatar(uid: s.uid, name: s.fullName, size: 88),
                  const SizedBox(height: 12),
                  Text(
                    s.fullName,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${s.courseLine} · ID ${s.studentId}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 10),
                  VerifiedBadge(s.validationStatus),
                  if (s.suspended) ...[
                    const SizedBox(height: 8),
                    const Pill('Account suspended', AppColors.danger),
                  ],
                  _PhotoPrompt(uid: s.uid, name: s.fullName),
                ],
              ),
            );

            final stats = ResponsiveGrid(
              minItemWidth: 150,
              maxColumns: 4,
              spacing: 12,
              children: [
                StatTile(
                  '${reqs.length + runs.length}',
                  'Total errands',
                  icon: Icons.assignment_turned_in_outlined,
                ),
                StatTile(
                  rating.label,
                  'Avg rating (${rating.count})',
                  icon: Icons.star_rounded,
                  color: AppColors.accentDark,
                ),
                StatTile(
                  '₱$rewards',
                  'Rewards earned',
                  icon: Icons.savings_outlined,
                  color: AppColors.success,
                ),
                StatTile(
                  fmtHours(s.serviceHours),
                  'Recognition hrs',
                  icon: Icons.workspace_premium_outlined,
                  color: AppColors.purple,
                ),
              ],
            );

            final menus = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionLabel('Account'),
                _Menu([
                  _Item(
                    Icons.person_outline_rounded,
                    'Profile information',
                    'Name, email, course, year level',
                    () => _push(context, EditProfileScreen(student: s)),
                  ),
                  _Item(
                    Icons.account_circle_outlined,
                    'Profile photo',
                    'Upload, change or remove your picture',
                    () => showAvatarOptions(
                      context,
                      uid: s.uid,
                      name: s.fullName,
                    ),
                  ),
                  _Item(
                    Icons.verified_user_outlined,
                    'Verification status',
                    verificationLabel(s.validationStatus),
                    () => _push(context, const VerificationScreen()),
                  ),
                  _Item(
                    Icons.star_outline_rounded,
                    'Ratings & feedback',
                    '${rating.label} from ${rating.count} rating(s)',
                    () => _push(context, RatingProfileScreen(uid: s.uid)),
                  ),
                  _Item(
                    Icons.receipt_long_outlined,
                    'Transaction history',
                    'Requests and errands you ran',
                    () => _push(context, TransactionHistoryScreen(uid: s.uid)),
                  ),
                  _Item(
                    Icons.savings_outlined,
                    'Rewards history',
                    'Earnings and recognition hours',
                    () => _push(
                      context,
                      TransactionHistoryScreen(uid: s.uid, initialFilter: 2),
                    ),
                  ),
                  _Item(
                    Icons.workspace_premium_outlined,
                    'Points & hours',
                    '${s.points} points = ${fmtHours(s.points / AppConstants.pointsPerHour)} hrs · how hours work',
                    () => _push(context, PointsHoursScreen(uid: s.uid)),
                  ),
                  _Item(
                    Icons.flag_outlined,
                    'My reports',
                    'Reports and disputes you filed',
                    () => _push(context, MyReportsScreen(uid: s.uid)),
                  ),
                ]),
                const SectionLabel('Settings'),
                _Menu([
                  _Item(
                    Icons.notifications_none_rounded,
                    'Notification settings',
                    'Choose what you are alerted about',
                    () =>
                        _push(context, NotificationSettingsScreen(student: s)),
                  ),
                  _Item(
                    Icons.privacy_tip_outlined,
                    'Privacy settings',
                    'Data sharing and deletion',
                    () => _push(context, PrivacySettingsScreen(student: s)),
                  ),
                  _Item(
                    Icons.lock_outline_rounded,
                    'Change password',
                    'Update your login password',
                    () => _push(context, const ChangePasswordScreen()),
                  ),
                  _Item(
                    Icons.shield_outlined,
                    'Security & privacy',
                    'Sign-in history, safety tips, report a concern',
                    () => _push(context, SecurityPrivacyScreen(uid: s.uid)),
                  ),
                  _Item(
                    Icons.help_outline_rounded,
                    'How CampusKuyog works',
                    'Step-by-step guide',
                    () => showGuide(context),
                  ),
                  _Item(
                    Icons.logout_rounded,
                    'Log out',
                    null,
                    () => _logout(context),
                    danger: true,
                  ),
                ]),
              ],
            );

            final g = Responsive.gutter(context);
            return ResponsiveBuilder(
              builder: (context, size) => size == ScreenSize.mobile
                  ? ListView(
                      padding: EdgeInsets.fromLTRB(g, 12, g, 28),
                      children: [
                        header,
                        stats,
                        const SizedBox(height: 4),
                        menus,
                      ],
                    )
                  : SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(g, 20, g, 28),
                      child: ContentWidth(
                        maxWidth: 1100,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 340,
                              child: Column(children: [header, stats]),
                            ),
                            const SizedBox(width: 24),
                            Expanded(child: menus),
                          ],
                        ),
                      ),
                    ),
            );
          },
        ),
      ),
    );
  }
}

/// Nudges students who have not uploaded a profile photo yet.
class _PhotoPrompt extends StatelessWidget {
  final String uid;
  final String name;
  const _PhotoPrompt({required this.uid, required this.name});

  @override
  Widget build(BuildContext context) => StreamBuilder<String?>(
    stream: FirestoreService.instance.watchAvatar(uid),
    builder: (context, snap) {
      // Hide while loading and once a photo exists.
      if (!snap.hasData && snap.connectionState == ConnectionState.waiting) {
        return const SizedBox.shrink();
      }
      if ((snap.data ?? '').isNotEmpty) return const SizedBox.shrink();
      return Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: AppColors.accentLight,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.accent),
        ),
        child: Column(
          children: [
            const Text(
              'Add a profile photo',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            const Text(
              'A clear photo of your face helps requesters and runners '
              'recognize you at hand-off.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: () => showAvatarOptions(context, uid: uid, name: name),
              icon: const Icon(Icons.upload_rounded, size: 18),
              label: const Text('Upload photo'),
            ),
          ],
        ),
      );
    },
  );
}

class _Item {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final bool danger;
  const _Item(
    this.icon,
    this.title,
    this.subtitle,
    this.onTap, {
    this.danger = false,
  });
}

class _Menu extends StatelessWidget {
  final List<_Item> items;
  const _Menu(this.items);
  @override
  Widget build(BuildContext context) => CardBox(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      children: [
        for (final (i, it) in items.indexed) ...[
          if (i > 0) const Divider(height: 1, indent: 64),
          ListTile(
            leading: IconBadge(
              it.icon,
              size: 38,
              color: it.danger ? AppColors.danger : AppColors.primary,
            ),
            title: Text(
              it.title,
              style: TextStyle(
                fontWeight: FontWeight.w700,
                color: it.danger ? AppColors.danger : AppColors.text,
              ),
            ),
            subtitle: it.subtitle == null
                ? null
                : Text(it.subtitle!, style: const TextStyle(fontSize: 12.5)),
            trailing: it.danger
                ? null
                : const Icon(Icons.chevron_right_rounded),
            onTap: it.onTap,
          ),
        ],
      ],
    ),
  );
}
