import 'package:flutter/material.dart';

import '../utils/app_colors.dart';
import '../utils/responsive.dart';
import 'common.dart';

class NavItem {
  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final int badge;
  const NavItem(this.icon, this.selectedIcon, this.label, {this.badge = 0});
}

/// One navigation shell for every screen size:
/// * mobile  – bottom bar (optional raised centre action, like "Scan")
/// * tablet  – navigation rail + top bar
/// * desktop – sidebar + top bar
class AdaptiveNavScaffold extends StatelessWidget {
  final List<NavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final Widget body;
  final String title;
  final String brandSubtitle;
  final List<Widget> topActions;
  final bool showMobileAppBar;
  final int? raisedIndex;
  final Widget? sidebarFooter;
  final Widget? drawerHeader;

  const AdaptiveNavScaffold({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    required this.body,
    required this.title,
    this.brandSubtitle = 'Campus errands',
    this.topActions = const [],
    this.showMobileAppBar = true,
    this.raisedIndex,
    this.sidebarFooter,
    this.drawerHeader,
  });

  @override
  Widget build(BuildContext context) {
    final size = Responsive.of(context);
    switch (size) {
      case ScreenSize.mobile:
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: showMobileAppBar
              ? AppBar(
                  toolbarHeight: 60,
                  titleSpacing: 16,
                  automaticallyImplyLeading: items.length > 5,
                  title: Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 20,
                    ),
                  ),
                  actions: [...topActions, const SizedBox(width: 8)],
                )
              : null,
          body: body,
          bottomNavigationBar: items.length > 5
              ? null
              : _BottomBar(
                  items: items,
                  selected: selectedIndex,
                  onSelect: onSelect,
                  raisedIndex: raisedIndex,
                ),
          drawer: items.length > 5
              ? _NavDrawer(
                  items: items,
                  selected: selectedIndex,
                  onSelect: onSelect,
                  subtitle: brandSubtitle,
                  footer: sidebarFooter,
                )
              : null,
        );
      case ScreenSize.tablet:
        return Scaffold(
          backgroundColor: AppColors.background,
          body: Row(
            children: [
              SafeArea(
                child: SizedBox(
                  width: 92,
                  child: Column(
                    children: [
                      const SizedBox(height: 16),
                      const BrandMark(size: 42),
                      const SizedBox(height: 8),
                      Expanded(
                        child: NavigationRail(
                          selectedIndex: selectedIndex,
                          onDestinationSelected: onSelect,
                          labelType: NavigationRailLabelType.all,
                          minWidth: 88,
                          scrollable: true,
                          destinations: [
                            for (final it in items)
                              NavigationRailDestination(
                                icon: _badged(it.icon, it.badge),
                                selectedIcon: _badged(
                                  it.selectedIcon,
                                  it.badge,
                                ),
                                label: Text(
                                  it.label,
                                  textAlign: TextAlign.center,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: Column(
                  children: [
                    _TopBar(title: title, actions: topActions),
                    Expanded(child: body),
                  ],
                ),
              ),
            ],
          ),
        );
      case ScreenSize.desktop:
        return Scaffold(
          backgroundColor: AppColors.background,
          body: Row(
            children: [
              _Sidebar(
                items: items,
                selected: selectedIndex,
                onSelect: onSelect,
                subtitle: brandSubtitle,
                footer: sidebarFooter,
              ),
              Expanded(
                child: Column(
                  children: [
                    _TopBar(title: title, actions: topActions),
                    Expanded(child: body),
                  ],
                ),
              ),
            ],
          ),
        );
    }
  }
}

Widget _badged(IconData icon, int badge) => badge > 0
    ? Badge(
        label: Text(badge > 9 ? '9+' : '$badge'),
        backgroundColor: AppColors.danger,
        child: Icon(icon),
      )
    : Icon(icon);

class _TopBar extends StatelessWidget {
  final String title;
  final List<Widget> actions;
  const _TopBar({required this.title, required this.actions});
  @override
  Widget build(BuildContext context) => Container(
    height: 68,
    padding: EdgeInsets.symmetric(horizontal: Responsive.gutter(context)),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(bottom: BorderSide(color: AppColors.border)),
    ),
    child: SafeArea(
      bottom: false,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          ...actions,
        ],
      ),
    ),
  );
}

class _Brand extends StatelessWidget {
  final String subtitle;
  const _Brand({required this.subtitle});
  @override
  Widget build(BuildContext context) => Row(
    children: [
      const BrandMark(size: 40),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'CampusKuyog',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 17,
              ),
            ),
            Text(
              subtitle,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
    ],
  );
}

class _Sidebar extends StatelessWidget {
  final List<NavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;
  final String subtitle;
  final Widget? footer;
  const _Sidebar({
    required this.items,
    required this.selected,
    required this.onSelect,
    required this.subtitle,
    this.footer,
  });

  @override
  Widget build(BuildContext context) => Container(
    width: 256,
    color: AppColors.primaryDark,
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 22),
            child: _Brand(subtitle: subtitle),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final (i, it) in items.indexed)
                  _SideItem(
                    item: it,
                    selected: i == selected,
                    onTap: () => onSelect(i),
                  ),
              ],
            ),
          ),
          if (footer != null)
            Padding(padding: const EdgeInsets.all(12), child: footer),
        ],
      ),
    ),
  );
}

class _SideItem extends StatelessWidget {
  final NavItem item;
  final bool selected;
  final VoidCallback onTap;
  const _SideItem({
    required this.item,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Material(
      color: selected ? Colors.white.withAlpha(30) : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(
                selected ? item.selectedIcon : item.icon,
                size: 21,
                color: selected ? AppColors.accent : Colors.white70,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  item.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? Colors.white : Colors.white70,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 14,
                  ),
                ),
              ),
              if (item.badge > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 7,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${item.badge}',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: AppColors.primaryDark,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _NavDrawer extends StatelessWidget {
  final List<NavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;
  final String subtitle;
  final Widget? footer;
  const _NavDrawer({
    required this.items,
    required this.selected,
    required this.onSelect,
    required this.subtitle,
    this.footer,
  });

  @override
  Widget build(BuildContext context) => Drawer(
    backgroundColor: AppColors.primaryDark,
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(20),
            child: _Brand(subtitle: subtitle),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: [
                for (final (i, it) in items.indexed)
                  _SideItem(
                    item: it,
                    selected: i == selected,
                    onTap: () {
                      Navigator.pop(context);
                      onSelect(i);
                    },
                  ),
              ],
            ),
          ),
          if (footer != null)
            Padding(padding: const EdgeInsets.all(12), child: footer),
        ],
      ),
    ),
  );
}

/// Bottom navigation matching the UX Pilot mock: raised gold centre button.
class _BottomBar extends StatelessWidget {
  final List<NavItem> items;
  final int selected;
  final ValueChanged<int> onSelect;
  final int? raisedIndex;
  const _BottomBar({
    required this.items,
    required this.selected,
    required this.onSelect,
    this.raisedIndex,
  });

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: AppColors.border)),
      boxShadow: [
        BoxShadow(
          color: Color(0x14000000),
          blurRadius: 16,
          offset: Offset(0, -4),
        ),
      ],
    ),
    child: SafeArea(
      top: false,
      // The bar has a fixed height, so labels stop growing at 1.2x even
      // when the phone's font size is set larger (up to 2x on Android 14).
      // Everything else in the app still follows the system font size.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.2,
        child: SizedBox(
          height: 68,
          child: Row(
            children: [
              for (final (i, it) in items.indexed)
                Expanded(
                  child: i == raisedIndex
                      ? _Raised(
                          item: it,
                          selected: i == selected,
                          onTap: () => onSelect(i),
                        )
                      : _BottomItem(
                          item: it,
                          selected: i == selected,
                          onTap: () => onSelect(i),
                        ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _BottomItem extends StatelessWidget {
  final NavItem item;
  final bool selected;
  final VoidCallback onTap;
  const _BottomItem({
    required this.item,
    required this.selected,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) {
    final c = selected ? AppColors.primary : AppColors.textMuted;
    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: InkResponse(
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Badge(
              isLabelVisible: item.badge > 0,
              smallSize: 8,
              backgroundColor: AppColors.danger,
              child: Icon(
                selected ? item.selectedIcon : item.icon,
                color: c,
                size: 24,
              ),
            ),
            const SizedBox(height: 4),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  item.label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: c,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Raised extends StatelessWidget {
  final NavItem item;
  final bool selected;
  final VoidCallback onTap;
  const _Raised({
    required this.item,
    required this.selected,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: item.label,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        mainAxisSize: MainAxisSize.min,
        children: [
          Transform.translate(
            offset: const Offset(0, -8),
            child: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: AppColors.accent,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 4),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x33E8B214),
                    blurRadius: 12,
                    offset: Offset(0, 4),
                  ),
                ],
              ),
              child: Icon(
                item.selectedIcon,
                color: AppColors.primaryDark,
                size: 26,
              ),
            ),
          ),
          Flexible(
            child: Transform.translate(
              offset: const Offset(0, -4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  item.label,
                  maxLines: 1,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
