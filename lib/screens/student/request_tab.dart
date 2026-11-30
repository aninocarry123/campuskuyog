import 'package:flutter/material.dart';

import '../../models/student_model.dart';
import '../../services/firestore_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';
import '../../widgets/custom_textfield.dart';
import '../../widgets/guide.dart';
import 'requester_flow.dart';

class RequestTab extends StatelessWidget {
  final StudentModel student;
  final ValueNotifier<String?> currentRequest;
  const RequestTab({
    super.key,
    required this.student,
    required this.currentRequest,
  });

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: currentRequest,
      builder: (context, id, _) => id == null
          ? _NewErrandForm(
              student: student,
              onCreated: (newId) => currentRequest.value = newId,
            )
          : RequesterFlow(
              errandId: id,
              student: student,
              onNew: () => currentRequest.value = null,
            ),
    );
  }
}

class _NewErrandForm extends StatefulWidget {
  final StudentModel student;
  final ValueChanged<String> onCreated;
  const _NewErrandForm({required this.student, required this.onCreated});
  @override
  State<_NewErrandForm> createState() => _NewErrandFormState();
}

class _NewErrandFormState extends State<_NewErrandForm> {
  final _details = TextEditingController();
  final _cost = TextEditingController(text: '0');
  String _category = AppConstants.catFood;
  String _urgency = AppConstants.urgencyWait;
  int _limit = AppConstants.timeLimits.first;
  bool _loading = false;

  static const _urgencies = [
    (
      AppConstants.urgencyWait,
      'Can wait',
      'Anytime within the time limit · fee +₱0',
      Icons.schedule_rounded,
      AppColors.textMuted,
    ),
    (
      AppConstants.urgencyNow,
      'Needed now',
      'Please start soon · fee +₱5',
      Icons.bolt_rounded,
      AppColors.warning,
    ),
    (
      AppConstants.urgencyVery,
      'Very urgent',
      'Shown first to runners · fee +₱10',
      Icons.local_fire_department_rounded,
      AppColors.danger,
    ),
  ];

  @override
  void initState() {
    super.initState();
    _cost.addListener(() {
      if (mounted) setState(() {});
    });
  }

  Future<void> _submit() async {
    final cost = int.tryParse(_cost.text.trim());
    if (_details.text.trim().isEmpty) {
      showMsg(context, 'Please add the errand details.');
      return;
    }
    if (cost == null || cost < 0) {
      showMsg(context, 'Enter a valid item total.');
      return;
    }
    setState(() => _loading = true);
    try {
      final e = await FirestoreService.instance.createErrand(
        requesterId: widget.student.uid,
        category: _category,
        details: _details.text.trim(),
        itemCost: cost,
        urgency: _urgency,
        timeLimitMinutes: _limit,
      );
      _details.clear();
      _cost.text = '0';
      widget.onCreated(e.id);
    } catch (e) {
      if (mounted) showMsg(context, errText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _details.dispose();
    _cost.dispose();
    super.dispose();
  }

  Widget _catTile(String c) {
    final sel = _category == c;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => setState(() => _category = c),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 10),
        decoration: BoxDecoration(
          color: sel ? AppColors.primaryLight : Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: sel ? AppColors.primary : AppColors.border,
            width: sel ? 2 : 1,
          ),
        ),
        child: Column(
          children: [
            Icon(
              categoryIcon(c),
              size: 28,
              color: sel ? AppColors.primary : AppColors.textMuted,
            ),
            const SizedBox(height: 8),
            Text(
              c,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: sel ? AppColors.primary : AppColors.text,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final first = widget.student.fullName.trim().split(' ').first;
    final cats = AppConstants.categories;
    final item = int.tryParse(_cost.text.trim()) ?? 0;
    final fee = AppConstants.feeForUrgency(_urgency);

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
      children: [
        Heading(
          tag: 'Requester',
          title: 'New errand',
          subtitle: 'Hi $first. Tell a fellow student what you need and when.',
        ),
        const GuideCard(),
        _SectionCard(
          step: 1,
          title: 'What do you need?',
          child: Column(
            children: [
              for (var i = 0; i < cats.length; i += 2) ...[
                Row(
                  children: [
                    Expanded(child: _catTile(cats[i])),
                    const SizedBox(width: 12),
                    Expanded(child: _catTile(cats[i + 1])),
                  ],
                ),
                if (i + 2 < cats.length) const SizedBox(height: 12),
              ],
            ],
          ),
        ),
        _SectionCard(
          step: 2,
          title: 'Details',
          child: Column(
            children: [
              CustomTextField(
                label: 'Describe your errand',
                controller: _details,
                maxLines: 3,
                hint: 'e.g. 1 rice meal and iced tea from the canteen',
              ),
              CustomTextField(
                label: 'Item total (₱)',
                controller: _cost,
                prefixIcon: Icons.payments_outlined,
                keyboardType: TextInputType.number,
              ),
            ],
          ),
        ),
        _SectionCard(
          step: 3,
          title: 'How urgent is it?',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (value, title, sub, icon, color) in _urgencies)
                OptionTile(
                  selected: _urgency == value,
                  title: title,
                  subtitle: sub,
                  icon: icon,
                  color: color,
                  onTap: () => setState(() => _urgency = value),
                ),
              const SizedBox(height: 6),
              const Text(
                'Time limit',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final m in AppConstants.timeLimits)
                    ChoiceChip(
                      label: Text(limitLabel(m)),
                      selected: _limit == m,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _limit = m),
                    ),
                ],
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
                'Summary',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              KeyValueRow('Item total', '₱$item'),
              KeyValueRow('Service fee (${urgencyLabel(_urgency)})', '₱$fee'),
              const Divider(height: 18),
              KeyValueRow(
                'You pay',
                '₱${item + fee}',
                bold: true,
                valueColor: AppColors.primary,
              ),
              const SizedBox(height: 4),
              const Text(
                'The service fee goes to the runner. You pay after the hand-off, in cash or points.',
                style: TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMuted,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 4),
        CustomButton(
          label: 'Submit errand request',
          icon: Icons.send_rounded,
          isLoading: _loading,
          onPressed: _submit,
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  final int step;
  final String title;
  final Widget child;
  const _SectionCard({
    required this.step,
    required this.title,
    required this.child,
  });

  @override
  Widget build(BuildContext context) => CardBox(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 13,
              backgroundColor: AppColors.primary,
              child: Text(
                '$step',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ],
        ),
        const SizedBox(height: 16),
        child,
      ],
    ),
  );
}
