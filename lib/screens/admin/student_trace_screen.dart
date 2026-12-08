import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/student_model.dart';
import '../../services/firestore_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/ui.dart';
import '../../widgets/common.dart';
import '../../widgets/custom_button.dart';

class StudentTraceScreen extends StatelessWidget {
  final String uid;
  const StudentTraceScreen({super.key, required this.uid});

  @override
  Widget build(BuildContext context) {
    final fs = FirestoreService.instance;
    return AppShell(
      title: 'Accounts',
      showBack: true,
      body: StreamBuilder<StudentModel?>(
        stream: fs.watchStudentDoc(uid),
        builder: (context, sSnap) => StreamBuilder<List<ErrandModel>>(
          stream: fs.watchAllErrands(),
          builder: (context, eSnap) {
            final err = sSnap.error ?? eSnap.error;
            if (err != null) return ErrorState(err);
            final s = sSnap.data;
            if (s == null || !eSnap.hasData) {
              return sSnap.connectionState == ConnectionState.waiting
                  ? const Loading()
                  : const Center(child: Text('Student not found.'));
            }
            final linked = eSnap.data!
                .where((e) => e.requesterId == uid || e.runnerId == uid)
                .toList();

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
              children: [
                CardBox(
                  padding: const EdgeInsets.all(18),
                  child: Row(
                    children: [
                      InitialsAvatar(
                        s.shareDetails ? s.fullName : '?',
                        size: 56,
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.shareDetails ? s.fullName : 'Name hidden',
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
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
                InfoBox.text(
                  s.shareDetails ? 'Shares name and details: Yes.' : 'Shares name and details: No. Only ID, status and category are shown.',
                  tone: s.shareDetails ? InfoTone.success : InfoTone.info,
                ),
                if (!s.shareDetails)
                  CustomButton(
                    label: s.permissionRequested
                        ? 'Permission requested'
                        : 'Ask student for permission',
                    icon: Icons.lock_open_rounded,
                    outlined: true,
                    onPressed: s.permissionRequested
                        ? null
                        : () async {
                            try {
                              await fs.requestPermission(uid);
                            } catch (e) {
                              if (context.mounted) showMsg(context, errText(e));
                            }
                          },
                  ),
                if (s.deletionRequested) ...[
                  const SizedBox(height: 12),
                  InfoBox.text(
                    'This student requested deletion of their data.',
                    tone: InfoTone.danger,
                  ),
                  CustomButton(
                    label: 'Erase student record',
                    color: AppColors.danger,
                    icon: Icons.delete_outline_rounded,
                    onPressed: () async {
                      final nav = Navigator.of(context);
                      final ok = await confirmDialog(
                        context,
                        title: 'Erase this student record?',
                        message:
                            'Their profile and personal details are deleted '
                            'as they asked. This cannot be undone.',
                        confirm: 'Erase',
                        danger: true,
                      );
                      if (!ok || !context.mounted) return;
                      final done = await runWithProgress(
                        context,
                        () => fs.eraseStudent(uid),
                        success: 'Student record erased.',
                      );
                      if (done) nav.pop();
                    },
                  ),
                ],
                const SectionLabel('Errands linked to this ID'),
                if (linked.isEmpty)
                  const CardBox(
                    child: EmptyState(
                      icon: Icons.assignment_outlined,
                      title: 'No errands',
                      message: 'This student has no linked errands.',
                    ),
                  ),
                for (final e in linked)
                  CardBox(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            IconBadge(categoryIcon(e.category), size: 40),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${e.number} · ${e.category}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    e.requesterId == uid
                                        ? 'Requester'
                                        : 'Runner',
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      color: AppColors.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            StatusPill(e.status),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          s.shareDetails
                              ? (e.details.isEmpty ? '—' : e.details)
                              : 'Details hidden: no consent',
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.4,
                            color: s.shareDetails
                                ? AppColors.text
                                : AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Item ₱${e.itemCost} + fee ₱${e.serviceFee}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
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
