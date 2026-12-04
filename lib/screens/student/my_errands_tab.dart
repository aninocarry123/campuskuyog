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
import '../ratings/rating_screens.dart';
import 'post_errand_screen.dart';

typedef _Filter = (String label, bool Function(ErrandModel) test);

class MyErrandsTab extends StatelessWidget {
  final StudentModel student;
  final bool runnerMode;
  const MyErrandsTab({
    super.key,
    required this.student,
    required this.runnerMode,
  });

  static final List<_Filter> _requester = [
    (
      'Active',
      (e) =>
          e.isPendingReview ||
          e.isOpen ||
          e.needsRecovery ||
          e.isRunning ||
          e.status == AppConstants.statusHandedOff ||
          e.status == AppConstants.statusDisputed,
    ),
    ('Awaiting approval', (e) => e.isPendingReview),
    ('Open', (e) => e.isOpen),
    ('Expired', (e) => e.isExpired),
    ('Accepted', (e) => e.status == AppConstants.statusAccepted),
    (
      'In progress',
      (e) =>
          e.status == AppConstants.statusInProgress ||
          e.status == AppConstants.statusAwaiting,
    ),
    ('Completed', (e) => e.isCompleted),
    ('Cancelled', (e) => e.status == AppConstants.statusCancelled),
    (
      'Declined',
      (e) =>
          e.status == AppConstants.statusDeclined ||
          e.status == AppConstants.statusRemoved,
    ),
    ('Disputed', (e) => e.status == AppConstants.statusDisputed),
  ];

  static final List<_Filter> _runner = [
    (
      'Active',
      (e) =>
          e.isRunning ||
          e.status == AppConstants.statusHandedOff ||
          e.status == AppConstants.statusPaid,
    ),
    ('Accepted', (e) => e.status == AppConstants.statusAccepted),
    ('Completed', (e) => e.isCompleted),
    ('Disputed', (e) => e.status == AppConstants.statusDisputed),
    ('All', (e) => true),
  ];

  @override
  Widget build(BuildContext context) {
    final uid = student.uid;
    // Errands this student removed from their list ("Remove from my list")
    // only appear under Archived, where they can be restored.
    final filters = <_Filter>[
      for (final f in runnerMode ? _runner : _requester)
        (f.$1, (ErrandModel e) => !e.hiddenFor(uid) && f.$2(e)),
      ('Archived', (ErrandModel e) => e.hiddenFor(uid)),
    ];
    final fs = FirestoreService.instance;
    return DefaultTabController(
      key: ValueKey(runnerMode),
      length: filters.length,
      child: StreamBuilder<List<ErrandModel>>(
        stream: runnerMode
            ? fs.watchMyRuns(student.uid)
            : fs.watchMyRequests(student.uid),
        builder: (context, snap) {
          final g = Responsive.gutter(context);
          final all = (snap.data ?? const <ErrandModel>[])
              .where((e) => !e.archived)
              .toList();
          return ContentWidth(
            maxWidth: 1100,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: EdgeInsets.fromLTRB(g, 12, g, 0),
                  // Wrap, not Row: with a large phone font size the buttons
                  // move under the title instead of overflowing.
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        runnerMode ? 'Errands I run' : 'My requests',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          TextButton.icon(
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => TransactionHistoryScreen(
                                  uid: student.uid,
                                  initialFilter: runnerMode ? 2 : 1,
                                ),
                              ),
                            ),
                            icon: Icon(
                              runnerMode
                                  ? Icons.savings_outlined
                                  : Icons.receipt_long_outlined,
                              size: 18,
                            ),
                            label: Text(runnerMode ? 'Earnings' : 'History'),
                          ),
                          if (!runnerMode)
                            FilledButton.icon(
                              onPressed: () => Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      PostErrandScreen(student: student),
                                ),
                              ),
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('Post'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                TabBar(
                  isScrollable: true,
                  padding: EdgeInsets.symmetric(horizontal: g - 12),
                  tabs: [
                    for (final f in filters)
                      Tab(
                        text: snap.hasData
                            ? '${f.$1} (${all.where(f.$2).length})'
                            : f.$1,
                      ),
                  ],
                ),
                Expanded(
                  child: snap.hasError
                      ? ListView(
                          padding: EdgeInsets.all(g),
                          children: [ErrorState(snap.error!)],
                        )
                      : !snap.hasData
                      ? Padding(
                          padding: EdgeInsets.all(g),
                          child: const SkeletonList(),
                        )
                      : TabBarView(
                          children: [
                            for (final f in filters)
                              _List(
                                items: all.where(f.$2).toList(),
                                label: f.$1,
                                runnerMode: runnerMode,
                              ),
                          ],
                        ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _List extends StatelessWidget {
  final List<ErrandModel> items;
  final String label;
  final bool runnerMode;
  const _List({
    required this.items,
    required this.label,
    required this.runnerMode,
  });

  @override
  Widget build(BuildContext context) {
    final g = Responsive.gutter(context);
    if (items.isEmpty) {
      return ListView(
        padding: EdgeInsets.all(g),
        children: [
          CardBox(
            child: EmptyState(
              icon: runnerMode
                  ? Icons.directions_run_rounded
                  : Icons.assignment_outlined,
              title: 'Nothing here',
              message: runnerMode
                  ? 'Errands you accept will show up here.'
                  : 'No ${label.toLowerCase()} requests.',
            ),
          ),
        ],
      );
    }
    final wide = !Responsive.isMobile(context);
    final cards = [
      for (final e in items)
        ErrandCard(
          errand: e,
          showStatus: true,
          onTap: () => openErrand(context, e.id),
        ),
    ];
    return ListView(
      padding: EdgeInsets.fromLTRB(g, 14, g, 28),
      children: [
        if (wide)
          ResponsiveGrid(
            minItemWidth: 340,
            maxColumns: 3,
            spacing: 12,
            runSpacing: 0,
            children: cards,
          )
        else
          ...cards,
        if (items.any((e) => e.status == AppConstants.statusHandedOff) &&
            !runnerMode)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              'Completed errands awaiting payment: open them to settle.',
              style: TextStyle(color: AppColors.textMuted, fontSize: 12.5),
            ),
          ),
      ],
    );
  }
}
