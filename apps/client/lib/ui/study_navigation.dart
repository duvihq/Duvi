import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/desk_zh.dart';
import 'studio.dart';

const destinations = [
  ('home', Zh.desk, '/'),
  ('calendar-days', Zh.plan, '/plan'),
  ('chart-line', Zh.history, '/history'),
];

bool usesBottomBar(BuildContext context) =>
    MediaQuery.sizeOf(context).width < 840 ||
    MediaQuery.textScalerOf(context).scale(16) > 20;

class StudyNavigation extends StatelessWidget {
  const StudyNavigation(this.index, {super.key});
  final int index;

  @override
  Widget build(BuildContext context) => NavigationBar(
    selectedIndex: index,
    height: 72,
    backgroundColor: Colors.white,
    indicatorColor: const Color(0xffe8e7ff),
    onDestinationSelected: (i) {
      if (i != index) context.go(destinations[i].$3);
    },
    destinations: [
      for (final (icon, label, _) in destinations)
        NavigationDestination(icon: Glyph(icon), label: label),
    ],
  );
}
