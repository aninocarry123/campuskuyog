import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/student_model.dart';
import '../../services/firestore_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/guide.dart';

class HomeTab extends StatelessWidget {
  final StudentModel student;
  final ValueNotifier<String?> currentRequest;
  final ValueChanged<int> onTab;
  const HomeTab({
    super.key,
    required this.student,
    required this.currentRequest,
    required this.onTab,
  });

  static const _active = {
    AppConstants.statusPosted,
    AppConstants.statusAccepted,
    AppConstants.statusHandedOff,
  };

  @override
  Widget build(BuildContext context) {
    final fs = FirestoreService.instance;
    final first = student.fullName.trim().split(' ').first;

    return StreamBuilder<List<ErrandModel>>(
      stream: fs.watchMyRequests(student.uid),
      builder: (context, reqSnap) => StreamBuilder<List<ErrandModel>>(
        stream: fs.watchMyRuns(student.uid),
        builder: (context, runSnap) {
          final reqs = reqSnap.data ?? <ErrandModel>[];
          final runs = runSnap.data ?? <ErrandModel>[];
          final activeReq = reqs
              .where((e) => _active.contains(e.status))
              .firstOrNull;
          final activeRun = runs
              .where(
                (e) =>
                    e.status == AppConstants.statusAccepted ||
                    e.status == AppConstants.statusHandedOff,
              )
              .firstOrNull;
          final recent = <(ErrandModel, String)>[
            for (final e in reqs) (e, 'Requested'),
            for (final e in runs) (e, 'Ran'),
          ]..sort((a, b) => b.$1.createdAt.compareTo(a.$1.createdAt));

          return ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              HeroCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hi, $first 👋',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'What do you need done today?',
                      style: TextStyle(color: Colors.white70, fontSize: 14),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: _HeroStat(
                            icon: Icons.stars_rounded,
                            value: '${student.points}',
                            label: 'Points',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _HeroStat(
                            icon: Icons.schedule_rounded,
                            value: student.serviceHours.toStringAsFixed(2),
                            label: 'Service hours',
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: _ActionTile(
                        icon: Icons.add_task_rounded,
                        color: AppColors.primary,
                        title: 'Request errand',
                        subtitle: 'Get help from a peer',
                        onTap: () {
                          currentRequest.value = null;
                          onTab(1);
                        },
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _ActionTile(
                        icon: Icons.directions_run_rounded,
                        color: AppColors.success,
                        title: 'Run errands',
                        subtitle: 'Earn service hours',
                        onTap: () => onTab(2),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 4),
              GuideCard(expanded: reqs.isEmpty && runs.isEmpty),
              const SectionLabel('Current errand'),
              if (activeReq == null && activeRun == null)
                const CardBox(
                  child: Row(
                    children: [
                      IconBadge(
                        Icons.check_circle_outline_rounded,
                        color: AppColors.textMuted,
                        size: 40,
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'No active errand right now.',
                          style: TextStyle(color: AppColors.textMuted),
                        ),
                      ),
                    ],
                  ),
                ),
              if (activeReq != null)
                CardBox(
                  child: Row(
                    children: [
                      IconBadge(categoryIcon(activeReq.category), size: 44),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'You requested ${activeReq.number}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 4),
                            StatusPill(activeReq.status),
                            const SizedBox(height: 6),
                            Text(
                              statusHelp(activeReq.status),
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.35,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () {
                          currentRequest.value = activeReq.id;
                          onTab(1);
                        },
                        child: const Text('View'),
                      ),
                    ],
                  ),
                ),
              if (activeRun != null)
                CardBox(
                  child: Row(
                    children: [
                      const IconBadge(
                        Icons.directions_run_rounded,
                        color: AppColors.success,
                        size: 44,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'You are running ${activeRun.number}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                            const SizedBox(height: 4),
                            StatusPill(activeRun.status),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => onTab(2),
                        child: const Text('Open'),
                      ),
                    ],
                  ),
                ),
              const SectionLabel('Your activity'),
              StatRow([
                StatTile(
                  '${reqs.length}',
                  'Requested',
                  icon: Icons.outbox_rounded,
                ),
                StatTile(
                  '${runs.length}',
                  'Errands run',
                  icon: Icons.directions_run_rounded,
                  color: AppColors.success,
                ),
              ]),
              const SectionLabel('Recent activity'),
              if (recent.isEmpty)
                const CardBox(
                  child: EmptyState(
                    icon: Icons.inbox_outlined,
                    title: 'Nothing yet',
                    message: 'Your requests and errands will show up here.',
                  ),
                ),
              for (final (e, role) in recent.take(4))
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
                              '${fmtDate(e.createdAt)} · $role',
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.textMuted,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              statusHelp(e.status),
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.35,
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
    );
  }
}

class _HeroStat extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  const _HeroStat({
    required this.icon,
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0x26FFFFFF),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      children: [
        Icon(icon, color: Colors.white, size: 24),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                label,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _ActionTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const _ActionTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => CardBox(
    margin: EdgeInsets.zero,
    onTap: onTap,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        IconBadge(icon, color: color, size: 46),
        const SizedBox(height: 14),
        Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
        ),
        const SizedBox(height: 2),
        Text(
          subtitle,
          style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
        ),
      ],
    ),
  );
}
