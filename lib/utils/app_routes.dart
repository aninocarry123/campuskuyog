import 'package:flutter/material.dart';

import '../screens/admin/admin_access_screen.dart';
import '../screens/auth/password_screens.dart';
import '../screens/auth/verification_screen.dart';
import '../screens/auth_gate.dart';
import '../screens/student/student_auth_screen.dart';

class AppRoutes {
  static const String welcome = '/';
  static const String studentAuth = '/student';
  static const String adminAccess = '/admin';
  static const String forgotPassword = '/forgot-password';
  static const String resetPassword = '/reset-password';
  static const String verification = '/verification';

  /// Opens the reset screen directly when a Firebase reset link points at
  /// the web app (…/?mode=resetPassword&oobCode=…).
  static String get initialRoute =>
      Uri.base.queryParameters['mode'] == 'resetPassword'
      ? resetPassword
      : welcome;

  static Route<dynamic> generateRoute(RouteSettings settings) {
    final Widget page;
    switch (settings.name) {
      case studentAuth:
        page = StudentAuthScreen(
          startOnRegister: settings.arguments == 'register',
        );
      case adminAccess:
        page = const AdminAccessScreen();
      case forgotPassword:
        page = const ForgotPasswordScreen();
      case resetPassword:
        page = const ResetPasswordScreen();
      case verification:
        page = const VerificationScreen();
      default:
        page = const AuthGate();
    }
    return MaterialPageRoute(settings: settings, builder: (_) => page);
  }
}
