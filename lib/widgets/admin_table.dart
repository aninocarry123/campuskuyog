import 'package:flutter/material.dart';

import '../utils/app_colors.dart';
import '../utils/responsive.dart';
import 'common.dart';

/// Search + filter chips + pagination. Renders a DataTable on wide screens
/// and cards on phones.
class AdminTable<T> extends StatefulWidget {
  final List<T> items;
  final List<String> columns;
  final List<DataCell> Function(T item) cells;
  final Widget Function(BuildContext context, T item) card;
  final bool Function(T item, String query)? search;
  final String searchHint;
  final List<(String, bool Function(T))> filters;
  final void Function(T item)? onTap;
  final int pageSize;
  final Widget? empty;
  final List<Widget> headerActions;

  const AdminTable({
    super.key,
    required this.items,
    required this.columns,
    required this.cells,
    required this.card,
    this.search,
    this.searchHint = 'Search',
    this.filters = const [],
    this.onTap,
    this.pageSize = 10,
    this.empty,
    this.headerActions = const [],
  });

  @override
  State<AdminTable<T>> createState() => _AdminTableState<T>();
}

class _AdminTableState<T> extends State<AdminTable<T>> {
  String _q = '';
  int _filter = 0;
  int _page = 0;

  List<T> get _visible {
    var l = widget.items;
    if (widget.filters.isNotEmpty) {
      l = l.where(widget.filters[_filter].$2).toList();
    }
    if (_q.isNotEmpty && widget.search != null) {
      l = l.where((e) => widget.search!(e, _q.toLowerCase())).toList();
    }
    return l;
  }

  @override
  Widget build(BuildContext context) {
    final all = _visible;
    final pages = (all.length / widget.pageSize).ceil().clamp(1, 1 << 30);
    if (_page >= pages) _page = pages - 1;
    final slice = all
        .skip(_page * widget.pageSize)
        .take(widget.pageSize)
        .toList();
    final wide = !Responsive.isMobile(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (widget.search != null)
              SizedBox(
                width: wide ? 320 : double.infinity,
                child: TextField(
                  onChanged: (v) => setState(() {
                    _q = v.trim();
                    _page = 0;
                  }),
                  decoration: InputDecoration(
                    hintText: widget.searchHint,
                    prefixIcon: const Icon(Icons.search_rounded),
                    isDense: true,
                  ),
                ),
              ),
            for (final (i, f) in widget.filters.indexed)
              ChoiceChip(
                label: Text('${f.$1} (${widget.items.where(f.$2).length})'),
                selected: _filter == i,
                showCheckmark: false,
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _filter == i ? Colors.white : AppColors.text,
                ),
                onSelected: (_) => setState(() {
                  _filter = i;
                  _page = 0;
                }),
              ),
            ...widget.headerActions,
          ],
        ),
        const SizedBox(height: 14),
        if (slice.isEmpty)
          widget.empty ??
              const CardBox(
                child: EmptyState(
                  icon: Icons.search_off_rounded,
                  title: 'No records',
                  message: 'Nothing matches the current search or filter.',
                ),
              )
        else if (wide)
          CardBox(
            padding: EdgeInsets.zero,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: LayoutBuilder(
                builder: (context, c) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minWidth: c.maxWidth),
                    child: DataTable(
                      showCheckboxColumn: false,
                      columnSpacing: 24,
                      headingRowHeight: 46,
                      dataRowMinHeight: 52,
                      dataRowMaxHeight: 68,
                      columns: [
                        for (final col in widget.columns)
                          DataColumn(label: Text(col)),
                      ],
                      rows: [
                        for (final item in slice)
                          DataRow(
                            onSelectChanged: widget.onTap == null
                                ? null
                                : (_) => widget.onTap!(item),
                            cells: widget.cells(item),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          )
        else
          ...slice.map((e) => widget.card(context, e)),
        if (pages > 1)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  '${_page * widget.pageSize + 1}–'
                  '${(_page * widget.pageSize + slice.length)} of ${all.length}',
                  style: const TextStyle(color: AppColors.textMuted),
                ),
                IconButton(
                  tooltip: 'Previous page',
                  onPressed: _page == 0 ? null : () => setState(() => _page--),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                IconButton(
                  tooltip: 'Next page',
                  onPressed: _page >= pages - 1
                      ? null
                      : () => setState(() => _page++),
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
