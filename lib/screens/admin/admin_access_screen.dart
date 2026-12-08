import 'package:flutter/material.dart';

import '../../services/admin_service.dart';
import '../../services/auth_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_textfield.dart';

/// USG / OSA administrator log in, and sign up with the single-use access
/// code from a Super Admin invitation (checked and redeemed on the server).
class AdminAccessScreen extends StatefulWidget {
  /// Replace [AdminService.redeem] and [AuthService.loginAdmin] in tests.
  final Future<void> Function(
    String name,
    String email,
    String pass,
    String code,
  )?
  redeem;
  final Future<void> Function(String email, String pass)? login;
  const AdminAccessScreen({super.key, this.redeem, this.login});
  @override
  State<AdminAccessScreen> createState() => _AdminAccessScreenState();
}

class _AdminAccessScreenState extends State<AdminAccessScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  final _code = TextEditingController();
  int _tab = 0; // 0 log in, 1 sign up
  bool _loading = false;

  Future<void> _login() => (widget.login ?? AuthService.instance.loginAdmin)(
    _email.text,
    _pass.text,
  );

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (_loading || !_form.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      if (_tab == 1) {
        await (widget.redeem ??
            (n, e, p, c) => AdminService.instance.redeem(
              fullName: n,
              email: e,
              password: p,
              code: c,
            ))(_name.text, _email.text, _pass.text, _code.text);
        if (!mounted) return;
        // The account exists now; the code is used up.
        _code.clear();
        try {
          await _login();
        } catch (_) {
          if (!mounted) return;
          setState(() => _tab = 0);
          showMsg(context, 'Admin account created. Log in to continue.');
          return;
        }
      } else {
        await _login();
      }
      if (mounted) Navigator.popUntil(context, (r) => r.isFirst);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _pass, _confirm, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final login = _tab == 0;
    return AppShell(
      title: 'Admin access',
      showBack: true,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 4, bottom: 12),
              child: Center(child: BrandLogo(height: 44)),
            ),
            Heading(
              tag: 'Admin',
              title: 'USG / OSA Admin',
              subtitle: login
                  ? 'Log in with your staff email.'
                  : 'Use the single-use access code from your Super Admin '
                        'invitation. It works once, for the invited email, '
                        'within 24 hours.',
            ),
            PillToggle(
              labels: const ['Log in', 'Sign up'],
              index: _tab,
              onChanged: (i) => setState(() => _tab = i),
            ),
            const SizedBox(height: 16),
            CardBox(
              padding: const EdgeInsets.all(20),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!login)
                      CustomTextField(
                        label: 'Full name',
                        controller: _name,
                        prefixIcon: Icons.person_outline_rounded,
                        validator: (v) => (v ?? '').trim().length < 3
                            ? 'Enter your full name'
                            : null,
                      ),
                    CustomTextField(
                      label: login ? 'Email address' : 'Invited email address',
                      controller: _email,
                      hint: 'you@email.com',
                      prefixIcon: Icons.mail_outline_rounded,
                      keyboardType: TextInputType.emailAddress,
                      validator: emailField,
                    ),
                    CustomTextField(
                      label: 'Password',
                      controller: _pass,
                      obscureText: true,
                      prefixIcon: Icons.lock_outline_rounded,
                      validator: login ? requiredField : strongPassword,
                    ),
                    if (!login)
                      CustomTextField(
                        label: 'Confirm Password',
                        controller: _confirm,
                        obscureText: true,
                        prefixIcon: Icons.lock_outline_rounded,
                        validator: (v) {
                          if (v == null || v.isEmpty) return 'Required';
                          if (v != _pass.text) return 'Passwords do not match';
                          return null;
                        },
                      ),
                    if (!login)
                      CustomTextField(
                        label: 'Single-use access code',
                        controller: _code,
                        hint: 'CK-XXXX-XXXX-XXXX',
                        prefixIcon: Icons.key_rounded,
                        validator: (v) =>
                            RegExp(
                              r'^CK-?[A-Z0-9]{4}-?[A-Z0-9]{4}-?[A-Z0-9]{4}$',
                            ).hasMatch((v ?? '').trim().toUpperCase())
                            ? null
                            : 'Enter the code, e.g. CK-7KQM-X3PD-9WTR',
                      ),
                    if (!login)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 10),
                        child: Text(
                          '$passwordRules Only invited people can sign up: '
                          'ask the Super Admin for an invitation.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    const SizedBox(height: 4),
                    CustomButton(
                      label: login ? 'Log in' : 'Create admin account',
                      isLoading: _loading,
                      onPressed: _submit,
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
}
