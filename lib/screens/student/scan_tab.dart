import 'package:flutter/material.dart';

import '../../models/errand_model.dart';
import '../../models/student_model.dart';
import '../../services/firestore_service.dart';
import '../../utils/app_colors.dart';
import '../../utils/app_constants.dart';
import '../../utils/responsive.dart';
import '../../widgets/common.dart';
import '../../widgets/errand_widgets.dart';
import '../errands/errand_actions.dart';
import '../qr/handoff.dart';

/// Runner: scan the requester's QR (or type the PIN).
/// Requester: show the hand-off code for active errands.
class ScanTab extends StatelessWidget {
  final StudentModel student;
  final bool runnerMode;
  final ValueChanged<bool> onModeChanged;
  const ScanTab({
    super.key,
    required this.student,
    required this.runnerMode,
    required this.onModeChanged,
  });

  @override
  Widget build(BuildContext context) {
    final fs = FirestoreService.instance;
    final g = Responsive.gutter(context);
    return ContentWidth(
      maxWidth: 680,
      child: Column(
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(g, 12, g, 0),
            child: PillToggle(
              labels: const ['Show my code', 'Scan runner hand-off'],
              index: runnerMode ? 1 : 0,
              onChanged: (i) => onModeChanged(i == 1),
            ),
          ),
          Expanded(
            child: runnerMode
                ? StreamBuilder<List<ErrandModel>>(
                    stream: fs.watchMyRuns(student.uid),
                    builder: (context, snap) {
                      if (snap.hasError) return ErrorState(snap.error!);
                      if (!snap.hasData) return const Loading();
                      final ready = snap.data!
                          .where((e) => e.readyForHandoff)
                          .toList();
                      final waiting = snap.data!
                          .where((e) => e.isRunning && !e.readyForHandoff)
                          .toList();
                      if (ready.isEmpty && waiting.isNotEmpty) {
                        return ListView(
                          padding: EdgeInsets.all(g),
                          children: [
                            InfoBox.text(
                              'Record the actual cost and upload the receipt '
                              'before confirming hand-off.',
                              tone: InfoTone.warning,
                            ),
                            for (final e in waiting)
                              ErrandCard(
                                errand: e,
                                showStatus: true,
                                onTap: () => openErrand(context, e.id),
                              ),
                          ],
                        );
                      }
                      return HandoffScanner(
                        candidates: ready,
                        runnerUid: student.uid,
                      );
                    },
                  )
                : StreamBuilder<List<ErrandModel>>(
                    stream: fs.watchMyRequests(student.uid),
                    builder: (context, snap) {
                      if (snap.hasError) return ErrorState(snap.error!);
                      if (!snap.hasData) return const Loading();
                      final active = snap.data!
                          .where((e) => e.isRunning)
                          .toList();
                      return ListView(
                        padding: EdgeInsets.fromLTRB(g, 12, g, 28),
                        children: [
                          if (active.isEmpty)
                            const CardBox(
                              child: EmptyState(
                                icon: Icons.qr_code_2_rounded,
                                title: 'No hand-off code yet',
                                message:
                                    'Your QR code and PIN appear here once a runner '
                                    'accepts your errand.',
                              ),
                            ),
                          for (final e in active) ...[
                            SectionHeader(
                              '${e.number} · ${e.displayTitle}',
                              trailing: StatusPill(e.status),
                            ),
                            if (e.status == AppConstants.statusAwaiting ||
                                !e.receiptRequired)
                              HandoffCodeCard(errand: e)
                            else
                              InfoBox.text(
                                'Waiting for the runner to record the receipt. '
                                'Your code will appear here.',
                                icon: Icons.hourglass_top_rounded,
                              ),
                          ],
                          const SizedBox(height: 4),
                          const Text(
                            'Codes are single-use and refresh automatically '
                            'every 10 minutes. Only show them in person.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
