import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/auth_service.dart';
import '../widgets/common.dart';
import 'admin/admin_shell.dart';
import 'student/student_shell.dart';
import 'welcome_screen.dart';

/// Chooses the screen from the Firebase login state.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: AuthService.instance.authChanges,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Scaffold(body: Loading());
        }
        final user = snap.data;
        if (user == null) return const WelcomeScreen();

        return StreamBuilder<bool>(
          stream: AuthService.instance.watchIsAdmin(user.uid),
          builder: (context, adminSnap) {
            if (!adminSnap.hasData) return const Scaffold(body: Loading());
            return adminSnap.data! ? const AdminShell() : const StudentShell();
          },
        );
      },
    );
  }
}
