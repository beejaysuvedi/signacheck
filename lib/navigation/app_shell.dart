import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../screens/history_screen.dart';
import '../screens/home_screen.dart';
import '../screens/profile_screen.dart';
import '../screens/reports_screen.dart';
import '../theme/app_colors.dart';

/// Bottom navigation shell: Home, History, Reports, Profile.
///
/// Screens are kept alive with an [IndexedStack] so switching tabs preserves
/// scroll position and state.
class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  static const List<_TabItem> _tabs = [
    _TabItem('Home', Icons.dashboard_rounded, Icons.dashboard_outlined),
    _TabItem('History', Icons.history_rounded, Icons.history_outlined),
    _TabItem('Reports', Icons.description_rounded, Icons.description_outlined),
    _TabItem('Profile', Icons.person_rounded, Icons.person_outline_rounded),
  ];

  void _select(int index) {
    if (index == _index) return;
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: IndexedStack(
          index: _index,
          children: [
            HomeScreen(onTabSelected: _select),
            const HistoryScreen(),
            const ReportsScreen(),
            const ProfileScreen(),
          ],
        ),
        bottomNavigationBar: Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            border: Border(top: BorderSide(color: AppColors.border)),
          ),
          child: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: _select,
            backgroundColor: Colors.transparent,
            surfaceTintColor: Colors.transparent,
            height: 66,
            indicatorColor: AppColors.primaryBlueSoft,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            destinations: [
              for (final _TabItem tab in _tabs)
                NavigationDestination(
                  icon: Icon(tab.outlineIcon),
                  selectedIcon: Icon(tab.filledIcon),
                  label: tab.label,
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TabItem {
  const _TabItem(this.label, this.filledIcon, this.outlineIcon);

  final String label;
  final IconData filledIcon;
  final IconData outlineIcon;
}
