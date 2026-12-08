import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../utils/app_routes.dart';
import '../widgets/common.dart';
import '../widgets/idle_timeout.dart';
import 'admin/admin_shell.dart';
import 'student/student_shell.dart';
import 'welcome_screen.dart';

/// Chooses the screen from the Firebase login state.
///
/// When the session ends (log out, expired token, disabled account) every
/// screen opened on top of this one is closed, so no protected page stays
/// visible or reachable with the back button.
class AuthGate extends StatelessWidget {
  final Stream<User?>? authChanges;
  const AuthGate({super.key, this.authChanges});

  /// Screens anyone may see while signed out. Closing stops at these, so a
  /// failed registration (which briefly signs in, then deletes the new
  /// account) does not throw away the form.
  static const _public = {
    AppRoutes.welcome,
    AppRoutes.studentAuth,
    AppRoutes.adminAccess,
    AppRoutes.forgotPassword,
    AppRoutes.resetPassword,
    AppRoutes.emailAction,
  };

  static void _closeProtectedScreens(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      Navigator.of(context)
          .popUntil((r) => r.isFirst || _public.contains(r.settings.name));
    });
  }

  /// Inactivity limits. Admins can see every student's data, so their
  /// unattended sessions close sooner.
  static const studentIdleTimeout = Duration(minutes: 30);
  static const adminIdleTimeout = Duration(minutes: 15);

  static Future<void> _timeOut(BuildContext context, bool admin) async {
    // The app-wide ScaffoldMessenger outlives the closed screens, so the
    // message is still shown on the welcome screen.
    final messenger = ScaffoldMessenger.maybeOf(context);
    await AuthService.instance.logout(role: admin ? 'admin' : 'student');
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'You were logged out after a period of inactivity. '
            'Please sign in again.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: authChanges ?? AuthService.instance.authChanges,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Loading());
        }
        final user = snap.data;
        if (user == null) {
          _closeProtectedScreens(context);
          return const WelcomeScreen();
        }

        return StreamBuilder<bool>(
          stream: AuthService.instance.watchIsAdmin(user.uid),
          builder: (context, adminSnap) {
            // A failed check (offline on first start, a refused read) must
            // not leave a spinner with no way out.
            if (adminSnap.hasError) {
              return Scaffold(
                body: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ErrorState(adminSnap.error!),
                          const SizedBox(height: 8),
                          TextButton.icon(
                            onPressed: () => AuthService.instance.logout(),
                            icon: const Icon(Icons.logout_rounded),
                            label: const Text('Log out'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            }
            if (!adminSnap.hasData) return const Scaffold(body: Loading());
            final admin = adminSnap.data!;
            return IdleTimeout(
              key: ValueKey('idle-${user.uid}'),
              timeout: admin ? adminIdleTimeout : studentIdleTimeout,
              onTimeout: () => _timeOut(context, admin),
              child: admin ? const AdminShell() : const StudentShell(),
            );
          },
        );
      },
    );
  }
}
