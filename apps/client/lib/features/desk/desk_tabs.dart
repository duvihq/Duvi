import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/desk_zh.dart';
import '../../ui/studio.dart';

const destinations = [
  ('home', Zh.desk, '/'),
  ('calendar-days', Zh.plan, '/plan'),
  ('chart-line', Zh.history, '/history'),
];

class DeskTabs extends StatelessWidget {
  const DeskTabs({super.key, required this.selectedIndex});
  final int selectedIndex;

  static bool isCompact(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 840 ||
      MediaQuery.textScalerOf(context).scale(16) > 20;

  @override
  Widget build(BuildContext context) => NavigationBar(
    height: 72,
    backgroundColor: Colors.white,
    indicatorColor: const Color(0xffe8e7ff),
    selectedIndex: selectedIndex,
    onDestinationSelected: (i) {
      if (i == selectedIndex) return;
      final route = destinations[i].$3;
      if (i == 0) {
        context.go(route);
      } else {
        context.push(route);
      }
    },
    destinations: [
      for (final (icon, label, _) in destinations)
        NavigationDestination(icon: Glyph(icon), label: label),
    ],
  );
}
