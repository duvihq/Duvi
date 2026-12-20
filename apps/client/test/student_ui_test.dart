import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/desk/plan.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/lesson/geometry.dart';
import 'package:duvi_client/features/lesson/lesson.dart';
import 'package:duvi_client/features/lesson/solids.dart';
import 'package:duvi_client/features/paper/capture.dart';
import 'package:duvi_client/features/paper/diagnosis.dart';
import 'package:duvi_client/features/paper/results.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/quiz/l10n/quiz_zh.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/l10n/lesson_zh.dart';
import 'package:duvi_client/l10n/paper_zh.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late ProviderContainer container;
  StudyDay day() => container.read(studyProvider);
  setUp(() {
    container = ProviderContainer();
    addTearDown(container.dispose);
  });
  Future<void> mount(
    WidgetTester t,
    Widget? screen, {
    Size size = const Size(820, 1180),
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = size;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: screen == null
            ? const DuviApp()
            : MaterialApp(theme: studioTheme(), home: screen),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder finder) async {
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }

  for (final size in [const Size(1272, 837), const Size(820, 1180)]) {
    testWidgets(
      'chapter browsing at $size is stable and only confirmation updates the plan',
      (t) async {
        await mount(t, const School(), size: size);
        final chips = find.byType(ChoiceChip);
        List<Rect> positions() => [
          for (var i = 0; i < 10; i++) t.getRect(chips.at(i)),
        ];
        final before = positions();
        expect(before.last.top - before.first.bottom, greaterThan(0));
        await t.tap(chips.last);
        await t.pumpAndSettle();
        expect(positions(), before);
        expect(day().chapter, isNull);
        expect(find.text(LessonZh.finishBook), findsOneWidget);
        await tap(t, find.text(LessonZh.chapter));
        expect(day().chapter, Chapter.probability);
        expect(day().plan.last.lesson, Chapter.probability);
        expect(find.text(LessonZh.confirmed), findsOneWidget);
      },
    );
  }
  testWidgets('school preview uses the corresponding diagram and exercise', (
    t,
  ) async {
    container.read(studyProvider.notifier).confirm(Chapter.complex);
    await mount(
      t,
      const Lesson(StudyTask.preview),
      size: const Size(1272, 837),
    );
    expect(find.byType(Diagram), findsNothing);
    expect(find.byType(Solids), findsOneWidget);
    expect(
      find.text(LessonZh.selfCheck[Chapter.solids.index].$1),
      findsOneWidget,
    );
    expect(find.text(LessonZh.examples.first), findsNothing);
    expect(find.text(Zh.skip), findsOneWidget);
  });
  testWidgets(
    'tablet daily plan keeps navigation and time controls and allows undo',
    (t) async {
      container
          .read(studyProvider.notifier)
          .record(Paper(PaperSource.exam, examples()));
      await mount(t, null);
      expect(find.byType(Changes), findsNothing);
      await tap(t, find.text(PlannerZh.horizonDaily));
      expect(
        t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      final budget = find.widgetWithText(RawRadio<int>, Zh.duration(15));
      await t.ensureVisible(budget);
      await t.pumpAndSettle();
      expect(budget.hitTestable(), findsOneWidget);
      await t.tap(budget);
      await t.pumpAndSettle();
      expect(day().plan.single.task, StudyTask.repair);
      expect(
        find.textContaining(Zh.deferred(QuizZh.quiz, 1, Zh.budgetLimit)),
        findsOneWidget,
      );
      await tap(t, find.text(Zh.skip));
      expect(day().completed, isEmpty);
      expect(day().skipped, {StudyTask.repair});
      await tap(t, find.text(Zh.restore));
      expect(day().plan.single.task, StudyTask.repair);
      await tap(t, find.text(PlannerZh.horizonSeries));
      expect(find.byType(Changes), findsNothing);
    },
  );
  testWidgets('tablet diagnosis action precedes the questions and diagram', (
    t,
  ) async {
    container
        .read(studyProvider.notifier)
        .record(Paper(PaperSource.exam, examples()));
    await mount(t, const Results());
    final action = find.text(PaperZh.plan);
    expect(action.hitTestable(), findsOneWidget);
    expect(
      t.getBottomLeft(action).dy,
      lessThan(t.getTopLeft(find.text(PaperZh.question(1))).dy),
    );
  });
  testWidgets('sample shows rendered text but still supports source editing', (
    t,
  ) async {
    await mount(t, const Capture(sample: true), size: const Size(1272, 837));
    expect(find.text(PaperZh.samplePrompt), findsNothing);
    expect(find.textContaining('△ABC'), findsOneWidget);
    await tap(t, find.text(PaperZh.edit).first);
    expect(find.text(PaperZh.samplePrompt), findsOneWidget);
    await t.enterText(find.byType(TextField).first, PaperZh.sampleVector);
    await tap(t, find.text(PaperZh.preview));
    expect(find.text(PaperZh.sampleVector), findsOneWidget);
  });
}
