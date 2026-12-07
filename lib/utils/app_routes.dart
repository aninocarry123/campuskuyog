import 'package:flutter/material.dart';

import '../screens/admin/admin_access_screen.dart';
import '../screens/auth/password_screens.dart';
import '../screens/auth_gate.dart';
import '../screens/student/student_auth_screen.dart';

class AppRoutes {
  static const String welcome = '/';
  static const String studentAuth = '/student';
  static const String adminAccess = '/admin';
  static const String forgotPassword = '/forgot-password';
  static const String resetPassword = '/reset-password';
  static const String emailAction = '/email-action';

  /// Firebase's email links open the web app with `?mode=…&oobCode=…`
  /// (the action URL set in Firebase Authentication). Opens the matching
  /// screen directly.
  static String get initialRoute {
    final mode = Uri.base.queryParameters['mode'];
    if (mode == 'resetPassword') return resetPassword;
    if (EmailActionScreen.modes.contains(mode)) return emailAction;
    return welcome;
  }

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
      case emailAction:
        final q = Uri.base.queryParameters;
        page = EmailActionScreen(
          mode: q['mode'] ?? '',
          code: q['oobCode'] ?? '',
        );
      default:
        page = const AuthGate();
    }
    return MaterialPageRoute(settings: settings, builder: (_) => page);
  }
}
