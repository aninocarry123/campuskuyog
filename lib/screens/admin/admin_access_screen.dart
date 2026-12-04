import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_textfield.dart';

class AdminAccessScreen extends StatefulWidget {
  const AdminAccessScreen({super.key});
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
  String _office = AppConstants.offices.first;
  bool _loading = false;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    if (_tab == 1 && _pass.text != _confirm.text) {
      showMsg(context, 'Passwords do not match.');
      return;
    }
    setState(() => _loading = true);
    try {
      if (_tab == 0) {
        await AuthService.instance.loginAdmin(_email.text, _pass.text);
      } else {
        await AuthService.instance.registerAdmin(
          fullName: _name.text,
          office: _office,
          email: _email.text,
          password: _pass.text,
          accessCode: _code.text,
        );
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
            Heading(
              tag: 'Admin',
              title: 'USG / OSA Admin',
              subtitle: login
                  ? 'Log in with your staff email.'
                  : 'Create an admin account with a single-use access code.',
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
                    if (!login) ...[
                      CustomTextField(
                        label: 'Full name',
                        controller: _name,
                        prefixIcon: Icons.person_outline_rounded,
                        validator: requiredField,
                      ),
                      const Text(
                        'Office',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      DropdownButtonFormField<String>(
                        isExpanded: true,
                        initialValue: _office,
                        decoration: const InputDecoration(
                          prefixIcon: Icon(Icons.apartment_rounded, size: 20),
                        ),
                        items: AppConstants.offices
                            .map(
                              (o) => DropdownMenuItem(value: o, child: Text(o)),
                            )
                            .toList(),
                        onChanged: (v) => setState(() => _office = v!),
                      ),
                      const SizedBox(height: 16),
                    ],
                    CustomTextField(
                      label: 'Staff email',
                      controller: _email,
                      hint: 'admin@usg.edu',
                      prefixIcon: Icons.mail_outline_rounded,
                      keyboardType: TextInputType.emailAddress,
                      validator: requiredField,
                    ),
                    CustomTextField(
                      label: login ? 'Password' : 'Password (8+ characters)',
                      controller: _pass,
                      obscureText: true,
                      prefixIcon: Icons.lock_outline_rounded,
                      validator: (v) {
                        if (v == null || v.isEmpty) return 'Required';
                        if (!login && v.length < 8) {
                          return 'At least 8 characters';
                        }
                        return null;
                      },
                    ),
                    if (!login)
                      CustomTextField(
                        label: 'Confirm Password',
                        controller: _confirm,
                        obscureText: true,
                        prefixIcon: Icons.lock_outline_rounded,
                        validator: (v) {
                          if (v == null || v.isEmpty) return 'Required';
                          if (v != _pass.text) return 'Passwords do not match.';
                          return null;
                        },
                      ),
                    if (!login)
                      CustomTextField(
                        label: 'Single-use access code',
                        controller: _code,
                        hint: 'KUYOG-XXXXXXXXXXXXXXXX',
                        prefixIcon: Icons.key_rounded,
                        validator: requiredField,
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
