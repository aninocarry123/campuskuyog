import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/admin_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_textfield.dart';
import 'admin_pages.dart' show AdminPage;

typedef AdminList = ({
  List<AdminInfo> admins,
  List<AdminInvitation> invitations,
});

/// Super Admin only: invite administrators (the server makes a single-use
/// access code, shown here once), see administrators and invitations,
/// revoke unused invitations, and activate or deactivate administrators.
/// The server checks the Super Admin role again for every action.
class AdminManagementPage extends StatefulWidget {
  final String myUid;

  /// Replace [AdminService] calls in tests.
  final Future<AdminList> Function()? load;
  final Future<NewInvitation> Function(
    String email,
    String role,
    String office,
  )?
  invite;
  final Future<void> Function(String invitationId)? revoke;
  final Future<void> Function(String uid, bool active)? setStatus;

  const AdminManagementPage({
    super.key,
    required this.myUid,
    this.load,
    this.invite,
    this.revoke,
    this.setStatus,
  });

  @override
  State<AdminManagementPage> createState() => _AdminManagementPageState();
}

class _AdminManagementPageState extends State<AdminManagementPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  String _role = AdminService.admin;
  String _office = AppConstants.offices.first;
  bool _inviting = false;
  String? _busyId; // row being changed
  late Future<AdminList> _data = _load();

  Future<AdminList> _load() => (widget.load ?? AdminService.instance.list)();

  void _refresh() {
    setState(() {
      _data = _load();
    });
  }

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _invite() async {
    FocusScope.of(context).unfocus();
    if (_inviting || !_form.currentState!.validate()) return;
    setState(() => _inviting = true);
    try {
      final inv =
          await (widget.invite ??
              (e, r, o) => AdminService.instance.invite(
                email: e,
                role: r,
                office: o,
              ))(_email.text.trim(), _role, _office);
      if (!mounted) return;
      _email.clear();
      setState(() => _inviting = false);
      _refresh();
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _CodeDialog(inv: inv),
      );
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _inviting = false);
    }
  }

  Future<void> _revoke(AdminInvitation i) async {
    final ok = await confirmDialog(
      context,
      title: 'Revoke invitation?',
      message:
          'The access code sent to ${i.email} will stop working. You can '
          'create a new invitation later.',
      confirm: 'Revoke',
      danger: true,
    );
    if (!ok || !mounted) return;
    await _run(
      i.id,
      () => (widget.revoke ?? AdminService.instance.revoke)(i.id),
      'Invitation revoked.',
    );
  }

  Future<void> _setStatus(AdminInfo a, bool active) async {
    final ok = await confirmDialog(
      context,
      title: active ? 'Activate administrator?' : 'Deactivate administrator?',
      message: active
          ? '${a.fullName} will be able to log in and use the admin console '
                'again.'
          : '${a.fullName} will be signed out and cannot log in or use the '
                'admin console until activated again. Their history stays.',
      confirm: active ? 'Activate' : 'Deactivate',
      danger: !active,
    );
    if (!ok || !mounted) return;
    await _run(
      a.uid,
      () =>
          (widget.setStatus ??
          (u, v) =>
              AdminService.instance.setStatus(u, active: v))(a.uid, active),
      active ? 'Administrator activated.' : 'Administrator deactivated.',
    );
  }

  Future<void> _run(String id, Future<void> Function() job, String done) async {
    if (_busyId != null) return;
    setState(() => _busyId = id);
    try {
      await job();
      if (!mounted) return;
      showMsg(context, done);
      _refresh();
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) => AdminPage(
    subtitle:
        'Only you, as Super Admin, can add administrators. Each invitation '
        'gets a single-use access code that works for 24 hours, for the '
        'invited email only.',
    children: [
      _inviteCard(),
      const SizedBox(height: 16),
      FutureBuilder<AdminList>(
        future: _data,
        builder: (context, snap) {
          if (snap.hasError) {
            return Column(
              children: [
                ErrorState(snap.error!),
                TextButton(onPressed: _refresh, child: const Text('Try again')),
              ],
            );
          }
          if (!snap.hasData) return const Loading();
          return _lists(snap.data!);
        },
      ),
    ],
  );

  Widget _inviteCard() => CardBox(
    padding: const EdgeInsets.all(18),
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Create admin invitation',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 12),
          CustomTextField(
            label: 'Email of the new administrator',
            controller: _email,
            hint: 'name@email.com',
            prefixIcon: Icons.mail_outline_rounded,
            keyboardType: TextInputType.emailAddress,
            validator: emailField,
          ),
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _role,
                  decoration: const InputDecoration(
                    labelText: 'Role',
                    prefixIcon: Icon(Icons.shield_outlined, size: 20),
                  ),
                  items: const [
                    DropdownMenuItem(
                      value: AdminService.admin,
                      child: Text('Admin'),
                    ),
                    DropdownMenuItem(
                      value: AdminService.superAdmin,
                      child: Text('Super Admin'),
                    ),
                  ],
                  onChanged: (v) => setState(() => _role = v!),
                ),
              ),
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _office,
                  decoration: const InputDecoration(
                    labelText: 'Office',
                    prefixIcon: Icon(Icons.apartment_rounded, size: 20),
                  ),
                  items: [
                    for (final o in AppConstants.offices)
                      DropdownMenuItem(value: o, child: Text(o)),
                  ],
                  onChanged: (v) => setState(() => _office = v!),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          CustomButton(
            label: 'Create invitation and access code',
            icon: Icons.key_rounded,
            isLoading: _inviting,
            onPressed: _invite,
          ),
        ],
      ),
    ),
  );

  Widget _lists(AdminList d) {
    final active = d.admins.where((a) => a.active).toList();
    final inactive = d.admins.where((a) => !a.active).toList();
    List<AdminInvitation> inv(String s) =>
        d.invitations.where((i) => i.state == s).toList();
    final history = d.invitations
        .where((i) => i.state == 'used' || i.state == 'revoked')
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _section('Active administrators (${active.length})', [
          for (final a in active) _adminRow(a),
        ], empty: 'No active administrators.'),
        if (inactive.isNotEmpty)
          _section('Deactivated administrators (${inactive.length})', [
            for (final a in inactive) _adminRow(a),
          ]),
        _section('Pending invitations (${inv('pending').length})', [
          for (final i in inv('pending')) _inviteRow(i),
        ], empty: 'No pending invitations.'),
        _section('Expired invitations (${inv('expired').length})', [
          for (final i in inv('expired')) _inviteRow(i),
        ], empty: 'No expired invitations.'),
        if (history.isNotEmpty)
          _section('Used and revoked invitations (${history.length})', [
            for (final i in history) _inviteRow(i),
          ]),
      ],
    );
  }

  Widget _section(String title, List<Widget> rows, {String? empty}) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 6),
          if (rows.isEmpty && empty != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                empty,
                style: const TextStyle(color: AppColors.textMuted),
              ),
            ),
          ...rows,
        ],
      ),
    ),
  );

  Widget _adminRow(AdminInfo a) {
    final me = a.uid == widget.myUid;
    final busy = _busyId == a.uid;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        a.isSuper
            ? Icons.verified_user_rounded
            : Icons.admin_panel_settings_outlined,
        color: a.active ? AppColors.primary : AppColors.textMuted,
      ),
      title: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(a.fullName.isEmpty ? a.email : a.fullName),
          Pill(
            a.isSuper ? 'Super Admin' : 'Admin',
            a.isSuper ? AppColors.purple : AppColors.primary,
          ),
          if (!a.active) const Pill('Deactivated', AppColors.danger),
        ],
      ),
      subtitle: Text(
        [
          if (a.office.isNotEmpty) a.office,
          a.email,
          if (a.createdAt > 0) 'Added ${fmtDate(a.createdAt)}',
        ].join(' · '),
      ),
      trailing: me
          ? const Pill('You', AppColors.primary)
          : busy
          ? const SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(strokeWidth: 2.4),
            )
          : TextButton(
              style: TextButton.styleFrom(
                foregroundColor: a.active
                    ? AppColors.danger
                    : AppColors.success,
              ),
              onPressed: _busyId != null
                  ? null
                  : () => _setStatus(a, !a.active),
              child: Text(a.active ? 'Deactivate' : 'Activate'),
            ),
    );
  }

  Widget _inviteRow(AdminInvitation i) {
    final (label, color) = switch (i.state) {
      'pending' => ('Pending', AppColors.warning),
      'expired' => ('Expired', AppColors.textMuted),
      'used' => ('Used', AppColors.success),
      _ => ('Revoked', AppColors.danger),
    };
    final when = switch (i.state) {
      'pending' => 'Expires ${fmtDateTime(i.expiresAt)}',
      'expired' => 'Expired ${fmtDateTime(i.expiresAt)}',
      'used' when i.usedAt != null => 'Used ${fmtDateTime(i.usedAt!)}',
      _ => 'Created ${fmtDateTime(i.createdAt)}',
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.mail_lock_outlined),
      title: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(i.email),
          Pill(label, color),
          Pill(
            i.role == AdminService.superAdmin ? 'Super Admin' : 'Admin',
            AppColors.primary,
          ),
        ],
      ),
      subtitle: Text(
        [
          i.office,
          when,
          if (i.createdByName.isNotEmpty) 'by ${i.createdByName}',
        ].where((s) => s.isNotEmpty).join(' · '),
      ),
      trailing: i.state == 'pending'
          ? (_busyId == i.id
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.4),
                  )
                : TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.danger,
                    ),
                    onPressed: _busyId != null ? null : () => _revoke(i),
                    child: const Text('Revoke'),
                  ))
          : null,
    );
  }
}

/// Shows a new access code once, with a copy button.
class _CodeDialog extends StatefulWidget {
  final NewInvitation inv;
  const _CodeDialog({required this.inv});
  @override
  State<_CodeDialog> createState() => _CodeDialogState();
}

class _CodeDialogState extends State<_CodeDialog> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.inv.code));
    if (mounted) setState(() => _copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final inv = widget.inv;
    return AlertDialog(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      title: const Text(
        'Invitation created',
        style: TextStyle(fontWeight: FontWeight.w800),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Access code for ${inv.email} '
              '(${inv.role == AdminService.superAdmin ? 'Super Admin' : 'Admin'}, '
              '${inv.office}):',
              style: const TextStyle(height: 1.4),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
              decoration: BoxDecoration(
                color: AppColors.primaryLight,
                borderRadius: BorderRadius.circular(14),
              ),
              child: SelectableText(
                inv.code,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                  color: AppColors.primaryDark,
                ),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _copy,
              icon: Icon(_copied ? Icons.check_rounded : Icons.copy_rounded),
              label: Text(_copied ? 'Copied' : 'Copy code'),
            ),
            const SizedBox(height: 12),
            InfoBox.text(
              'This code is shown only now and is not stored anywhere in '
              'readable form. Send it privately to ${inv.email}. It works '
              'once, only with that email, until '
              '${fmtDateTime(inv.expiresAt)}.',
              tone: InfoTone.warning,
            ),
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
