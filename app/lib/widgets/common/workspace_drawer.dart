import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../providers/site_settings_provider.dart';

/// A task that opens a workspace page outside the shell's tabs.
class WorkspaceDrawerShortcut {
  const WorkspaceDrawerShortcut(this.label, this.icon, this.onTap);

  final String label;
  final IconData icon;
  final VoidCallback onTap;
}

/// Uses Scaffold's native drawer animation, scrim, and edge gesture.
class WorkspaceDrawer extends StatelessWidget {
  const WorkspaceDrawer({
    super.key,
    required this.role,
    required this.tabs,
    required this.activeTab,
    required this.onTabSelected,
    this.shortcuts = const [],
    this.trailingTabs = 2,
  });

  final String role;
  final List<BottomNavigationBarItem> tabs;
  final int activeTab;
  final ValueChanged<int> onTabSelected;
  final List<WorkspaceDrawerShortcut> shortcuts;
  final int trailingTabs;

  @override
  Widget build(BuildContext context) {
    final siteName = context.watch<SiteSettingsProvider?>()?.siteName;
    final theme = Theme.of(context);
    final shortcutIndex = math.max(0, tabs.length - trailingTabs);
    void closeAndRun(VoidCallback onSelected) {
      Scaffold.of(context).closeDrawer();
      onSelected();
    }

    Widget tab(int index) {
      final item = tabs[index];
      final selected = activeTab == index;
      return _DrawerDestination(
        icon: selected ? item.activeIcon : item.icon,
        label: index == 0 ? 'Home' : item.label!,
        selected: selected,
        onTap: () => closeAndRun(() => onTabSelected(index)),
      );
    }

    return Drawer(
      width: math.min(320, MediaQuery.sizeOf(context).width * 0.84),
      backgroundColor: const Color(0xfffbf8f1),
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(right: Radius.circular(14)),
      ),
      clipBehavior: Clip.antiAlias,
      semanticLabel: 'Workspace navigation',
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          ColoredBox(
            color: AppColors.primaryGreenDark,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 8, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            siteName ?? 'Farmmantra',
                            style: theme.textTheme.titleLarge?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        CloseButton(
                          color: Colors.white,
                          onPressed: Scaffold.of(context).closeDrawer,
                        ),
                      ],
                    ),
                    Text(
                      role,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: Colors.white,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (var index = 0; index < shortcutIndex; index++) tab(index),
          for (final shortcut in shortcuts)
            _DrawerDestination(
              icon: Icon(shortcut.icon),
              label: shortcut.label,
              onTap: () => closeAndRun(shortcut.onTap),
            ),
          for (var index = shortcutIndex; index < tabs.length; index++)
            tab(index),
          SizedBox(height: 12 + MediaQuery.paddingOf(context).bottom),
        ],
      ),
    );
  }
}

class _DrawerDestination extends StatelessWidget {
  const _DrawerDestination({
    required this.icon,
    required this.label,
    required this.onTap,
    this.selected = false,
  });

  final Widget icon;
  final String label;
  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
    child: ListTile(
      minTileHeight: 48,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      leading: icon,
      title: Text(label),
      textColor: AppColors.primaryGreenDark,
      iconColor: AppColors.primaryGreenDark,
      selected: selected,
      selectedColor: AppColors.primaryGreenDark,
      selectedTileColor: const Color(0xffd5e9cd),
      onTap: onTap,
    ),
  );
}
