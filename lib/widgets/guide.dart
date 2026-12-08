import 'package:flutter/material.dart';

import '../utils/app_colors.dart';
import 'common.dart';

const _requesterSteps = [
  'Switch to Requester mode and tap Post. Choose Canteen, Printing or Drop-off, add pickup and drop-off locations, budget, spending limit and reward.',
  'Wait for a verified runner to accept. You can cancel while the status is still "Pending".',
  'Follow the progress timeline: Accepted, In progress, Awaiting delivery. Purchase errands show the receipt and actual cost.',
  'At hand-off, show your QR code or 6-digit PIN (Scan tab). Codes are single-use and refresh every 10 minutes.',
  'Settle the item cost and reward in cash or points (100 points = 30 minutes of recognition hours for the runner), then rate your runner.',
];

const _runnerSteps = [
  'Switch to Runner mode and keep "Available" on. Live errands appear instantly; filter by category or search.',
  'Tap Accept, review the full details and spending limit, then confirm. Only one runner can win an errand.',
  'Tap Start, buy within the spending limit, record the actual cost and upload the receipt photo if required.',
  'At the drop-off, scan the requester QR code or enter their PIN to complete the errand.',
  'If paid in points, the points collect in your earned points. Convert them into community service hours in Points & Hours; USG/OSA validates them.',
];

class _StepList extends StatelessWidget {
  final String title;
  final IconData icon;
  final List<String> steps;
  const _StepList({
    required this.title,
    required this.icon,
    required this.steps,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconBadge(icon, size: 32),
            const SizedBox(width: 10),
            Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (final (i, s) in steps.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 22,
                  height: 22,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(
                    color: AppColors.primaryLight,
                    shape: BoxShape.circle,
                  ),
                  child: Text(
                    '${i + 1}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    s,
                    style: const TextStyle(fontSize: 13, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

Future<void> showGuide(BuildContext context) => showDialog<void>(
  context: context,
  builder: (c) => AlertDialog(
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    title: const Text(
      'How CampusKuyog works',
      style: TextStyle(fontWeight: FontWeight.w800),
    ),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            _StepList(
              title: 'Need an errand done?',
              icon: Icons.add_task_rounded,
              steps: _requesterSteps,
            ),
            SizedBox(height: 18),
            _StepList(
              title: 'Want to help?',
              icon: Icons.directions_run_rounded,
              steps: _runnerSteps,
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(c),
        child: const Text('Got it'),
      ),
    ],
  ),
);

class GuideCard extends StatelessWidget {
  final bool expanded;
  const GuideCard({super.key, this.expanded = false});

  @override
  Widget build(BuildContext context) {
    return CardBox(
      padding: EdgeInsets.zero,
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          key: ValueKey(expanded),
          initiallyExpanded: expanded,
          shape: const Border(),
          collapsedShape: const Border(),
          tilePadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
          leading: const IconBadge(
            Icons.lightbulb_outline_rounded,
            color: AppColors.warning,
            size: 38,
          ),
          title: const Text(
            'New here? How it works',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
          ),
          subtitle: const Text(
            'Quick guide for requesters and runners',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            _StepList(
              title: 'Requester',
              icon: Icons.add_task_rounded,
              steps: _requesterSteps,
            ),
            SizedBox(height: 14),
            _StepList(
              title: 'Runner',
              icon: Icons.directions_run_rounded,
              steps: _runnerSteps,
            ),
          ],
        ),
      ),
    );
  }
}
