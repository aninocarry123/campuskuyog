import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/student_model.dart';
import '../../models/transaction_model.dart';
import '../../services/auth_service.dart';
import '../../services/firestore_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_textfield.dart';

class AccountTab extends StatefulWidget {
  final StudentModel student;
  const AccountTab({super.key, required this.student});
  @override
  State<AccountTab> createState() => _AccountTabState();
}

class _AccountTabState extends State<AccountTab> {
  int _sub = 0;

  @override
  Widget build(BuildContext context) {
    final s = widget.student;
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        CardBox(
          padding: const EdgeInsets.all(18),
          child: Row(
            children: [
              InitialsAvatar(s.fullName, size: 60),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.fullName,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Student ID ${s.studentId}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        StatRow([
          StatTile(
            '${s.points}',
            'Points',
            icon: Icons.stars_rounded,
            color: AppColors.warning,
          ),
          StatTile(
            s.serviceHours.toStringAsFixed(2),
            'Service hours',
            icon: Icons.schedule_rounded,
            color: AppColors.success,
          ),
        ]),
        PillToggle(
          labels: const ['Info', 'Activities', 'Settings'],
          index: _sub,
          onChanged: (i) => setState(() => _sub = i),
        ),
        const SizedBox(height: 16),
        if (_sub == 0) _Info(student: s),
        if (_sub == 1) _Activities(student: s),
        if (_sub == 2) _Settings(student: s),
      ],
    );
  }
}

class _Info extends StatelessWidget {
  final StudentModel student;
  const _Info({required this.student});

  Widget _row(IconData icon, String label, String value, {bool last = false}) =>
      Column(
        children: [
          Row(
            children: [
              IconBadge(icon, size: 38),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    Text(
                      value.isEmpty ? 'Not set' : value,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: value.isEmpty
                            ? AppColors.textMuted
                            : AppColors.text,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!last) const Divider(height: 24),
        ],
      );

  @override
  Widget build(BuildContext context) {
    final s = student;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CardBox(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              _row(Icons.badge_outlined, 'Student ID (locked)', s.studentId),
              _row(Icons.mail_outline_rounded, 'Email', s.email),
              _row(Icons.school_outlined, 'Program', s.program),
              _row(Icons.phone_outlined, 'Phone', s.phone, last: true),
            ],
          ),
        ),
        InfoBox.text('Edit your info in the Settings tab.'),
      ],
    );
  }
}

class _Activities extends StatelessWidget {
  final StudentModel student;
  const _Activities({required this.student});

  @override
  Widget build(BuildContext context) {
    final fs = FirestoreService.instance;
    return StreamBuilder<List<ErrandModel>>(
      stream: fs.watchMyRequests(student.uid),
      builder: (context, reqSnap) => StreamBuilder<List<ErrandModel>>(
        stream: fs.watchMyRuns(student.uid),
        builder: (context, runSnap) => StreamBuilder<Map<String, TransactionModel>>(
          stream: fs.watchRunnerTransactions(student.uid),
          builder: (context, txSnap) {
            final tx = txSnap.data ?? {};
            final items = <(ErrandModel, bool)>[
              for (final e in reqSnap.data ?? <ErrandModel>[]) (e, false),
              for (final e in runSnap.data ?? <ErrandModel>[]) (e, true),
            ]..sort((a, b) => b.$1.createdAt.compareTo(a.$1.createdAt));

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InfoBox.text(
                  'Your activities are read-only. Only a USG/OSA admin can correct or remove them.',
                ),
                if (items.isEmpty)
                  const CardBox(
                    child: EmptyState(
                      icon: Icons.history_rounded,
                      title: 'No activities yet',
                      message:
                          'Errands you request or run will be listed here.',
                    ),
                  ),
                for (final (e, ran) in items)
                  CardBox(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IconBadge(categoryIcon(e.category), size: 42),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      '${e.number} · ${e.category}',
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  StatusPill(e.status),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${fmtDate(e.createdAt)} · ${ran ? 'You ran this' : 'You requested this'}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: AppColors.textMuted,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Item ₱${e.itemCost} + fee ₱${e.serviceFee}'
                                '${ran && tx[e.id] != null && tx[e.id]!.hoursEarned > 0 ? ' · ${fmtHours(tx[e.id]!.hoursEarned)} hr' : ''}',
                                style: const TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Section extends StatelessWidget {
  final String title;
  final Widget child;
  const _Section({required this.title, required this.child});
  @override
  Widget build(BuildContext context) => CardBox(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 16),
        child,
      ],
    ),
  );
}

class _Settings extends StatefulWidget {
  final StudentModel student;
  const _Settings({required this.student});
  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  late final _name = TextEditingController(text: widget.student.fullName);
  late final _email = TextEditingController(text: widget.student.email);
  late final _program = TextEditingController(text: widget.student.program);
  late final _phone = TextEditingController(text: widget.student.phone);
  final _newPass = TextEditingController();
  bool _busy = false;

  Future<void> _run(Future<void> Function() job, String ok) async {
    setState(() => _busy = true);
    try {
      await job();
      if (mounted) showMsg(context, ok);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    for (final c in [_name, _email, _program, _phone, _newPass]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fs = FirestoreService.instance;
    final s = widget.student;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (s.permissionRequested)
          InfoBox.text(
            'An admin asked to view your name and details. Turn on sharing below to allow it.',
            tone: InfoTone.warning,
          ),
        _Section(
          title: 'Edit my info',
          child: Column(
            children: [
              CustomTextField(
                label: 'Full name',
                controller: _name,
                prefixIcon: Icons.person_outline_rounded,
                validator: requiredField,
              ),
              CustomTextField(
                label: 'Email (optional)',
                controller: _email,
                prefixIcon: Icons.mail_outline_rounded,
                keyboardType: TextInputType.emailAddress,
              ),
              CustomTextField(
                label: 'Program (optional)',
                controller: _program,
                prefixIcon: Icons.school_outlined,
                hint: 'BSIT-3B',
              ),
              CustomTextField(
                label: 'Phone (optional)',
                controller: _phone,
                prefixIcon: Icons.phone_outlined,
                keyboardType: TextInputType.phone,
              ),
              CustomButton(
                label: 'Save changes',
                isLoading: _busy,
                onPressed: () => _run(
                  () => fs.updateStudent(s.uid, {
                    'fullName': _name.text.trim().isEmpty
                        ? s.fullName
                        : _name.text.trim(),
                    'email': _email.text.trim(),
                    'program': _program.text.trim(),
                    'phone': _phone.text.trim(),
                  }),
                  'Saved.',
                ),
              ),
              const SizedBox(height: 10),
              CustomButton(
                label: 'Clear email, program and phone',
                outlined: true,
                onPressed: () {
                  _email.clear();
                  _program.clear();
                  _phone.clear();
                  _run(
                    () => fs.updateStudent(s.uid, {
                      'email': '',
                      'program': '',
                      'phone': '',
                    }),
                    'Cleared.',
                  );
                },
              ),
            ],
          ),
        ),
        _Section(
          title: 'Change password',
          child: Column(
            children: [
              CustomTextField(
                label: 'New password (8+ characters)',
                controller: _newPass,
                prefixIcon: Icons.lock_outline_rounded,
                obscureText: true,
              ),
              CustomButton(
                label: 'Update password',
                outlined: true,
                onPressed: () {
                  if (_newPass.text.length < 8) {
                    showMsg(context, 'Password must be at least 8 characters.');
                    return;
                  }
                  _run(() async {
                    await AuthService.instance.updatePassword(_newPass.text);
                    _newPass.clear();
                  }, 'Password updated.');
                },
              ),
            ],
          ),
        ),
        _Section(
          title: 'Privacy',
          child: Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Share my name and details with admins',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Off by default. Otherwise admins only see your Student ID, status and category.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Switch(
                value: s.shareDetails,
                onChanged: (v) => fs.updateStudent(s.uid, {
                  'shareDetails': v,
                  'permissionRequested': false,
                }),
              ),
            ],
          ),
        ),
        _Section(
          title: 'Delete my data',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Ask admins to erase your account and anonymize your errands.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMuted,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 14),
              CustomButton(
                label: s.deletionRequested
                    ? 'Deletion requested'
                    : 'Request deletion',
                color: AppColors.danger,
                outlined: true,
                onPressed: s.deletionRequested
                    ? null
                    : () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (c) => AlertDialog(
                            backgroundColor: Colors.white,
                            surfaceTintColor: Colors.transparent,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(22),
                            ),
                            title: const Text(
                              'Request deletion?',
                              style: TextStyle(fontWeight: FontWeight.w800),
                            ),
                            content: const Text(
                              'An admin will review and erase your data.',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c, false),
                                child: const Text('Cancel'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(c, true),
                                child: const Text('Request'),
                              ),
                            ],
                          ),
                        );
                        if (ok == true) {
                          _run(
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
          'Student ID and activity records cannot be edited or deleted here. Ask an admin.',
        ),
      ],
    );
  }
}
