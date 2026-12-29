import 'dart:async';

import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/planner/l10n/daily_entry_zh.dart';
import 'package:duvi_client/features/quiz/l10n/quiz_zh.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/quiz/quiz_models.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/l10n/lesson_zh.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'features/quiz/quiz_screen_test.dart' show activate, completeQuiz;
import 'support/plan_score.dart';

class _DelayedHistory extends MemoryQuizHistoryStore {
  final gate = Completer<void>();

  @override
  Future<List<ScoreRecord>> read() async {
    await gate.future;
    return super.read();
  }
}

Future<ProviderContainer> _launch(
  WidgetTester tester,
  QuizHistoryStore store,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 640);
  addTearDown(tester.view.reset);
  final scope = ProviderContainer(
    overrides: [
      quizHistoryProvider.overrideWithValue(store),
      studyClockProvider.overrideWithValue(() => DateTime(2026, 12, 1, 9)),
    ],
  );
  addTearDown(scope.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: scope, child: const DuviApp()),
  );
  await tester.pumpAndSettle();
  return scope;
}

Future<void> _tapVisible(WidgetTester tester, String label) async {
  final target = find.text(label).hitTestable();
  expect(target, findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _finishLesson(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.text(LessonZh.finish),
    350,
    scrollable: find.byType(Scrollable).first,
  );
  await activate(tester, LessonZh.finish);
}

void main() {
  testWidgets('first retest keeps the intro and returns to the next lesson', (
    tester,
  ) async {
    final store = MemoryQuizHistoryStore();
    final scope = await _launch(tester, store);
    StudyDay day() => scope.read(studyProvider);
    expect(find.text(DailyEntryZh.firstQuiz), findsOneWidget);
    await _tapVisible(tester, DailyEntryZh.retest);
    expect(find.text(QuizZh.start), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(day().spent, 0);
    expect(await store.read(), isEmpty);
    await _tapVisible(tester, DailyEntryZh.retest);
    await completeQuiz(tester, missed: {'ratio'});
    await activate(tester, QuizZh.desk);
    expect(day().plan.first.task, StudyTask.repair);
    expect(day().spent, 15);
    expect(find.text(DailyEntryZh.next(Zh.tasks[1])), findsOneWidget);
    await _tapVisible(tester, DailyEntryZh.lesson);
    expect(find.text(LessonZh.titles.first), findsOneWidget);
    await _finishLesson(tester);
    expect(day().spent, 27);
    expect(day().plan.first.task, StudyTask.review);
    expect(find.text(DailyEntryZh.next(Zh.tasks.first)), findsOneWidget);
    expect(find.textContaining(Zh.duration(6)), findsOneWidget);
  });

  testWidgets('waiting for saved scores never suggests a fresh quiz', (
    tester,
  ) async {
    final store = _DelayedHistory();
    await store.append(planScore(1, 5));
    final scope = await _launch(tester, store);
    expect(find.text(DailyEntryZh.loading), findsOneWidget);
    expect(find.text(DailyEntryZh.retest), findsNothing);
    expect(find.text(DailyEntryZh.lesson), findsNothing);
    store.gate.complete();
    await tester.pumpAndSettle();
    final day = scope.read(studyProvider);
    expect(day.spent, 0);
    expect(find.textContaining(Zh.reason(day.plan.first, day)), findsOneWidget);
    await _tapVisible(tester, DailyEntryZh.lesson);
    await _finishLesson(tester);
    expect(find.text(DailyEntryZh.next(Zh.tasks[2])), findsOneWidget);
    await _tapVisible(tester, DailyEntryZh.retest);
    expect(find.text(QuizZh.start), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(scope.read(studyProvider).spent, 12);
  });

  testWidgets('unreadable history keeps the quiz recovery screen', (
    tester,
  ) async {
    final store = _DelayedHistory();
    final scope = await _launch(tester, store);
    store.gate.completeError(const FormatException('Unreadable history'));
    await tester.pumpAndSettle();
    await _tapVisible(tester, DailyEntryZh.retest);
    expect(find.text(QuizZh.retry), findsOneWidget);
    expect(find.text(QuizZh.start), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(scope.read(studyProvider).spent, 0);
  });

  testWidgets(
    'time limit links to the plan and reopens work after adjustment',
    (tester) async {
      final scope = await _launch(tester, MemoryQuizHistoryStore());
      final actions = scope.read(studyProvider.notifier);
      actions.adjust(15);
      actions.grade(planScore(5, 5));
      await tester.pumpAndSettle();
      expect(find.text(DailyEntryZh.later), findsOneWidget);
      expect(find.text(DailyEntryZh.lesson), findsNothing);
      expect(find.text(DailyEntryZh.retest), findsNothing);
      await _tapVisible(tester, DailyEntryZh.plan);
      await activate(tester, Zh.duration(45));
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await _tapVisible(tester, DailyEntryZh.lesson);
      expect(find.text(LessonZh.vector), findsOneWidget);
      await _finishLesson(tester);
      await _tapVisible(tester, DailyEntryZh.lesson);
      await _finishLesson(tester);
      expect(find.text(Zh.empty), findsOneWidget);
      expect(find.text(DailyEntryZh.lesson), findsNothing);
      expect(find.text(DailyEntryZh.plan).hitTestable(), findsOneWidget);
    },
  );
}
