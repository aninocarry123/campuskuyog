import 'package:flutter/material.dart';

import '../../models/social_models.dart';
import '../../models/student_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../services/social_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_textfield.dart';

Future<void> _run(
  BuildContext context,
  Future<void> Function() job,
  String ok,
) async {
  try {
    // Never spin forever (an offline save would otherwise wait until the
    // connection comes back).
    await job().timeout(const Duration(seconds: 30));
    if (context.mounted) showMsg(context, ok);
  } catch (e) {
    if (context.mounted) showMsg(context, errText(e));
  }
}

// ------------------------------------------------------------ edit profile

class EditProfileScreen extends StatefulWidget {
  final StudentModel student;
  const EditProfileScreen({super.key, required this.student});
  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.student.fullName);
  late final _email = TextEditingController(text: widget.student.email);
  late final _program = TextEditingController(text: widget.student.program);
  late final _phone = TextEditingController(text: widget.student.phone);
  late String? _year =
      AppConstants.yearLevels.contains(widget.student.yearLevel)
      ? widget.student.yearLevel
      : null;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _email, _program, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Asks for the current password before an email becomes the login.
  Future<String?> _askPassword(String email) {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        title: const Text(
          'Use this email to log in?',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'We will send a confirmation link to $email. After you open '
                'it, log in with this email (not your Student ID), and '
                'password reset emails will reach you there.',
                style: const TextStyle(height: 1.4),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: ctrl,
                obscureText: true,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Current password',
                  prefixIcon: Icon(Icons.lock_outline_rounded),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (ctrl.text.isEmpty) return;
              Navigator.pop(c, ctrl.text);
            },
            child: const Text('Send confirmation link'),
          ),
        ],
      ),
    );
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final email = _email.text.trim();
    final login = AuthService.instance.loginEmail;
    final changesLogin =
        email.isNotEmpty && email.toLowerCase() != (login ?? '').toLowerCase();
    String? password;
    if (changesLogin) {
      password = await _askPassword(email);
      if (password == null || !mounted) return;
    }
    setState(() => _busy = true);
    await _run(
      context,
      () async {
        if (changesLogin) {
          await AuthService.instance.requestLoginEmailChange(
            currentPassword: password!,
            newEmail: email,
          );
        }
        await FirestoreService.instance.updateStudent(widget.student.uid, {
          'fullName': _name.text.trim(),
          'email': email,
          'program': _program.text.trim(),
          'yearLevel': _year ?? '',
          'phone': _phone.text.trim(),
        });
        await FirestoreService.instance.recordActivity(
          widget.student.uid,
          'profile_update',
        );
      },
      changesLogin
          ? 'Saved. Open the link we sent to $email to finish switching your '
                'login email.'
          : 'Profile saved.',
    );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Profile information',
    showBack: true,
    body: Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CardBox(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KeyValueRow('Student ID (locked)', widget.student.studentId),
                  KeyValueRow(
                    'Login email',
                    AuthService.instance.loginEmail ?? '',
                  ),
                  const SizedBox(height: 12),
                  CustomTextField(
                    label: 'Full name',
                    controller: _name,
                    prefixIcon: Icons.person_outline_rounded,
                    validator: requiredField,
                  ),
                  CustomTextField(
                    label: 'Email',
                    controller: _email,
                    prefixIcon: Icons.mail_outline_rounded,
                    keyboardType: TextInputType.emailAddress,
                    validator: (v) =>
                        (v ?? '').trim().isEmpty ? null : emailField(v),
                  ),
                  CustomTextField(
                    label: 'Course / Program',
                    controller: _program,
                    prefixIcon: Icons.school_outlined,
                    hint: 'BSIT',
                  ),
                  const Text(
                    'Year level',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    isExpanded: true,
                    initialValue: _year,
                    hint: const Text('Select year'),
                    items: [
                      for (final y in AppConstants.yearLevels)
                        DropdownMenuItem(value: y, child: Text(y)),
                    ],
                    onChanged: (v) => setState(() => _year = v),
                  ),
                  const SizedBox(height: 16),
                  CustomTextField(
                    label: 'Phone (optional)',
                    controller: _phone,
                    prefixIcon: Icons.phone_outlined,
                    keyboardType: TextInputType.phone,
                  ),
                  CustomButton(
                    label: 'Save changes',
                    isLoading: _busy,
                    onPressed: _save,
                  ),
                ],
              ),
            ),
            InfoBox.text(
              'Saving a new email makes it your login email: we ask for your '
              'password and send a confirmation link first. Use a real email '
              'you can open, so you can reset a forgotten password. Your '
              'Student ID can only be corrected by USG/OSA.',
            ),
          ],
        ),
      ),
    ),
  );
}

// --------------------------------------------------------- change password

class ChangePasswordScreen extends StatefulWidget {
  /// 'student' or 'admin', for the account activity log.
  final String role;
  const ChangePasswordScreen({super.key, this.role = 'student'});
  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _current.dispose();
    _pass.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    await _run(context, () async {
      await AuthService.instance.changePassword(
        currentPassword: _current.text,
        newPassword: _pass.text,
        role: widget.role,
      );
      _current.clear();
      _pass.clear();
      _confirm.clear();
    }, 'Password updated. Use your new password next time you log in.');
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Change password',
    showBack: true,
    body: Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CardBox(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  CustomTextField(
                    label: 'Current password',
                    controller: _current,
                    obscureText: true,
                    prefixIcon: Icons.lock_clock_outlined,
                    validator: (v) => (v ?? '').isEmpty
                        ? 'Enter your current password'
                        : null,
                  ),
                  CustomTextField(
                    label: 'New password (8+ characters)',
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
                  CustomButton(
                    label: 'Update password',
                    isLoading: _busy,
                    onPressed: _submit,
                  ),
                ],
              ),
            ),
            InfoBox.text(
              'We ask for your current password so nobody can change it from '
              'a phone you left unlocked. Forgot it? Log out and use '
              '"Forgot password" on the login screen.',
              icon: Icons.shield_outlined,
            ),
          ],
        ),
      ),
    ),
  );
}

// ------------------------------------------------------- security & privacy

String activityLabel(String type) => switch (type) {
  'sign_in' => 'Signed in',
  'sign_in_failed' => 'Failed sign-in attempt',
  'sign_out' => 'Signed out',
  'password_change' => 'Password changed',
  'profile_update' => 'Profile updated',
  _ => type,
};

IconData activityIcon(String type) => switch (type) {
  'sign_in' => Icons.login_rounded,
  'sign_in_failed' => Icons.gpp_maybe_outlined,
  'sign_out' => Icons.logout_rounded,
  'password_change' => Icons.key_rounded,
  _ => Icons.edit_outlined,
};

/// Security responsibilities, the user's own recent account activity, and
/// a way to report a suspected security incident.
class SecurityPrivacyScreen extends StatelessWidget {
  final String uid;
  const SecurityPrivacyScreen({super.key, required this.uid});

  static const _responsibilities = [
    (
      Icons.password_rounded,
      'Keep your password to yourself',
      'USG/OSA will never ask for it. Use 8+ characters with letters and numbers, not reused from other sites.',
    ),
    (
      Icons.qr_code_2_rounded,
      'Show your hand-off code only at drop-off',
      'Your QR code / PIN confirms you received the item. Never send it in chat or before you have the item.',
    ),
    (
      Icons.devices_rounded,
      'Log out on shared or borrowed phones',
      'Logging out closes every screen and stops notifications on that device.',
    ),
    (
      Icons.chat_outlined,
      'Keep deals inside CampusKuyog',
      'Do not pay up front through outside apps or share personal details beyond the errand.',
    ),
    (
      Icons.flag_outlined,
      'Report anything suspicious',
      'Fake errands, scams or sign-ins you do not recognise. Reports go only to USG/OSA.',
    ),
  ];

  static const _protection = [
    'Only you and USG/OSA administrators can see your profile and Student ID.',
    'Your name is shown to others only if you allow it in Privacy settings.',
    'Your ID photo is deleted as soon as USG/OSA finishes verifying it.',
    'Data is sent over encrypted connections and stored by Google Firebase.',
    'You can ask for your data to be deleted in Privacy settings '
        '(Data Privacy Act of 2012, RA 10173).',
  ];

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Security & privacy',
    showBack: true,
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        const Heading(
          tag: 'Account safety',
          title: 'Keep your account safe',
          subtitle: 'What you can do, and what CampusKuyog does for you.',
        ),
        const SectionLabel('Your responsibilities'),
        CardBox(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Column(
            children: [
              for (final r in _responsibilities)
                ListTile(
                  leading: Icon(r.$1, color: AppColors.primary),
                  title: Text(
                    r.$2,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(r.$3),
                ),
            ],
          ),
        ),
        const SectionLabel('How your data is protected'),
        CardBox(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final p in _protection)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Padding(
                        padding: EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.check_circle_rounded,
                          size: 16,
                          color: AppColors.success,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(p, style: const TextStyle(height: 1.4)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SectionLabel('Recent account activity'),
        StreamBuilder<List<Map<String, dynamic>>>(
          stream: FirestoreService.instance.watchMyActivity(uid),
          builder: (context, snap) {
            if (snap.hasError) return ErrorState(snap.error!);
            if (!snap.hasData) return const Loading();
            final list = snap.data!.take(10).toList();
            return CardBox(
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: Column(
                children: [
                  if (list.isEmpty)
                    const EmptyState(
                      icon: Icons.history_rounded,
                      title: 'No activity yet',
                      message: 'Sign-ins and password changes appear here.',
                    ),
                  for (final a in list)
                    ListTile(
                      dense: true,
                      leading: Icon(
                        activityIcon('${a['type']}'),
                        color: AppColors.textMuted,
                      ),
                      title: Text(activityLabel('${a['type']}')),
                      subtitle: Text(
                        '${fmtDateTime(((a['at'] ?? 0) as num).toInt())} · '
                        '${a['platform'] ?? ''}',
                      ),
                    ),
                  const Padding(
                    padding: EdgeInsets.fromLTRB(14, 4, 14, 10),
                    child: Text(
                      'Don\'t recognise something? Change your password now, '
                      'then report it below.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        CustomButton(
          label: 'Change password',
          icon: Icons.lock_outline_rounded,
          outlined: true,
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ChangePasswordScreen()),
          ),
        ),
        const SizedBox(height: 10),
        CustomButton(
          label: 'Report a security concern',
          icon: Icons.report_gmailerrorred_rounded,
          color: AppColors.danger,
          onPressed: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => SecurityReportScreen(uid: uid)),
          ),
        ),
      ],
    ),
  );
}

/// Incident report: suspected account misuse, phishing, data exposure.
/// Goes to the USG/OSA Reports & Disputes queue as a "security" report.
class SecurityReportScreen extends StatefulWidget {
  final String uid;
  const SecurityReportScreen({super.key, required this.uid});
  @override
  State<SecurityReportScreen> createState() => _SecurityReportScreenState();
}

class _SecurityReportScreenState extends State<SecurityReportScreen> {
  static const reasons = [
    'Someone else used my account',
    'A sign-in I do not recognise',
    'Phishing or scam message',
    'My personal data was exposed',
    'A bug that shows other people\'s data',
    'Other security concern',
  ];
  String? _reason;
  final _details = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_reason == null) {
      showMsg(context, 'Choose what happened.');
      return;
    }
    if (_details.text.trim().length < 10) {
      showMsg(context, 'Describe what happened (10+ characters).');
      return;
    }
    setState(() => _busy = true);
    try {
      await SocialService.instance.submitReport(
        reporterId: widget.uid,
        reportedId: '',
        type: AppConstants.reportTypeSecurity,
        reason: _reason!,
        details: _details.text,
      );
      if (!mounted) return;
      showMsg(
        context,
        'Security report sent to USG/OSA. If your account may be '
        'compromised, change your password now.',
      );
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AppShell(
    title: 'Report a security concern',
    showBack: true,
    body: ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        const Heading(
          tag: 'Security',
          title: 'What happened?',
          subtitle:
              'Goes straight to USG/OSA administrators. Never include your '
              'password.',
        ),
        CardBox(
          padding: const EdgeInsets.all(14),
          child: Column(
            children: [
              for (final r in reasons)
                OptionTile(
                  selected: _reason == r,
                  title: r,
                  onTap: () => setState(() => _reason = r),
                ),
            ],
          ),
        ),
        CardBox(
          padding: const EdgeInsets.all(18),
          child: TextField(
            controller: _details,
            maxLines: 5,
            maxLength: 2000,
            decoration: const InputDecoration(
              labelText: 'Details',
              hintText: 'When did it happen, and what did you notice?',
              alignLabelWithHint: true,
            ),
          ),
        ),
        CustomButton(
          label: 'Send report',
          icon: Icons.send_rounded,
          color: AppColors.danger,
          isLoading: _busy,
          onPressed: _submit,
        ),
      ],
    ),
  );
}

// ---------------------------------------------------- notification settings

class NotificationSettingsScreen extends StatelessWidget {
  final StudentModel student;
  const NotificationSettingsScreen({super.key, required this.student});

  static const prefs = [
    (
      'errand',
      'Errand updates',
      'Accepted, started, receipt uploaded, delivered, completed',
    ),
    ('message', 'New messages', 'Chats with your runner or requester'),
    (
      'new_errand',
      'New errands nearby',
      'In-app alert when a new errand is posted (runner mode)',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final uid = student.uid;
    return AppShell(
      title: 'Notification settings',
      showBack: true,
      body: StreamBuilder<StudentModel?>(
        stream: AuthService.instance.watchStudent(uid),
        initialData: student,
        builder: (context, snap) {
          final s = snap.data ?? student;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              CardBox(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    for (final (key, title, sub) in prefs)
                      SwitchListTile(
                        value: s.wantsNotif(key),
                        title: Text(
                          title,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          sub,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        onChanged: (v) => _run(
                          context,
                          () => FirestoreService.instance.updateStudent(uid, {
                            'notifPrefs.$key': v,
                          }),
                          'Saved.',
                        ),
                      ),
                  ],
                ),
              ),
              InfoBox.text(
                'These settings apply to your account on every phone you sign '
                'in on, both for phone notifications and in-app alerts. Phone '
                'notifications also need notification permission for '
                'CampusKuyog in your phone\'s Settings. Message previews show '
                'the sender\'s first name and the start of the message.',
              ),
            ],
          );
        },
      ),
    );
  }
}

// --------------------------------------------------------- privacy settings

class PrivacySettingsScreen extends StatelessWidget {
  final StudentModel student;
  const PrivacySettingsScreen({super.key, required this.student});

  @override
  Widget build(BuildContext context) {
    final fs = FirestoreService.instance;
    return AppShell(
      title: 'Privacy settings',
      showBack: true,
      body: StreamBuilder<StudentModel?>(
        stream: AuthService.instance.watchStudent(student.uid),
        initialData: student,
        builder: (context, snap) {
          final s = snap.data ?? student;
          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              if (s.permissionRequested)
                InfoBox.text(
                  'An admin asked to view your name and details. Turn on sharing '
                  'below to allow it.',
                  tone: InfoTone.warning,
                ),
              CardBox(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: SwitchListTile(
                  value: s.shareDetails,
                  title: const Text(
                    'Share my name and details with admins',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  subtitle: const Text(
                    'Off by default. Otherwise admins only see your Student ID, '
                    'status and errand category.',
                    style: TextStyle(fontSize: 12.5),
                  ),
                  onChanged: (v) => _run(
                    context,
                    () => fs.updateStudent(s.uid, {
                      'shareDetails': v,
                      'permissionRequested': false,
                    }),
                    'Saved.',
                  ),
                ),
              ),
              CardBox(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Clear optional details',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Removes your phone number from your profile.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 12),
                    CustomButton(
                      label: 'Clear phone number',
                      outlined: true,
                      onPressed: () => _run(
                        context,
                        () => fs.updateStudent(s.uid, {'phone': ''}),
                        'Cleared.',
                      ),
                    ),
                  ],
                ),
              ),
              CardBox(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Delete my data',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Ask admins to erase your account and anonymize your errands.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 12),
                    CustomButton(
                      label: s.deletionRequested
                          ? 'Deletion requested'
                          : 'Request deletion',
                      color: AppColors.danger,
                      outlined: true,
                      onPressed: s.deletionRequested
                          ? null
                          : () async {
                              final ok = await confirmDialog(
                                context,
                                title: 'Request deletion?',
                                message:
                                    'An admin will review and erase your data.',
                                confirm: 'Request',
                                danger: true,
                              );
                              if (ok && context.mounted) {
                                _run(
                                  context,
                                  () => fs.updateStudent(s.uid, {
                                    'deletionRequested': true,
                                  }),
                                  'Deletion requested.',
                                );
                              }
                            },
                    ),
                  ],
                ),
              ),
              InfoBox.text(
                'Student ID and activity records cannot be edited or deleted here. '
                'Ask a USG/OSA admin.',
              ),
            ],
          );
        },
      ),
    );
  }
}

// --------------------------------------------------------------- my reports

class MyReportsScreen extends StatelessWidget {
  final String uid;
  const MyReportsScreen({super.key, required this.uid});
  @override
  Widget build(BuildContext context) => AppShell(
    title: 'My reports',
    showBack: true,
    body: StreamBuilder<List<ReportModel>>(
      stream: SocialService.instance.watchMyReports(uid),
      builder: (context, snap) {
        if (snap.hasError) return ErrorState(snap.error!);
        if (!snap.hasData) return const Loading();
        final list = snap.data!;
        return ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            if (list.isEmpty)
              const CardBox(
                child: EmptyState(
                  icon: Icons.flag_outlined,
                  title: 'No reports',
                  message:
                      'Reports and disputes you file will be tracked here.',
                ),
              ),
            for (final r in list)
              CardBox(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Pill(switch (r.type) {
                          'dispute' => 'Dispute',
                          'errand' => 'Errand report',
                          'security' => 'Security',
                          _ => 'Report',
                        }, AppColors.danger),
                        const SizedBox(width: 8),
                        Pill(
                          r.isUnderReview
                              ? 'Under review'
                              : r.status[0].toUpperCase() +
                                    r.status.substring(1),
                          r.needsAction ? AppColors.warning : AppColors.success,
                        ),
                        const Spacer(),
                        Text(
                          fmtDate(r.createdAt),
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      r.reason,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(r.details, style: const TextStyle(fontSize: 13)),
                    if (r.resolution.isNotEmpty) ...[
                      const Divider(height: 18),
                      Text(
                        'Resolution: ${r.resolution}',
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.success,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    ),
  );
}
