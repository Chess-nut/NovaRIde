import 'package:flutter/material.dart';

import 'package:novaride/shared/widgets/nova_kit.dart';

import '../pages/helmet_page.dart';
import '../pages/history_page.dart';
import '../pages/home_page.dart';
import '../pages/profile_page.dart';

/// The rider's bottom navigation bar: Home, Helmet, History, Profile
/// ("Nav bar / Rider" in the v2 redesign).
///
/// Helmet replaces the old Analytics tab and the Live Monitoring and
/// Location Tracker screens; History replaces Alerts. Labels are always
/// shown, the open tab gets the cyan pill, and each tab is a full quarter
/// of an 80 dp bar so a gloved thumb cannot miss it.
///
/// Lives here rather than inside a screen so every rider screen can reuse
/// it without importing another screen; it only needs to be told which
/// tab is open.
class NovaBottomNavBar extends StatelessWidget {
  const NovaBottomNavBar({super.key, required this.selectedIndex});

  /// 0 Home, 1 Helmet, 2 History, 3 Profile.
  final int selectedIndex;

  static const _items = [
    KitNavItem(NovaGlyph.house, 'Home'),
    KitNavItem(NovaGlyph.shieldCheck, 'Helmet'),
    KitNavItem(NovaGlyph.history, 'History'),
    KitNavItem(NovaGlyph.user, 'Profile'),
  ];

  void _onTabTapped(BuildContext context, int index) {
    if (index == selectedIndex) return;
    switchTab(context, index);
  }

  /// Opens tab [index] in place of the current one, as a tap on the bar
  /// would. Home's status band uses it to open Helmet.
  static void switchTab(BuildContext context, int index) {
    final page = switch (index) {
      0 => const HomePage(),
      1 => const HelmetPage(),
      2 => const HistoryPage(),
      _ => const ProfilePage(),
    };
    Navigator.of(context).pushReplacement(_noAnimationRoute(page));
  }

  /// A page route with no transition: switching tabs, not navigating.
  static Route<void> _noAnimationRoute(Widget page) {
    return PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) => page,
      transitionDuration: Duration.zero,
      reverseTransitionDuration: Duration.zero,
    );
  }

  @override
  Widget build(BuildContext context) {
    return KitNavBar(
      items: _items,
      selectedIndex: selectedIndex,
      onSelected: (i) => _onTabTapped(context, i),
    );
  }
}
