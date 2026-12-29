import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/desk/desk.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/lesson/geometry.dart';
import 'package:duvi_client/features/lesson/lesson.dart';
import 'package:duvi_client/features/paper/capture.dart';
import 'package:duvi_client/features/paper/diagnosis.dart';
import 'package:duvi_client/features/paper/l10n/instant_paper_zh.dart';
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
import 'package:shared_preferences/shared_preferences.dart';

import 'support/plan_score.dart';

void main() {
  testWidgets('narrow safe area places plan support before the questions', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(860, 480);
    tester.view.padding = const FakeViewPadding(left: 40);
    addTearDown(tester.view.reset);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(studyProvider.notifier)
        .record(Paper(PaperSource.homework, examples()));
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Results()),
      ),
    );
    expect(
      tester.getTopLeft(find.text(PaperZh.plan)).dy,
      lessThan(tester.getTopLeft(find.text(PaperZh.question(1))).dy),
    );
    expect(
      tester.widget<Label>(find.widgetWithText(Label, PaperZh.tag)).color,
      sun,
    );
  });

  testWidgets('phone review aligns the mark label and highlights wrong marks', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: Capture(sample: true))),
    );
    final prompt = find.byType(TextFormField).first;
    expect(
      tester.getTopLeft(find.text(PaperZh.mark)).dx,
      tester.getTopLeft(prompt).dx,
    );
    final wrong = find.widgetWithText(ChoiceChip, PaperZh.marks.first);
    expect(tester.widget<ChoiceChip>(wrong).selectedColor, sun);
  });

  testWidgets('new phone plan offers diagnosis before any planned work', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    addTearDown(SharedPreferences.resetStatic);
    await tester.pumpWidget(const ProviderScope(child: DuviApp()));
    await tester.pumpAndSettle();

    final dailyTab = find.text(PlannerZh.horizonDaily);
    await tester.ensureVisible(dailyTab);
    await tester.pumpAndSettle();
    await tester.tap(dailyTab);
    await tester.pumpAndSettle();
    final restart = find.text(Zh.restart);
    await tester.ensureVisible(restart);
    await tester.pumpAndSettle();
    expect(restart.hitTestable(), findsOneWidget);
    expect(find.text(Zh.noHistory), findsWidgets);
    for (final task in Zh.tasks) {
      expect(find.text(task), findsNothing);
    }
  });

  testWidgets('growth history opens from planner and starts at question one', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const ProviderScope(child: DuviApp()));
    await tester.pumpAndSettle();

    final historyTile = find.text(PlannerZh.openHistory);
    await tester.scrollUntilVisible(
      historyTile,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(historyTile);
    await tester.pumpAndSettle();
    expect(find.text(Zh.history), findsOneWidget);
    expect(find.text(QuizZh.clear), findsNothing);
    await tester.tap(find.text(QuizZh.start));
    await tester.pumpAndSettle();
    expect(find.text(QuizZh.progress(1)), findsOneWidget);
    expect(find.text(QuizZh.start), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text(PlannerZh.openHistory), findsOneWidget);
  });

  for (final model in [false, true]) {
    testWidgets('phone lesson puts practice before actions (model: $model)', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(home: Lesson(StudyTask.repair, model: model)),
        ),
      );
      final finish = find.text(LessonZh.finish);
      await tester.scrollUntilVisible(
        finish,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      final finishY = tester.getTopLeft(finish).dy;
      expect(tester.getTopLeft(find.byType(Diagram)).dy, lessThan(finishY));
      expect(
        tester.getTopLeft(find.text(LessonZh.linked)).dy,
        lessThan(finishY),
      );
    });
  }

  test('ignore only untouched continuation pages, not partial answers', () {
    final first = examples().first;
    const next = Entry('', '', Mark.unknown, page: 2);
    const partial = Entry('B', '', Mark.unknown, page: 3);
    const marked = Entry('', '', Mark.wrong);
    final paper = Paper(PaperSource.homework, [first, next, partial, marked]);
    expect(paper.indexed.map((row) => row.$1 + 1), [1, 3, 4]);
    expect(paper.entries, [first, partial, marked]);
    expect(Paper(PaperSource.homework, [next]).entries, isEmpty);
  });
  test('a perfect first retest does not introduce new remediation', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container.read(studyProvider.notifier).grade(planScore(20, 20));
    expect(container.read(studyProvider).repair, isFalse);
  });
  test('clearing a paper keeps unrelated progress', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final actions = container.read(studyProvider.notifier);
    actions.record(Paper(PaperSource.homework, examples()));
    actions.adjust(30);
    actions.confirm(Chapter.sets);
    actions.grade(planScore(16, 20));
    actions.report('recheck this step');
    actions.reset();
    final day = container.read(studyProvider);
    expect(day.paper, isNull);
    expect(day.reports, isEmpty);
    expect(day.budget, 30);
    expect(day.chapter, Chapter.sets);
    expect(day.percent, 80);
    expect(day.completed, contains(StudyTask.practice));
  });
  test(
    'infeasible and repeated rankings fall back without exceeding the budget',
    () {
      for (var n = 0; n <= 90; n++) {
        final fallback = schedule(budget: n, needsRepair: true, completed: {});
        for (final ranking in [
          [StudyTask.practice],
          [StudyTask.practice, StudyTask.practice],
        ]) {
          final plan = schedule(
            budget: n,
            needsRepair: true,
            completed: {},
            ranking: ranking,
          );
          expect(plan, fallback);
          expect(total(plan), lessThanOrEqualTo(n));
          final tasks = plan.map((a) => a.task).toList();
          if (tasks.contains(StudyTask.practice)) {
            expect(tasks.first, StudyTask.repair);
          }
        }
      }
    },
  );
  test('teacher marks prevail and edits replace the original evidence', () {
    final first = examples().first;
    expect(diagnose(first), Finding.midpoint);
    expect(
      diagnose(Entry(first.prompt, first.step, Mark.correct)),
      Finding.teacherCorrect,
    );
    expect(
      diagnose(Entry(first.prompt, '3:5', Mark.unknown)),
      Finding.normalized,
    );
    expect(
      diagnose(Entry('Another question', first.step, Mark.wrong)),
      Finding.manual,
    );
  });
  test('remediation, assessment result and plan diff share one day', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final actions = container.read(studyProvider.notifier);
    final before = container.read(studyProvider).plan;
    actions.record(Paper(PaperSource.homework, examples()));
    final day = container.read(studyProvider);
    expect(day.previous, before);
    expect(day.plan.first.task, StudyTask.repair);
    actions.grade(planScore(8, 10));
    final adjusted = container.read(studyProvider);
    expect(adjusted.previous, day.plan);
    expect(total(adjusted.plan), lessThan(total(day.plan)));
    actions.confirm(Chapter.exponents);
    expect(container.read(studyProvider).chapter?.next, Chapter.trigonometry);
  });
  for (final width in [320, 390, 839, 840, 1024]) {
    testWidgets('Desk at $width supports enlarged text', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width.toDouble(), 850);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      for (final scale in [1.0, 2.0]) {
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: studioTheme(),
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width.toDouble(), 850),
                  textScaler: TextScaler.linear(scale),
                ),
                child: const Desk(),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.widgetWithText(FilledButton, Zh.capture), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });
  }
  testWidgets('scrolled phone review opens a readable diagnosis', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: Capture(sample: true))),
    );
    await tester.pumpAndSettle();
    final review = find.ancestor(
      of: find.text(PaperZh.sampleStep),
      matching: find.byType(ListView),
    );
    await tester.drag(review, const Offset(0, -300));
    await tester.pumpAndSettle();
    final scrollable = find.descendant(
      of: review,
      matching: find.byType(Scrollable),
    );
    expect(
      tester.state<ScrollableState>(scrollable.first).position.pixels,
      greaterThan(0),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(ErrorWidget), findsNothing);
  });

  testWidgets(
    'sample transcription leads to the quoted error, lesson and plan',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1000);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(const ProviderScope(child: DuviApp()));
      await tester.pumpAndSettle();
      await tester.tap(find.text(Zh.navCapture).first);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(InstantPaperZh.advancedToolsTitle),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text(InstantPaperZh.advancedToolsTitle));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(PaperZh.sample));
      await tester.tap(find.text(PaperZh.sample));
      await tester.pumpAndSettle();
      expect(find.text(PaperZh.sampleStep), findsOneWidget);
      for (final field in tester.widgetList<TextField>(
        find.byType(TextField),
      )) {
        expect(field.autofillHints, isNull);
      }
      await tester.tap(find.text(PaperZh.confirm).last);
      await tester.pumpAndSettle();
      expect(find.textContaining(PaperZh.sampleStep), findsOneWidget);
      expect(find.text(PaperZh.samplePrompt), findsNothing);
      final question = find.text(
        '在 △ABC 中，AB=3，AC=5，BC=6，AD 平分 ∠BAC，D 在 BC 上。求 BD:DC。',
      );
      expect(tester.widget<Text>(question).style, body);
      expect(find.text(PaperZh.formulaError), findsNothing);
      await tester.tap(find.text(LessonZh.explain));
      await tester.pumpAndSettle();
      expect(find.text(LessonZh.titles.first), findsOneWidget);
      await tester.tap(find.text(LessonZh.model));
      await tester.pumpAndSettle();
      expect(find.text(LessonZh.exception), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.textContaining('D01-'), findsNothing);
      expect(find.text(PaperZh.plan), findsOneWidget);
      await tester.tap(find.text(PaperZh.plan));
      await tester.pumpAndSettle();
      expect(find.text(Zh.tasks[1]), findsOneWidget);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text(Zh.navPlan));
      await tester.pumpAndSettle();
    },
  );
}
