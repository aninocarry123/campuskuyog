import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/auth_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_routes.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_textfield.dart';

/// Where reset emails come from (Firebase Authentication's sender for this
/// project), so students know what to look for, including in Spam.
const resetEmailSender = 'noreply@activity-57280.firebaseapp.com';

/// Returns to the student login screen (or the start, if it is not open).
void backToLogin(BuildContext context) {
  final nav = Navigator.of(context);
  var found = false;
  nav.popUntil((r) {
    if (r.settings.name == AppRoutes.studentAuth) found = true;
    return found || r.isFirst;
  });
  if (!found) nav.pushNamed(AppRoutes.studentAuth);
}

// ------------------------------------------------------------ forgot

/// Step 1: ask for the email and send Firebase's password reset link.
///
/// The link opens Firebase Authentication's secure reset page, where the
/// student sets the new password. Nothing about the reset is stored by the
/// app, and the reply is the same whether or not the email has an account.
class ForgotPasswordScreen extends StatefulWidget {
  /// Replaces [AuthService.sendPasswordReset] in tests.
  final Future<void> Function(String email)? sendReset;

  /// Seconds before the link can be sent again.
  final int resendSeconds;
  const ForgotPasswordScreen({
    super.key,
    this.sendReset,
    this.resendSeconds = 60,
  });
  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  bool _loading = false;
  String? _sentTo;
  int _wait = 0;
  Timer? _timer;

  Future<void> _send() async {
    FocusScope.of(context).unfocus();
    if (_loading || _wait > 0) return;
    if (_sentTo == null && !_form.currentState!.validate()) return;
    final email = _sentTo ?? _email.text.trim();
    setState(() => _loading = true);
    try {
      await (widget.sendReset ?? AuthService.instance.sendPasswordReset)(email);
      if (!mounted) return;
      final resent = _sentTo != null;
      setState(() => _sentTo = email);
      _startCooldown();
      if (resent) showMsg(context, 'A new link was sent. Use the newest one.');
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // Limits how often one phone can ask for links (Firebase also limits
  // requests per email and per device on its side).
  void _startCooldown() {
    _timer?.cancel();
    setState(() => _wait = widget.resendSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _wait--);
      if (_wait <= 0) t.cancel();
    });
  }

  String? _validateEmail(String? v) {
    final t = (v ?? '').trim();
    if (RegExp(r'^\d+$').hasMatch(t)) {
      return 'Enter an email address, not a Student ID';
    }
    return emailField(v);
  }

  @override
  void dispose() {
    _timer?.cancel();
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
          Heading(
            tag: 'Account',
            title: _sentTo == null ? 'Reset your password' : 'Check your email',
            subtitle: _sentTo == null
                ? 'Enter the email you log in with. We will email you a '
                      'secure link to choose a new password.'
                : null,
          ),
          if (_sentTo == null) _requestCard() else _sentCard(_sentTo!),
          InfoBox.text(AuthService.legacyResetHelp),
        ],
      ),
    ),
  );

  Widget _requestCard() => CardBox(
    padding: const EdgeInsets.all(20),
    child: Form(
      key: _form,
      child: Column(
        children: [
          CustomTextField(
            label: 'Email address',
            controller: _email,
            hint: 'you@school.edu.ph',
            prefixIcon: Icons.mail_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            validator: _validateEmail,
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
  );

  Widget _sentCard(String email) => CardBox(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(
          child: IconBadge(
            Icons.mark_email_read_rounded,
            color: AppColors.success,
            size: 60,
          ),
        ),
        const SizedBox(height: 14),
        Text(
          'If an account uses $email, a password reset link is on its way. '
          'The link works once and expires after 1 hour.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.textMuted, height: 1.4),
        ),
        const SizedBox(height: 16),
        const _Step(
          1,
          'Open the email from $resetEmailSender. Not in your inbox? '
          'Check Spam or Promotions.',
        ),
        const _Step(
          2,
          'Tap the link in the email. A secure page opens in your browser.',
        ),
        const _Step(3, 'Type your new password there and tap Save.'),
        const _Step(4, 'Come back and log in with your new password.'),
        const SizedBox(height: 12),
        CustomButton(
          label: 'Back to log in',
          icon: Icons.login_rounded,
          onPressed: () => backToLogin(context),
        ),
        const SizedBox(height: 10),
        CustomButton(
          label: _wait > 0 ? 'Resend link in ${_wait}s' : 'Resend link',
          outlined: true,
          isLoading: _loading,
          onPressed: _wait > 0 ? null : _send,
        ),
        const SizedBox(height: 4),
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            TextButton(
              onPressed: () => setState(() {
                _sentTo = null;
                _timer?.cancel();
                _wait = 0;
              }),
              child: const Text('Use a different email'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pushNamed(context, AppRoutes.resetPassword),
              child: const Text('Link not opening? Paste it here'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        InfoBox.text(
          'No email after a few minutes? Make sure it is the email you log '
          'in with. An email added in your profile only becomes your login '
          'email after you open the confirmation link sent to it.',
          tone: InfoTone.warning,
        ),
      ],
    ),
  );
}

class _Step extends StatelessWidget {
  final int n;
  final String text;
  const _Step(this.n, this.text);
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 12,
          backgroundColor: AppColors.primary,
          child: Text(
            '$n',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 12,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
      ],
    ),
  );
}

// ------------------------------------------------------------- reset

/// Sets the new password from a reset link, for when the link cannot open
/// Firebase's page (or opens this web app with `?oobCode=`). Accepts the
/// whole link from the email, checks it first, then asks for the password.
class ResetPasswordScreen extends StatefulWidget {
  /// Replace [AuthService.checkResetCode] / [AuthService.confirmPasswordReset]
  /// in tests.
  final Future<String> Function(String linkOrCode)? checkCode;
  final Future<void> Function(String linkOrCode, String password)? confirm;

  /// Prefilled link or code (the web app passes the one in its address).
  final String? initialLink;
  const ResetPasswordScreen({
    super.key,
    this.checkCode,
    this.confirm,
    this.initialLink,
  });
  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

enum _Stage { link, password, done }

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _linkForm = GlobalKey<FormState>();
  final _passForm = GlobalKey<FormState>();
  late final _link = TextEditingController(
    text: widget.initialLink ?? Uri.base.queryParameters['oobCode'] ?? '',
  );
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  _Stage _stage = _Stage.link;
  bool _loading = false;
  String? _email;
  String? _linkError;

  @override
  void initState() {
    super.initState();
    // Opened from a link (web): check it straight away.
    if (_link.text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  Future<void> _check() async {
    FocusScope.of(context).unfocus();
    if (_loading || !_linkForm.currentState!.validate()) return;
    setState(() {
      _loading = true;
      _linkError = null;
    });
    try {
      final email =
          await (widget.checkCode ?? AuthService.instance.checkResetCode)(
            _link.text,
          );
      if (mounted) {
        setState(() {
          _email = email;
          _stage = _Stage.password;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _linkError = errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (_loading || !_passForm.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      await (widget.confirm ?? AuthService.instance.confirmPasswordReset)(
        _link.text,
        _pass.text,
      );
      if (mounted) setState(() => _stage = _Stage.done);
    } catch (e) {
      if (!mounted) return;
      // The link expired or was used while the form was open: start over.
      setState(() {
        _linkError = errText(e);
        _stage = _Stage.link;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    for (final c in [_link, _pass, _confirm]) {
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
        children: switch (_stage) {
          _Stage.link => _linkStage(),
          _Stage.password => _passwordStage(),
          _Stage.done => _doneStage(),
        },
      ),
    ),
  );

  List<Widget> _linkStage() => [
    const Heading(
      tag: 'Account',
      title: 'Paste your reset link',
      subtitle:
          'Copy the whole link from the reset email (long-press it, then '
          'Copy link) and paste it below.',
    ),
    if (_linkError != null) ...[
      InfoBox(
        tone: InfoTone.danger,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_linkError!, style: const TextStyle(height: 1.4)),
            TextButton(
              onPressed: () => Navigator.pushReplacementNamed(
                context,
                AppRoutes.forgotPassword,
              ),
              child: const Text('Request a new link'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
    ],
    CardBox(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _linkForm,
        child: Column(
          children: [
            CustomTextField(
              label: 'Reset link',
              controller: _link,
              hint: 'https://activity-57280.firebaseapp.com/__/auth/action?…',
              prefixIcon: Icons.link_rounded,
              keyboardType: TextInputType.url,
              validator: requiredField,
            ),
            CustomButton(
              label: 'Continue',
              isLoading: _loading,
              onPressed: _check,
            ),
          ],
        ),
      ),
    ),
  ];

  List<Widget> _passwordStage() => [
    Heading(
      tag: 'Account',
      title: 'Choose a new password',
      subtitle: 'For $_email',
    ),
    CardBox(
      padding: const EdgeInsets.all(20),
      child: Form(
        key: _passForm,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CustomTextField(
              label: 'New password',
              controller: _pass,
              obscureText: true,
              prefixIcon: Icons.lock_outline_rounded,
              validator: strongPassword,
            ),
            CustomTextField(
              label: 'Confirm new password',
              controller: _confirm,
              obscureText: true,
              prefixIcon: Icons.lock_outline_rounded,
              validator: (v) =>
                  v != _pass.text ? 'Passwords do not match' : null,
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 14),
              child: Text(
                passwordRules,
                style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              ),
            ),
            CustomButton(
              label: 'Save new password',
              isLoading: _loading,
              onPressed: _save,
            ),
          ],
        ),
      ),
    ),
  ];

  List<Widget> _doneStage() => [
    const Heading(tag: 'Account', title: 'Password updated'),
    CardBox(
      padding: const EdgeInsets.all(22),
      child: Column(
        children: [
          const IconBadge(
            Icons.check_circle_rounded,
            color: AppColors.success,
            size: 60,
          ),
          const SizedBox(height: 14),
          const Text(
            'Your password was changed. Log in with your new password.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppColors.textMuted, height: 1.4),
          ),
          const SizedBox(height: 16),
          CustomButton(
            label: 'Go to log in',
            icon: Icons.login_rounded,
            onPressed: () => backToLogin(context),
          ),
        ],
      ),
    ),
  ];
}

// ------------------------------------------------------- older accounts

/// Older accounts registered with only a Student ID: add a login email to
/// the same account (same uid, all data kept). Needs the current password;
/// the email only becomes the login after its confirmation link is opened.
class LinkEmailScreen extends StatefulWidget {
  /// Replaces [AuthService.linkLegacyEmail] in tests.
  final Future<void> Function(String id, String password, String email)?
  linkEmail;
  const LinkEmailScreen({super.key, this.linkEmail});
  @override
  State<LinkEmailScreen> createState() => _LinkEmailScreenState();
}

class _LinkEmailScreenState extends State<LinkEmailScreen> {
  final _form = GlobalKey<FormState>();
  final _id = TextEditingController();
  final _pass = TextEditingController();
  final _email = TextEditingController();
  bool _loading = false;
  String? _sentTo;

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (_loading || !_form.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      final email = _email.text.trim();
      await (widget.linkEmail ??
          (id, p, e) => AuthService.instance.linkLegacyEmail(
            studentId: id,
            password: p,
            newEmail: e,
          ))(_id.text.trim(), _pass.text, email);
      if (mounted) setState(() => _sentTo = email);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    for (final c in [_id, _pass, _email]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Add your email',
    showBack: true,
    body: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Heading(
            tag: 'Older accounts',
            title: _sentTo == null
                ? 'Add an email to your account'
                : 'Check your email',
            subtitle: _sentTo == null
                ? 'CampusKuyog now logs in with email. Your errands, messages, '
                      'points and history stay with your account.'
                : null,
          ),
          if (_sentTo == null) _formCard() else _sentCard(_sentTo!),
          InfoBox.text(
            'Forgot your password? Visit the USG / OSA office with your school '
            'ID. They will add your email, then use "Forgot password?" on the '
            'login screen.',
          ),
        ],
      ),
    ),
  );

  Widget _formCard() => CardBox(
    padding: const EdgeInsets.all(20),
    child: Form(
      key: _form,
      child: Column(
        children: [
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
            label: 'Current password',
            controller: _pass,
            obscureText: true,
            prefixIcon: Icons.lock_outline_rounded,
            validator: requiredField,
          ),
          CustomTextField(
            label: 'Your email address',
            controller: _email,
            hint: 'you@school.edu.ph',
            prefixIcon: Icons.mail_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            validator: emailField,
          ),
          CustomButton(
            label: 'Send confirmation link',
            icon: Icons.send_rounded,
            isLoading: _loading,
            onPressed: _submit,
          ),
        ],
      ),
    ),
  );

  Widget _sentCard(String email) => CardBox(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(
          child: IconBadge(
            Icons.mark_email_read_rounded,
            color: AppColors.success,
            size: 60,
          ),
        ),
        const SizedBox(height: 14),
        _Step(1, 'Open the email we sent to $email (check Spam too).'),
        const _Step(2, 'Tap the link to confirm the address.'),
        _Step(
          3,
          'Log in with $email and your same password. Your Student ID no '
          'longer works for logging in.',
        ),
        const SizedBox(height: 8),
        CustomButton(
          label: 'Back to log in',
          icon: Icons.login_rounded,
          onPressed: () => backToLogin(context),
        ),
      ],
    ),
  );
}
