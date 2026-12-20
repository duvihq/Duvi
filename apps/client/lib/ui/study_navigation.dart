import 'dart:ui' show SemanticsRole;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../features/byok/byok_widgets.dart';
import '../features/desk/study_controller.dart';
import '../features/settings/l10n/settings_zh.dart';
import '../l10n/desk_zh.dart';
import 'studio.dart';

const releaseVersion = String.fromEnvironment(
  'DUVI_RELEASE_VERSION',
  defaultValue: '0.2.0-beta',
);

const destinations = [
  ('calendar-days', Zh.navPlan, '/'),
  ('book-open', Zh.navVideos, '/videos'),
  ('camera', Zh.navCapture, '/capture'),
];

bool usesBottomBar(BuildContext context) =>
    MediaQuery.sizeOf(context).width < 840 ||
    MediaQuery.textScalerOf(context).scale(16) > 20;

class StudyNavigation extends StatelessWidget {
  const StudyNavigation(this.index, {super.key});
  final int index;

  @override
  Widget build(BuildContext context) => NavigationBar(
    selectedIndex: index.clamp(0, destinations.length - 1),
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

class DuviShellAppBar extends ConsumerWidget implements PreferredSizeWidget {
  const DuviShellAppBar({super.key, required this.activeIndex});

  final int activeIndex;

  @override
  Size get preferredSize => const Size.fromHeight(76);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final compact = usesBottomBar(context);
    final width = MediaQuery.sizeOf(context).width;
    final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
    final veryNarrow = width < 380 || largeText;
    final activeRoute = destinations[activeIndex.clamp(0, 2)].$3;
    return AppBar(
      toolbarHeight: 76,
      automaticallyImplyLeading: false,
      excludeHeaderSemantics: true,
      titleSpacing: 0,
      title: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1200),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.asset(
                    'assets/brand/app.png',
                    width: 40,
                    height: 40,
                    excludeFromSemantics: true,
                  ),
                ),
                if (!veryNarrow) ...[
                  gap8,
                  Image.asset(
                    'assets/brand/word.png',
                    width: 72,
                    semanticLabel: 'Duvi',
                  ),
                ],
                const Spacer(),
                if (!compact) ...[
                  Semantics(
                    container: true,
                    explicitChildNodes: true,
                    role: SemanticsRole.tabBar,
                    child: Row(
                      children: [
                        for (final (icon, label, route) in destinations)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: TextButton(
                              isSemanticButton: false,
                              style: TextButton.styleFrom(
                                backgroundColor: route == activeRoute
                                    ? paper
                                    : null,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                ),
                              ).copyWith(
                                side: WidgetStateProperty.resolveWith(
                                  (s) => s.contains(WidgetState.focused)
                                      ? focusSide
                                      : null,
                                ),
                              ),
                              onPressed: () {
                                if (route != activeRoute) context.go(route);
                              },
                              child: Semantics(
                                role: SemanticsRole.tab,
                                selected: route == activeRoute,
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  spacing: 8,
                                  children: [
                                    Glyph(icon, size: 20),
                                    Text(
                                      label,
                                      style: body.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const Spacer(),
                ],
                Flexible(
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: ByokStatusPill(compact: compact || veryNarrow),
                  ),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: Zh.settings,
                  onPressed: () => showStudyMenuSheet(context, ref),
                  icon: const Icon(Icons.tune_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Future<void> showStudyMenuSheet(BuildContext context, WidgetRef ref) =>
    showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(child: Text(Zh.subjects, style: heading)),
                  CloseButton(onPressed: () => Navigator.pop(sheet)),
                ],
              ),
              gap8,
              const Label('${Zh.subject} · ${Zh.edition}', color: mint),
              gap16,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheet);
                      context.push('/byok');
                    },
                    icon: const Icon(Icons.vpn_key_outlined),
                    label: const Text('BYOK / WorkBuddy'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheet);
                      context.push('/history');
                    },
                    icon: const Icon(Icons.show_chart_rounded),
                    label: const Text(Zh.history),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(sheet);
                      context.push('/school');
                    },
                    icon: const Icon(Icons.menu_book_outlined),
                    label: const Text(Zh.school),
                  ),
                ],
              ),
              gap8,
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(sheet);
                  context.push('/settings');
                },
                icon: const Icon(Icons.settings_outlined),
                label: const Text(SettingsZh.privacy),
              ),
              gap8,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final name in Zh.other) Label('$name · ${Zh.pending}'),
                ],
              ),
              gap16,
              const Text(Zh.info, style: caption),
              gap8,
              TextButton(
                onPressed: () {
                  ref.read(studyProvider.notifier).reset();
                  Navigator.pop(sheet);
                },
                child: const Text(Zh.reset),
              ),
              TextButton(
                onPressed: () => showLicensePage(
                  context: sheet,
                  applicationName: 'Duvi',
                  applicationVersion: releaseVersion,
                ),
                child: Text(Zh.notices(releaseVersion)),
              ),
            ],
          ),
        ),
      ),
    );
