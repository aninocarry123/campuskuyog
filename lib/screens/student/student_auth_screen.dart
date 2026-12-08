import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/app_routes.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_textfield.dart';

/// Login + Registration. Pass `'register'` as the route argument to open
/// on the registration tab.
class StudentAuthScreen extends StatefulWidget {
  final bool startOnRegister;
  const StudentAuthScreen({super.key, this.startOnRegister = false});
  @override
  State<StudentAuthScreen> createState() => _StudentAuthScreenState();
}

class _StudentAuthScreenState extends State<StudentAuthScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _id = TextEditingController();
  final _email = TextEditingController();
  final _program = TextEditingController();
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  late int _tab = widget.startOnRegister ? 1 : 0; // 0 = log in, 1 = register
  String? _year;
  bool _agree = false;
  bool _share = false;
  bool _loading = false;

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) return;
    if (_tab == 1 && !_agree) {
      showMsg(context, 'Please accept the Data Privacy terms to continue.');
      return;
    }
    if (_loading) return;
    setState(() => _loading = true);
    // Outlives this screen, so the welcome message shows on the next one.
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (_tab == 0) {
        await AuthService.instance.loginStudent(_id.text, _pass.text);
      } else {
        await AuthService.instance.registerStudent(
          studentId: _id.text,
          fullName: _name.text,
          email: _email.text,
          program: _program.text,
          yearLevel: _year ?? '',
          password: _pass.text,
          shareDetails: _share,
        );
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 8),
            content: Text(
              'Account created. Next, upload your student ID so USG/OSA can '
              'verify you. We also sent a link to ${_email.text.trim()} to '
              'confirm your email.',
            ),
          ),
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
    for (final c in [_name, _id, _email, _program, _pass, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final login = _tab == 0;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    return AppShell(
      title: login ? 'Log in' : 'Create account',
      showBack: true,
      maxWidth: 620,
      body: SingleChildScrollView(
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(top: 4, bottom: 12),
              child: Center(child: BrandLogo(height: 44)),
            ),
            Heading(
              tag: 'Student',
              title: login ? 'Welcome back' : 'Create your account',
              subtitle: login
                  ? 'Log in with the email and password you registered with.'
                  : 'After registering, upload your student ID so USG/OSA can verify you.',
            ),
            PillToggle(
              labels: const ['Log in', 'Register'],
              index: _tab,
              onChanged: (i) => setState(() => _tab = i),
            ),
            const SizedBox(height: 16),
            CardBox(
              padding: const EdgeInsets.all(20),
              child: AutofillGroup(
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: login ? _loginFields() : _registerFields(wide),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _loginFields() => [
    CustomTextField(
      label: 'Email address',
      controller: _id,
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
      validator: requiredField,
    ),
    Align(
      alignment: Alignment.centerRight,
      child: TextButton(
        onPressed: () => Navigator.pushNamed(context, AppRoutes.forgotPassword),
        child: const Text('Forgot password?'),
      ),
    ),
    const SizedBox(height: 8),
    CustomButton(label: 'Log in', isLoading: _loading, onPressed: _submit),
    const SizedBox(height: 8),
    Center(
      child: TextButton(
        onPressed: () => setState(() => _tab = 1),
        child: const Text('New here? Create a student account'),
      ),
    ),
  ];

  List<Widget> _registerFields(bool wide) {
    Widget pair(Widget a, Widget b) => wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: a),
              const SizedBox(width: 14),
              Expanded(child: b),
            ],
          )
        : Column(children: [a, b]);

    return [
      CustomTextField(
        label: 'Full name',
        controller: _name,
        hint: 'Juan Dela Cruz',
        prefixIcon: Icons.person_outline_rounded,
        validator: (v) =>
            (v ?? '').trim().length < 3 ? 'Enter your full name' : null,
      ),
      pair(
        CustomTextField(
          label: 'Student ID number',
          controller: _id,
          hint: '2024123456',
          prefixIcon: Icons.badge_outlined,
          keyboardType: TextInputType.number,
          maxLength: 10,
          validator: (v) => RegExp(r'^\d{10}$').hasMatch((v ?? '').trim())
              ? null
              : 'Enter your 10-digit Student ID',
        ),
        CustomTextField(
          label: 'Email address',
          controller: _email,
          hint: 'you@email.com',
          prefixIcon: Icons.mail_outline_rounded,
          keyboardType: TextInputType.emailAddress,
          validator: emailField,
        ),
      ),
      pair(
        CustomTextField(
          label: 'Course / Program',
          controller: _program,
          hint: 'BSIT',
          prefixIcon: Icons.school_outlined,
          validator: requiredField,
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Year level',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _year,
              hint: const Text('Select year'),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.calendar_month_outlined, size: 20),
              ),
              items: [
                for (final y in AppConstants.yearLevels)
                  DropdownMenuItem(value: y, child: Text(y)),
              ],
              onChanged: (v) => setState(() => _year = v),
              validator: (v) => v == null ? 'Select your year level' : null,
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
      pair(
        CustomTextField(
          label: 'Password',
          controller: _pass,
          obscureText: true,
          prefixIcon: Icons.lock_outline_rounded,
          validator: strongPassword,
        ),
        CustomTextField(
          label: 'Confirm password',
          controller: _confirm,
          obscureText: true,
          prefixIcon: Icons.lock_outline_rounded,
          validator: (v) {
            if (v == null || v.isEmpty) return 'Required';
            if (v != _pass.text) return 'Passwords do not match';
            return null;
          },
        ),
      ),
      const Padding(
        padding: EdgeInsets.only(bottom: 6),
        child: Text(
          '$passwordRules Your email is how you log in and how you reset a '
          'forgotten password, so use one you can open.',
          style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
        ),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        dense: true,
        value: _agree,
        onChanged: (v) => setState(() => _agree = v ?? false),
        title: const Text(
          'I agree to the Data Privacy terms. CampusKuyog only keeps what is '
          'needed to run errands; my ID photo is deleted after review.',
          style: TextStyle(fontSize: 13),
        ),
      ),
      CheckboxListTile(
        contentPadding: EdgeInsets.zero,
        controlAffinity: ListTileControlAffinity.leading,
        dense: true,
        value: _share,
        onChanged: (v) => setState(() => _share = v ?? false),
        title: const Text(
          'Optional: let USG/OSA admins see my name and errand details to help solve problems',
          style: TextStyle(fontSize: 13),
        ),
      ),
      const SizedBox(height: 12),
      CustomButton(
        label: 'Create account',
        isLoading: _loading,
        onPressed: _submit,
      ),
      const SizedBox(height: 10),
      const Text(
        'Next step: verify your student ID. You can browse right away, but '
        'posting and accepting errands unlock once you are verified.',
        style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
      ),
    ];
  }
}
