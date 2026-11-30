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
    await job();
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

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    await _run(
      context,
      () => FirestoreService.instance.updateStudent(widget.student.uid, {
        'fullName': _name.text.trim(),
        'email': _email.text.trim(),
        'program': _program.text.trim(),
        'yearLevel': _year ?? '',
        'phone': _phone.text.trim(),
      }),
      'Profile saved.',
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
                  const SizedBox(height: 12),
                  CustomTextField(
                    label: 'Full name',
                    controller: _name,
                    prefixIcon: Icons.person_outline_rounded,
                    validator: requiredField,
                  ),
                  CustomTextField(
                    label: 'Contact email',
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
              'Changing the contact email here does not change your login email. '
              'Your Student ID can only be corrected by USG/OSA.',
            ),
          ],
        ),
      ),
    ),
  );
}

// --------------------------------------------------------- change password

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});
  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _pass = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _pass.dispose();
    _confirm.dispose();
    super.dispose();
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
                    label: 'New password (8+ characters)',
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
                    isLoading: _busy,
                    onPressed: () async {
                      if (!_form.currentState!.validate()) return;
                      setState(() => _busy = true);
                      await _run(context, () async {
                        await AuthService.instance.updatePassword(_pass.text);
                        _pass.clear();
                        _confirm.clear();
                      }, 'Password updated.');
                      if (mounted) setState(() => _busy = false);
                    },
                  ),
                ],
              ),
            ),
            InfoBox.text(
              'For security, Firebase may ask you to log out and back in before '
              'changing your password.',
            ),
          ],
        ),
      ),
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
                'These control in-app alerts. Phone push notifications require '
                'Firebase Cloud Messaging to be set up by the campus admins.',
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
                        Pill(
                          r.type == 'dispute' ? 'Dispute' : 'Report',
                          AppColors.danger,
                        ),
                        const SizedBox(width: 8),
                        Pill(
                          r.status,
                          r.isOpen ? AppColors.warning : AppColors.success,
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
