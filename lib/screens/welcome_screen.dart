import 'package:flutter/material.dart';

import '../utils/app_colors.dart';
import '../utils/app_constants.dart';
import '../utils/app_routes.dart';
import '../utils/responsive.dart';
import '../widgets/common.dart';

class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key});

  static const _features = [
    (
      Icons.restaurant_rounded,
      'Canteen orders',
      'Get your meal delivered between classes.',
    ),
    (
      Icons.print_rounded,
      'Printing pickups',
      'A runner grabs your photocopies for you.',
    ),
    (
      Icons.upload_file_rounded,
      'Document drop-offs',
      'Forms delivered to offices, confirmed by QR.',
    ),
    (
      Icons.verified_user_rounded,
      'Verified students only',
      'Every user is checked by USG / OSA.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final desktop = !Responsive.isMobile(context);
    return Scaffold(
      backgroundColor: AppColors.background,
      body: desktop ? _wide(context) : _narrow(context),
    );
  }

  Widget _wide(BuildContext context) => Row(
    children: [
      Expanded(
        flex: 5,
        child: Container(
          decoration: const BoxDecoration(gradient: AppColors.gradient),
          child: SafeArea(
            child: _ScrollCentered(
              padding: const EdgeInsets.symmetric(horizontal: 56, vertical: 40),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const BrandMark(size: 64),
                  const SizedBox(height: 28),
                  const Text(
                    'Campus errands,\ndone by peers.',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 44,
                      height: 1.1,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Post a quick errand or earn rewards and recognition hours '
                    'by helping fellow students.',
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 16,
                      height: 1.5,
                    ),
                  ),
                  const SizedBox(height: 36),
                  for (final f in _features) _Feature(f.$1, f.$2, f.$3),
                ],
              ),
            ),
          ),
        ),
      ),
      Expanded(
        flex: 4,
        child: _ScrollCentered(
          padding: const EdgeInsets.all(32),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: _Actions(),
            ),
          ),
        ),
      ),
    ],
  );

  Widget _narrow(BuildContext context) => SingleChildScrollView(
    child: Column(
      children: [
        Container(
          width: double.infinity,
          decoration: const BoxDecoration(
            gradient: AppColors.gradient,
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(36)),
          ),
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 40, 24, 40),
              child: Column(
                children: [
                  const BrandMark(size: 84),
                  const SizedBox(height: 20),
                  const Text(
                    AppConstants.appName,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 32,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    AppConstants.tagline,
                    style: TextStyle(color: Colors.white70, fontSize: 15),
                  ),
                  const SizedBox(height: 24),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      for (final f in _features.take(3))
                        Chip(
                          avatar: Icon(
                            f.$1,
                            size: 16,
                            color: AppColors.primary,
                          ),
                          label: Text(f.$2),
                          backgroundColor: Colors.white,
                          side: BorderSide.none,
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        Padding(padding: const EdgeInsets.all(24), child: _Actions()),
      ],
    ),
  );
}

/// Vertically centers [child] when there is room, and scrolls instead of
/// overflowing when the window is too short.
class _ScrollCentered extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  const _ScrollCentered({required this.child, required this.padding});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => SingleChildScrollView(
      padding: padding,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minHeight: (c.maxHeight - padding.vertical).clamp(0, double.infinity),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [child],
        ),
      ),
    ),
  );
}

class _Feature extends StatelessWidget {
  final IconData icon;
  final String title;
  final String body;
  const _Feature(this.icon, this.title, this.body);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Row(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: Colors.white.withAlpha(30),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Icon(icon, color: AppColors.accent),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                body,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Actions extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      const Text(
        'Kumusta! 👋',
        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 6),
      const Text(
        'Log in or create your student account to get started.',
        style: TextStyle(color: AppColors.textMuted, height: 1.4),
      ),
      const SizedBox(height: 24),
      SizedBox(
        height: 52,
        child: FilledButton.icon(
          onPressed: () => Navigator.pushNamed(context, AppRoutes.studentAuth),
          icon: const Icon(Icons.login_rounded),
          label: const Text('Log in'),
        ),
      ),
      const SizedBox(height: 12),
      SizedBox(
        height: 52,
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.accent,
            foregroundColor: AppColors.primaryDark,
          ),
          onPressed: () => Navigator.pushNamed(
            context,
            AppRoutes.studentAuth,
            arguments: 'register',
          ),
          icon: const Icon(Icons.person_add_alt_1_rounded),
          label: const Text('Create student account'),
        ),
      ),
      const SizedBox(height: 28),
      const Divider(),
      TextButton.icon(
        onPressed: () => Navigator.pushNamed(context, AppRoutes.adminAccess),
        icon: const Icon(Icons.admin_panel_settings_outlined),
        label: const Text('USG / OSA administrator access'),
      ),
    ],
  );
}
