import 'dart:ui' show SemanticsRole;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/desk_zh.dart';
import '../../l10n/paper_zh.dart';
import '../../ui/studio.dart';
import '../../ui/study_navigation.dart';
import '../../ui/study_text.dart';
import '../lesson/geometry.dart';
import '../settings/l10n/settings_zh.dart';
import 'plan.dart';
import 'study_controller.dart';

const _releaseVersion = String.fromEnvironment(
  'DUVI_RELEASE_VERSION',
  defaultValue: '0.1.1-beta',
);

class Desk extends ConsumerWidget {
  const Desk({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final day = ref.watch(studyProvider);
    final compact = usesBottomBar(context);
    final schoolInMain = !compact && !day.hasPlanEvidence;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 76,
        automaticallyImplyLeading: false,
        excludeHeaderSemantics: true,
        titleSpacing: 0,
        title: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1200),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.asset(
                      'assets/brand/app.png',
                      width: 42,
                      height: 42,
                      excludeFromSemantics: true,
                    ),
                  ),
                  gap8,
                  Image.asset(
                    'assets/brand/word.png',
                    width: 80,
                    semanticLabel: 'Duvi',
                  ),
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
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: TextButton(
                                isSemanticButton: false,
                                style:
                                    TextButton.styleFrom(
                                      backgroundColor: route == '/'
                                          ? paper
                                          : null,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 16,
                                      ),
                                    ).copyWith(
                                      side: WidgetStateProperty.resolveWith(
                                        (s) => s.contains(WidgetState.focused)
                                            ? focusSide
                                            : null,
                                      ),
                                    ),
                                onPressed: () {
                                  if (route != '/') context.push(route);
                                },
                                child: Semantics(
                                  role: SemanticsRole.tab,
                                  selected: route == '/',
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 8,
                                    children: [
                                      Glyph(icon, size: 21),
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
                    flex: 2,
                    child: Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: TextButton(
                        onPressed: () => _settings(context, ref),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                Zh.subject,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Icon(Icons.expand_more_rounded),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: compact ? const StudyNavigation(0) : null,
      body: SafeArea(
        child: Pair(
          main: Column(
            children: [
              const Welcome(),
              gap24,
              if (day.hasPlanEvidence)
                PlanCard(day, compact: true)
              else if (!day.awaitingQuizRecall)
                Panel(
                  padding: 16,
                  child: Tile(
                    'clipboard-check',
                    Zh.restart,
                    Zh.noHistory,
                    () => context.push('/quiz'),
                    tint: const Color(0xffefedff),
                  ),
                ),
              if (schoolInMain) ...[gap24, _SchoolLinks(day)],
            ],
          ),
          side: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!compact || day.paper != null || day.repair) ...[
                _Review(day),
                gap24,
              ],
              if (!schoolInMain) _SchoolLinks(day),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _settings(BuildContext context, WidgetRef ref) =>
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
                gap16,
                const Label('${Zh.subject} · ${Zh.edition}', color: mint),
                gap16,
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final name in Zh.other) Label('$name · ${Zh.pending}'),
                  ],
                ),
                gap24,
                const Text(Zh.info, style: caption),
                gap8,
                TextButton.icon(
                  onPressed: () {
                    Navigator.pop(sheet);
                    context.push('/settings');
                  },
                  icon: const Icon(Icons.settings_outlined),
                  label: const Text(SettingsZh.privacy),
                ),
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
                    applicationVersion: _releaseVersion,
                  ),
                  child: Text(Zh.notices(_releaseVersion)),
                ),
              ],
            ),
          ),
        ),
      );
}

class _SchoolLinks extends StatelessWidget {
  const _SchoolLinks(this.day);
  final StudyDay day;
  @override
  Widget build(BuildContext context) {
    final chapter = Tile(
      'book-marked',
      Zh.chapter(day.school),
      day.school.next == null ? Zh.finalChapter : Zh.sync,
      () => context.push('/school'),
    );
    final reference = Tile(
      'notebook-pen',
      PaperZh.reference,
      PaperZh.doc,
      () => context.push('/reference'),
    );
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(Zh.school),
          gap8,
          LayoutBuilder(
            builder: (context, box) {
              if (box.maxWidth < MediaQuery.textScalerOf(context).scale(560)) {
                return Column(
                  children: [chapter, const Divider(height: 1), reference],
                );
              }
              return Row(
                children: [
                  Expanded(flex: 6, child: chapter),
                  const SizedBox(
                    width: 24,
                    height: 48,
                    child: VerticalDivider(),
                  ),
                  Expanded(flex: 5, child: reference),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class Welcome extends StatelessWidget {
  const Welcome({super.key});
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide =
          box.maxWidth > 485 && MediaQuery.textScalerOf(context).scale(16) < 21;
      final art = Image.asset(
        'assets/brand/desk.png',
        width: wide ? box.maxWidth * .45 : 88,
        excludeFromSemantics: true,
      );
      return Container(
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xffdefaf2), Color(0xffc7f5ec), Color(0xffcee9ff)],
          ),
        ),
        child: Stack(
          alignment: AlignmentDirectional.centerEnd,
          children: [
            if (wide) PositionedDirectional(end: -4, child: art),
            Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          Zh.date(DateTime.now()),
                          style: caption.copyWith(
                            color: teal,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      if (!wide) art,
                    ],
                  ),
                  if (wide) gap16 else gap8,
                  SectionHeading(
                    Zh.headline,
                    level: 1,
                    style: wide && box.maxWidth > 550 ? title : heading,
                  ),
                  gap8,
                  SizedBox(
                    width: wide ? box.maxWidth * .49 : null,
                    child: const Text(Zh.sub, style: body),
                  ),
                  gap24,
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => context.push('/capture'),
                        icon: const Glyph('camera'),
                        label: const Text(Zh.capture),
                      ),
                      TextButton(
                        onPressed: () => context.push('/capture/sample'),
                        child: const Text('${Zh.demo}  ›'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

class _Review extends StatelessWidget {
  const _Review(this.day);
  final StudyDay day;
  @override
  Widget build(BuildContext context) {
    final reviewed = day.completed.contains(StudyTask.repair);
    final scanned = day.paper != null;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            children: [
              SectionHeading(
                scanned
                    ? Zh.newPaper
                    : reviewed
                    ? Zh.noReview
                    : Zh.review,
              ),
              Label(
                scanned
                    ? Zh.matched
                    : reviewed
                    ? Zh.done
                    : day.hasPlanEvidence
                    ? '1'
                    : Zh.example,
                color: scanned || reviewed ? mint : sun,
              ),
            ],
          ),
          gap16,
          if (!scanned || day.repair) ...[
            const Diagram(),
            gap16,
            const SectionHeading(Zh.angle, style: strong, level: 3),
            gap8,
            const Text(Zh.clue, style: caption),
          ] else
            StudyText(day.paper!.entries.first.prompt, maxLines: 4),
          gap16,
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () =>
                  context.push(scanned ? '/diagnosis' : '/lesson/repair'),
              child: Text(
                scanned
                    ? Zh.result
                    : reviewed
                    ? Zh.repeat
                    : Zh.continueRead,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
