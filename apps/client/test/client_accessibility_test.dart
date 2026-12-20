import 'dart:ui' show SemanticsRole, Tristate;

import 'package:duvi_client/features/desk/desk.dart';
import 'package:duvi_client/features/desk/plan.dart';
import 'package:duvi_client/features/paper/capture.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/l10n/lesson_zh.dart';
import 'package:duvi_client/l10n/paper_zh.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<void> mount(WidgetTester tester, Widget screen) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1200, 1000);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: studioTheme(), home: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Desk headings, diagram and desktop tabs remain separate', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await mount(tester, const Desk());
    for (final (label, level) in [
      (Zh.headline, 1),
      (Zh.review, 2),
      (Zh.angle, 3),
      (Zh.school, 2),
    ]) {
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(label))
            .getSemanticsData()
            .headingLevel,
        level,
      );
    }
    expect(
      tester.getSemantics(find.bySemanticsLabel(LessonZh.diagram)),
      matchesSemantics(label: LessonZh.diagram, isImage: true),
    );
    final current = tester.getSemantics(find.bySemanticsLabel(Zh.navPlan));
    expect(current.getSemanticsData().role, SemanticsRole.tab);
    expect(current, isSemantics(isSelected: true, isFocusable: true));
    expect(
      tester.getSemantics(find.bySemanticsLabel(Zh.navVideos)),
      isSemantics(isSelected: false, isFocusable: true),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(current, isSemantics(isFocused: true));
    final firstTab = tester.widget<TextButton>(
      find.widgetWithText(TextButton, Zh.navPlan),
    );
    expect(firstTab.style!.side!.resolve({WidgetState.focused}), focusSide);
    final cta = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, Zh.capture),
    );
    expect(
      Theme.of(tester.element(find.byWidget(cta)))
          .filledButtonTheme
          .style!
          .side!
          .resolve({WidgetState.focused}),
      focusSide,
    );
    semantics.dispose();
  });

  testWidgets(
    'Paper review confirm precedes accordions and exposes the diagram',
    (tester) async {
      final semantics = tester.ensureSemantics();
      await mount(tester, const Capture(sample: true));
      expect(find.bySemanticsLabel(LessonZh.diagram), findsOneWidget);
      expect(find.bySemanticsLabel(PaperZh.sampleNote), findsOneWidget);
      final first = find.bySemanticsLabel(RegExp('^${PaperZh.question(1)}'));
      expect(
        tester.getSemantics(first.first),
        isSemantics(hasExpandedState: true, isExpanded: true),
      );
      final confirm = find.bySemanticsLabel(PaperZh.confirm);
      for (var i = 0; i < 5; i++) {
        if (tester
                .getSemantics(confirm)
                .getSemanticsData()
                .flagsCollection
                .isFocused ==
            Tristate.isTrue) {
          break;
        }
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(tester.getSemantics(confirm), isSemantics(isFocused: true));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(tester.getSemantics(first.first), isSemantics(isFocused: true));
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(first.first),
        isSemantics(hasExpandedState: true, isExpanded: false),
      );
      semantics.dispose();
    },
  );

  testWidgets('Desktop paper rejection is a live error next to confirm', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await mount(tester, const Capture(sample: true));
    final edit = find.widgetWithText(TextButton, PaperZh.edit).first;
    await tester.ensureVisible(edit);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, '');
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, PaperZh.confirm);
    await tester.ensureVisible(confirm);
    await tester.pumpAndSettle();
    expect(confirm.hitTestable(), findsOneWidget);
    await tester.tap(confirm);
    await tester.pumpAndSettle();

    final message = '${PaperZh.question(1)} · ${PaperZh.invalid}';
    final error = find.text(message);
    final panel = find.ancestor(of: confirm, matching: find.byType(Panel));
    expect(error, findsOneWidget);
    expect(find.descendant(of: panel, matching: error), findsOneWidget);
    expect(error.hitTestable(), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel(message)),
      isSemantics(isLiveRegion: true),
    );
    final firstAnnouncement = tester.getSemantics(
      find.bySemanticsLabel(message),
    );

    await tester.tap(confirm);
    await tester.pumpAndSettle();

    expect(error.hitTestable(), findsOneWidget);
    final repeatedAnnouncement = tester.getSemantics(
      find.bySemanticsLabel(message),
    );
    expect(repeatedAnnouncement, isSemantics(isLiveRegion: true));
    expect(repeatedAnnouncement.id, isNot(firstAnnouncement.id));
    semantics.dispose();
  });

  testWidgets('Plan has H1, section headings and arrow-key budget radios', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await mount(tester, const PlanScreen());
    for (final (label, level) in [
      (Zh.plan, 1),
      (Zh.adjust, 2),
      (Zh.future, 2),
    ]) {
      expect(
        tester
            .getSemantics(find.bySemanticsLabel(label))
            .getSemanticsData()
            .headingLevel,
        level,
      );
    }
    final group = tester.getSemantics(find.byType(RadioGroup<int>));
    expect(group.getSemanticsData().role, SemanticsRole.radioGroup);
    final initial = find.bySemanticsLabel(Zh.duration(45));
    final next = find.bySemanticsLabel(Zh.duration(60));
    expect(
      tester.getSemantics(initial),
      isSemantics(isInMutuallyExclusiveGroup: true, isChecked: true),
    );
    expect(
      tester.getSemantics(next),
      isSemantics(isInMutuallyExclusiveGroup: true, isChecked: false),
    );
    final chip = find.ancestor(
      of: find.text(Zh.duration(60)),
      matching: find.byType(RawRadio<int>),
    );
    expect(tester.getSize(chip).height, greaterThanOrEqualTo(48));
    final decoration =
        tester
                .widget<Container>(
                  find
                      .descendant(of: chip, matching: find.byType(Container))
                      .first,
                )
                .decoration!
            as ShapeDecoration;
    final border = (decoration.shape as OutlinedBorder).side.color;
    expect(_contrast(border, Colors.white), greaterThanOrEqualTo(3));
    Focus.of(tester.element(find.text(Zh.duration(45)))).requestFocus();
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(next), isSemantics(isChecked: true));
    expect(tester.getSemantics(initial), isSemantics(isChecked: false));
    semantics.dispose();
  });

  test('keyboard focus outline contrasts with nav and every banner stop', () {
    for (final background in [
      Colors.white,
      paper,
      const Color(0xffdefaf2),
      const Color(0xffc7f5ec),
      const Color(0xffcee9ff),
    ]) {
      expect(_contrast(focusSide.color, background), greaterThanOrEqualTo(3));
    }
  });
}

double _contrast(Color darker, Color lighter) =>
    (lighter.computeLuminance() + .05) / (darker.computeLuminance() + .05);
