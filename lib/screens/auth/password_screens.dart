import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_routes.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_textfield.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});
  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _loading = false;
  bool _sent = false;

  Future<void> _send() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      await AuthService.instance.sendPasswordReset(_email.text);
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Forgot password',
    showBack: true,
    body: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Heading(
            tag: 'Account',
            title: 'Reset your password',
            subtitle: 'Enter the email you registered with. We will send a reset link.',
          ),
          if (_sent)
            CardBox(
              padding: const EdgeInsets.all(22),
              child: Column(
                children: [
                  const IconBadge(
                    Icons.mark_email_read_rounded,
                    color: AppColors.success,
                    size: 60,
                  ),
                  const SizedBox(height: 14),
                  const Text(
                    'Check your inbox',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'If ${_email.text.trim()} has an account, a reset link is on '
                    'its way. Open it, or copy the code from it into the next screen.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 16),
                  CustomButton(
                    label: 'I have a reset code',
                    onPressed: () =>
                        Navigator.pushNamed(context, AppRoutes.resetPassword),
                  ),
                ],
              ),
            )
          else
            CardBox(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _form,
                child: Column(
                  children: [
                    CustomTextField(
                      label: 'Email address',
                      controller: _email,
                      prefixIcon: Icons.mail_outline_rounded,
                      keyboardType: TextInputType.emailAddress,
                      validator: emailField,
                    ),
                    CustomButton(
                      label: 'Send reset link',
                      icon: Icons.send_rounded,
                      isLoading: _loading,
                      onPressed: _send,
                    ),
                  ],
                ),
              ),
            ),
          InfoBox.text(
            'Registered with only your Student ID (older accounts)? Those '
            'accounts have no email on file, so ask the USG/OSA office to reset '
            'it. Once you are back in, add your email in Profile › Edit profile '
            'so you can reset it yourself next time.',
          ),
        ],
      ),
    ),
  );
}

class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key});
  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  // On web, the reset link can point at this app with ?oobCode=...
  final _code = TextEditingController(
    text: Uri.base.queryParameters['oobCode'] ?? '',
  );
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  bool _loading = false;

  Future<void> _reset() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      await AuthService.instance.confirmPasswordReset(_code.text, _pass.text);
      if (!mounted) return;
      showMsg(context, 'Password updated. You can log in now.');
      Navigator.popUntil(context, (r) => r.isFirst);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    for (final c in [_code, _pass, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Set new password',
    showBack: true,
    body: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Heading(
            tag: 'Account',
            title: 'Choose a new password',
            subtitle: 'Paste the code from your reset email (oobCode).',
          ),
          CardBox(
            padding: const EdgeInsets.all(20),
            child: Form(
              key: _form,
              child: Column(
                children: [
                  CustomTextField(
                    label: 'Reset code',
                    controller: _code,
                    prefixIcon: Icons.key_rounded,
                    validator: requiredField,
                  ),
                  CustomTextField(
                    label: 'New password',
                    controller: _pass,
                    obscureText: true,
                    prefixIcon: Icons.lock_outline_rounded,
                    validator: (v) =>
                        (v ?? '').length < 8 ? 'At least 8 characters' : null,
                  ),
                  CustomTextField(
                    label: 'Confirm new password',
                    controller: _confirm,
                    obscureText: true,
                    prefixIcon: Icons.lock_outline_rounded,
                    validator: (v) =>
                        v != _pass.text ? 'Passwords do not match' : null,
                  ),
                  CustomButton(
                    label: 'Update password',
                    isLoading: _loading,
                    onPressed: _reset,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
