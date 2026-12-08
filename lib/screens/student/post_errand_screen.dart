import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/student_model.dart';
import '../../services/attachment_service.dart';
import '../../services/firestore_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/responsive.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/errand_widgets.dart';
import '../errands/attachment_widgets.dart';
import '../errands/errand_actions.dart';

class PostErrandScreen extends StatefulWidget {
  final StudentModel student;

  /// An expired errand to repost: its details fill the form, and once the
  /// new errand is created the old one is linked to it.
  final ErrandModel? repostOf;

  /// The requester's own errand to edit before a runner takes it. The form
  /// is filled with its details; saving sends it back to USG/OSA review.
  final ErrandModel? editOf;
  const PostErrandScreen({
    super.key,
    required this.student,
    this.repostOf,
    this.editOf,
  });
  @override
  State<PostErrandScreen> createState() => _PostErrandScreenState();
}

class _PostErrandScreenState extends State<PostErrandScreen> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _details = TextEditingController();
  final _pickup = TextEditingController();
  final _dropoff = TextEditingController();
  final _cost = TextEditingController();
  final _limit = TextEditingController();
  final _reward = TextEditingController(text: '${AppConstants.baseFee}');
  final _notes = TextEditingController();
  String _category = AppConstants.catFood;

  /// Files picked for a printing / document errand, uploaded after the
  /// errand is created.
  List<PickedAttachment> _files = [];
  List<PickedAttachment> get _toUpload =>
      AttachmentRules.allowedFor(_category) ? _files : const [];
  String _urgency = AppConstants.urgencyWait;
  int _minutes = 30;
  DateTime? _customDeadline;
  bool _receipt = true;
  bool _loading = false;

  bool get _purchase => _category != AppConstants.catDocs;
  bool get _editing => widget.editOf != null;

  @override
  void initState() {
    super.initState();
    final r = widget.editOf ?? widget.repostOf;
    if (r != null) {
      _title.text = r.title;
      _details.text = r.details;
      _pickup.text = r.pickup;
      _dropoff.text = r.dropoff;
      _notes.text = r.instructions;
      _cost.text = r.itemCost > 0 ? '${r.itemCost}' : '';
      _limit.text = r.spendLimit > 0 ? '${r.spendLimit}' : '';
      _reward.text = '${r.serviceFee}';
      if (AppConstants.categories.contains(r.category)) _category = r.category;
      _urgency = r.urgency;
      _receipt = r.receiptRequired;
      if (AppConstants.timeLimits.contains(r.timeLimitMinutes)) {
        _minutes = r.timeLimitMinutes;
      }
      // Editing keeps the current "deliver by" time while it is still
      // comfortably ahead; otherwise the student picks a new one.
      final ahead = DateTime.fromMillisecondsSinceEpoch(r.deadline);
      if (_editing &&
          ahead.isAfter(DateTime.now().add(const Duration(minutes: 10)))) {
        _customDeadline = ahead;
      }
    }
    for (final c in [_title, _pickup, _dropoff, _cost, _limit, _reward]) {
      c.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _details,
      _pickup,
      _dropoff,
      _cost,
      _limit,
      _reward,
      _notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  int _int(TextEditingController c) =>
      int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  int get _deadlineMs =>
      (_customDeadline ?? DateTime.now().add(Duration(minutes: _minutes)))
          .millisecondsSinceEpoch;

  int get _limitMinutes =>
      ((_deadlineMs - DateTime.now().millisecondsSinceEpoch) / 60000)
          .ceil()
          .clamp(1, 24 * 60);

  ErrandModel get _preview => ErrandModel(
    id: 'preview',
    number: widget.editOf?.number ?? 'NEW',
    requesterId: widget.student.uid,
    category: _category,
    title: _title.text.trim().isEmpty
        ? 'Your errand title'
        : _title.text.trim(),
    details: _details.text.trim(),
    pickup: _pickup.text.trim(),
    dropoff: _dropoff.text.trim(),
    itemCost: _purchase ? _int(_cost) : 0,
    spendLimit: _purchase ? _int(_limit) : 0,
    serviceFee: _int(_reward),
    receiptRequired: _purchase && _receipt,
    urgency: _urgency,
    timeLimitMinutes: _limitMinutes,
    deadlineAt: _deadlineMs,
    createdAt: DateTime.now().millisecondsSinceEpoch,
  );

  Future<void> _pickTime() async {
    final now = TimeOfDay.now();
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: (now.hour + 1) % 24, minute: now.minute),
      helpText: 'Deliver by',
    );
    if (t == null) return;
    final n = DateTime.now();
    final d = DateTime(n.year, n.month, n.day, t.hour, t.minute);
    if (!d.isAfter(n.add(const Duration(minutes: 10)))) {
      if (mounted) {
        showMsg(context, 'Pick a time at least 10 minutes from now.');
      }
      return;
    }
    setState(() => _customDeadline = d);
  }

  Future<void> _submit() async {
    FocusScope.of(context).unfocus();
    if (!widget.student.isVerified) {
      showMsg(context, 'Verify your student ID before posting errands.');
      return;
    }
    if (!_form.currentState!.validate()) {
      showMsg(context, 'Please fix the highlighted fields.');
      return;
    }
    final e = _preview;
    if (_editing) return _saveEdit(e);
    final ok = await confirmDialog(
      context,
      title: 'Publish this errand?',
      message:
          'Runners nearby will see it right away. You pay after hand-off: '
          'up to ₱${e.spendLimit} for items + ₱${e.serviceFee} reward.'
          '${_toUpload.isEmpty ? '' : ' ${_toUpload.length} file${_toUpload.length == 1 ? '' : 's'} will be uploaded.'}',
      confirm: 'Publish',
      body: ErrandCard(errand: e),
    );
    if (!ok || !mounted) return;
    setState(() => _loading = true);
    try {
      final created = await FirestoreService.instance.createErrand(
        requesterId: widget.student.uid,
        category: e.category,
        title: _title.text.trim(),
        details: _details.text.trim(),
        pickup: e.pickup,
        dropoff: e.dropoff,
        instructions: _notes.text.trim(),
        itemCost: e.itemCost,
        spendLimit: e.spendLimit,
        reward: e.serviceFee,
        receiptRequired: e.receiptRequired,
        urgency: _urgency,
        timeLimitMinutes: _limitMinutes,
        deadlineAt: _deadlineMs,
      );
      final original = widget.repostOf;
      if (original != null) {
        // Link the expired errand so it cannot be renewed or reposted again.
        await FirestoreService.instance
            .markReposted(original.id, created.id)
            .catchError((Object _) {});
      }
      if (!mounted) return;
      // The errand exists now; files go up separately, so a failed upload
      // can be retried without ever creating a second errand.
      final files = _toUpload;
      var uploaded = 0;
      if (files.isNotEmpty) {
        uploaded = await showUploadDialog(context, created.id, files);
        if (!mounted) return;
      }
      showMsg(
        context,
        uploaded < files.length
            ? 'Your errand was submitted, but ${files.length - uploaded} '
                  'file${files.length - uploaded == 1 ? '' : 's'} did not '
                  'upload. Add ${files.length - uploaded == 1 ? 'it' : 'them'} '
                  'from the errand page.'
            : 'Your errand request has been submitted and is waiting for admin '
                  'approval.${files.isEmpty ? '' : ' ${files.length} file${files.length == 1 ? '' : 's'} attached.'}',
      );
      Navigator.pop(context);
      openErrand(context, created.id);
    } catch (err) {
      if (mounted) showMsg(context, errText(err));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveEdit(ErrandModel e) async {
    final original = widget.editOf!;
    final wasLive = original.status == AppConstants.statusPosted;
    final ok = await confirmDialog(
      context,
      title: 'Save changes to ${original.number}?',
      message:
          'Your errand goes back to USG/OSA for approval'
          '${wasLive ? ' and is hidden from runners until it is approved again' : ''}. '
          'You pay after hand-off: up to ₱${e.spendLimit} for items + '
          '₱${e.serviceFee} reward.',
      confirm: 'Save changes',
      cancel: 'Keep editing',
      body: ErrandCard(errand: e),
    );
    if (!ok || !mounted) return;
    setState(() => _loading = true);
    try {
      await FirestoreService.instance.editOwnErrand(
        original.id,
        requesterId: widget.student.uid,
        title: e.title,
        details: e.details,
        pickup: e.pickup,
        dropoff: e.dropoff,
        instructions: _notes.text.trim(),
        itemCost: e.itemCost,
        spendLimit: e.spendLimit,
        reward: e.serviceFee,
        receiptRequired: e.receiptRequired,
        urgency: _urgency,
        timeLimitMinutes: _limitMinutes,
        deadlineAt: _deadlineMs,
      );
      if (!mounted) return;
      showMsg(
        context,
        'Changes saved. ${original.number} is waiting for admin approval again.',
      );
      Navigator.pop(context);
    } catch (err) {
      if (mounted) showMsg(context, errText(err));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ------------------------------------------------------------------- UI

  Widget _label(String t, {String? hint}) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          t,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        if (hint != null)
          Text(
            hint,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
      ],
    ),
  );

  Widget _field(
    String label,
    TextEditingController c, {
    String? hint,
    IconData? icon,
    int maxLines = 1,
    int? maxLength,
    TextInputType? type,
    String? Function(String?)? validator,
    String? help,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label(label, hint: help),
        TextFormField(
          controller: c,
          maxLines: maxLines,
          maxLength: maxLength,
          keyboardType: type,
          validator: validator,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: icon == null ? null : Icon(icon, size: 20),
            counterText: '',
          ),
        ),
      ],
    ),
  );

  Widget _section(String title, List<Widget> children) => CardBox(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 14),
        ...children,
      ],
    ),
  );

  Widget _catTile(String c) {
    final sel = _category == c;
    final color = categoryColor(c);
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: _editing
          ? null
          : () => setState(() {
              _category = c;
              if (c == AppConstants.catDocs) _receipt = false;
              // Canteen orders take no files.
              if (!AttachmentRules.allowedFor(c)) _files = [];
            }),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        decoration: BoxDecoration(
          color: sel ? color.withAlpha(24) : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: sel ? color : AppColors.border,
            width: sel ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(categoryIcon(c), color: color, size: 26),
            const SizedBox(height: 8),
            Text(
              categoryLong(c),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: sel ? AppColors.text : AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String? _money(String? v, {bool required = true, int min = 0}) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return required ? 'Required' : null;
    final n = int.tryParse(t);
    if (n == null) return 'Whole pesos only';
    if (n < min) return 'Minimum ₱$min';
    return null;
  }

  List<Widget> _formSections() => [
    _section('What do you need?', [
      Row(
        children: [
          for (final (i, c) in AppConstants.postCategories.indexed) ...[
            if (i > 0) const SizedBox(width: 10),
            Expanded(child: _catTile(c)),
          ],
        ],
      ),
      if (_editing)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: InfoBox.text(
            'The category cannot be changed. To change it, cancel this errand '
            'and post a new one.',
            icon: Icons.lock_outline_rounded,
          ),
        ),
      const SizedBox(height: 16),
      _field(
        'Errand title',
        _title,
        hint: _category == AppConstants.catFood
            ? 'Chicken adobo rice + iced tea'
            : _category == AppConstants.catPrint
            ? 'Pick up 24-page photocopy'
            : 'Submit clearance form to Registrar',
        maxLength: 60,
        validator: (v) =>
            (v ?? '').trim().length < 4 ? 'Give a short, clear title' : null,
      ),
      _field(
        'Description',
        _details,
        hint: 'Item details, quantities, name to claim under…',
        maxLines: 3,
        maxLength: 400,
        validator: requiredField,
      ),
      if (AttachmentRules.allowedFor(_category) && _editing)
        InfoBox.text(
          'Add or remove files from the errand page.',
          icon: Icons.attach_file_rounded,
        )
      else if (AttachmentRules.allowedFor(_category))
        AttachmentPickerSection(
          category: _category,
          files: _files,
          onChanged: (f) => setState(() => _files = f),
        ),
    ]),
    _section('Where?', [
      _field(
        'Pickup location',
        _pickup,
        hint: 'Main Canteen, Stall 4',
        icon: Icons.trip_origin_rounded,
        validator: requiredField,
      ),
      _field(
        'Drop-off location',
        _dropoff,
        hint: 'Library, 2nd Floor',
        icon: Icons.place_outlined,
        validator: (v) {
          if (requiredField(v) != null) return 'Required';
          if (v!.trim().toLowerCase() == _pickup.text.trim().toLowerCase()) {
            return 'Drop-off must differ from pickup';
          }
          return null;
        },
      ),
    ]),
    _section('Budget & reward', [
      if (_purchase) ...[
        ResponsiveBuilder(
          builder: (context, size) {
            final a = _field(
              'Item cost / estimated budget (₱)',
              _cost,
              hint: '95',
              icon: Icons.payments_outlined,
              type: TextInputType.number,
              validator: (v) => _money(v),
            );
            final b = _field(
              'Maximum spending limit (₱)',
              _limit,
              hint: '120',
              icon: Icons.price_check_rounded,
              type: TextInputType.number,
              validator: (v) {
                final m = _money(v);
                if (m != null) return m;
                if (int.parse(v!.trim()) < _int(_cost)) {
                  return 'Must be at least the estimated cost';
                }
                if (int.parse(v.trim()) > 5000) return 'Max ₱5,000';
                return null;
              },
            );
            return size == ScreenSize.mobile
                ? Column(children: [a, b])
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: a),
                      const SizedBox(width: 14),
                      Expanded(child: b),
                    ],
                  );
          },
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _receipt,
          onChanged: (v) => setState(() => _receipt = v),
          title: const Text(
            'Require a receipt photo',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
          subtitle: const Text(
            'The runner must upload proof before hand-off.',
            style: TextStyle(fontSize: 12.5),
          ),
        ),
      ] else
        InfoBox.text(
          'Document drop-offs have no purchase. Completion is confirmed with '
          'your QR code / PIN.',
          icon: Icons.qr_code_2_rounded,
        ),
      _field(
        'Runner reward (₱)',
        _reward,
        icon: Icons.volunteer_activism_outlined,
        type: TextInputType.number,
        help: 'Suggested ₱${AppConstants.feeForUrgency(_urgency)}',
        validator: (v) {
          final m = _money(v, min: AppConstants.baseFee);
          if (m != null) return m;
          if (int.parse(v!.trim()) > AppConstants.maxReward) {
            return 'Max ₱${AppConstants.maxReward}';
          }
          return null;
        },
      ),
    ]),
    _section('When?', [
      _label('Deliver within'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final m in AppConstants.timeLimits)
            ChoiceChip(
              label: Text(limitLabel(m)),
              selected: _customDeadline == null && _minutes == m,
              showCheckmark: false,
              labelStyle: TextStyle(
                fontWeight: FontWeight.w700,
                color: _customDeadline == null && _minutes == m
                    ? Colors.white
                    : AppColors.text,
              ),
              onSelected: (_) => setState(() {
                _minutes = m;
                _customDeadline = null;
              }),
            ),
          ActionChip(
            avatar: const Icon(Icons.schedule_rounded, size: 18),
            label: Text(
              _customDeadline == null
                  ? 'Pick a time'
                  : 'By ${fmtTime(_customDeadline!.millisecondsSinceEpoch)}',
            ),
            onPressed: _pickTime,
          ),
        ],
      ),
      const SizedBox(height: 16),
      _label('Urgency'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final u in [
            AppConstants.urgencyWait,
            AppConstants.urgencyNow,
            AppConstants.urgencyVery,
          ])
            ChoiceChip(
              label: Text(urgencyLabel(u)),
              selected: _urgency == u,
              showCheckmark: false,
              labelStyle: TextStyle(
                fontWeight: FontWeight.w700,
                color: _urgency == u ? Colors.white : AppColors.text,
              ),
              onSelected: (_) => setState(() {
                final oldSuggested = AppConstants.feeForUrgency(_urgency);
                _urgency = u;
                if (_int(_reward) == oldSuggested) {
                  _reward.text = '${AppConstants.feeForUrgency(u)}';
                }
              }),
            ),
        ],
      ),
      const SizedBox(height: 16),
      _field(
        'Additional instructions (optional)',
        _notes,
        hint: 'No onions please · Call when you arrive',
        maxLines: 2,
        maxLength: 300,
      ),
    ]),
  ];

  Widget _summary() {
    final e = _preview;
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Summary',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (_purchase) KeyValueRow('Items (max)', '₱${e.spendLimit}'),
          KeyValueRow('Runner reward', '₱${e.serviceFee}'),
          const Divider(height: 18),
          KeyValueRow(
            'You pay at most',
            '₱${e.spendLimit + e.serviceFee}',
            bold: true,
            valueColor: AppColors.primary,
          ),
          const SizedBox(height: 4),
          const Text(
            'You pay after hand-off, in cash or points. Points become '
            'recognition hours for your runner.',
            style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final submit = CustomButton(
      label: _editing ? 'Review & save changes' : 'Review & publish',
      icon: Icons.send_rounded,
      isLoading: _loading,
      onPressed: _submit,
    );
    return AppShell(
      title: _editing
          ? 'Edit ${widget.editOf!.number}'
          : widget.repostOf == null
          ? 'Post new errand'
          : 'Repost ${widget.repostOf!.number}',
      showBack: true,
      maxWidth: 1100,
      body: Form(
        key: _form,
        child: ResponsiveBuilder(
          builder: (context, size) {
            final notVerified = !widget.student.isVerified
                ? InfoBox.text(
                    'You can fill this in now, but publishing unlocks once your '
                    'student ID is verified.',
                    tone: InfoTone.warning,
                  )
                : const SizedBox.shrink();
            // Not a lazy ListView: every field must stay mounted so that
            // Form.validate() also checks fields scrolled off-screen.
            if (size != ScreenSize.desktop) {
              return SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    notVerified,
                    ..._formSections(),
                    _summary(),
                    submit,
                  ],
                ),
              );
            }
            return SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(children: [notVerified, ..._formSections()]),
                  ),
                  const SizedBox(width: 24),
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SectionLabel('Live preview'),
                        ErrandCard(errand: _preview),
                        _summary(),
                        submit,
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
