import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/quiz/l10n/quiz_zh.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/quiz/quiz_models.dart';
import 'package:duvi_client/features/quiz/quiz_question_source.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/l10n/lesson_zh.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'features/quiz/quiz_screen_test.dart' show activate, completeQuiz;
import 'support/plan_score.dart';

void main() {
  test('a repeated result cannot replay time or reopen work', () {
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final actions = scope.read(studyProvider.notifier);
    final score = planScore(8, 20);
    actions.grade(score);
    actions.complete(StudyTask.repair);
    final before = scope.read(studyProvider);
    actions.grade(score);
    expect(scope.read(studyProvider), same(before));
    expect(before.spent, 27);
    expect(before.completed, {StudyTask.repair, StudyTask.practice});
  });

  test('a weak vector result reopens only the relevant review', () {
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final actions = scope.read(studyProvider.notifier);
    actions.complete(StudyTask.review);
    actions.grade(
      planScore(
        16,
        20,
        nodes: const {
          DemoQuizQuestionSource.bisectorNode: NodeScore(8, 8),
          DemoQuizQuestionSource.vectorNode: NodeScore(8, 12),
        },
      ),
    );
    final day = scope.read(studyProvider);
    expect(day.completed, {StudyTask.practice});
    expect(day.spent, 25);
    expect(day.plan.first.task, StudyTask.review);
    expect(day.plan.first.minutes, 10);
    expect(day.repair, isFalse);
  });

  test('bad totals or node scores do not mutate the plan', () {
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final actions = scope.read(studyProvider.notifier);
    final before = scope.read(studyProvider);
    actions.grade(planScore(21, 20));
    actions.grade(
      planScore(
        16,
        20,
        nodes: const {DemoQuizQuestionSource.bisectorNode: NodeScore(1, 0)},
      ),
    );
    actions.grade(
      planScore(
        16,
        20,
        nodes: const {DemoQuizQuestionSource.bisectorNode: NodeScore(1, 8)},
      ),
    );
    expect(scope.read(studyProvider), same(before));
  });

  test('the threshold applies to each node, including future days', () {
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final actions = scope.read(studyProvider.notifier);
    actions.adjust(15);
    actions.grade(
      planScore(
        16,
        20,
        nodes: const {
          DemoQuizQuestionSource.bisectorNode: NodeScore(8, 10),
          DemoQuizQuestionSource.vectorNode: NodeScore(8, 10),
        },
      ),
    );
    final day = scope.read(studyProvider);
    expect(day.plan, isEmpty);
    expect(day.repair, isFalse);
    expect(day.week[1].first.task, StudyTask.review);
    expect(day.week[1].first.minutes, 6);
  });

  test('a missing vector score never shortens vector review', () {
    final scope = ProviderContainer();
    addTearDown(scope.dispose);
    final actions = scope.read(studyProvider.notifier);
    actions.grade(planScore(20, 20));
    expect(scope.read(studyProvider).cost(StudyTask.review), 10);
  });

  for (final (missed, score, repair, review, vectorPercent) in [
    ({'ratio'}, 80, true, 6, 100),
    ({'difference', 'dot', 'perpendicular'}, 60, false, 10, 33),
    ({'difference'}, 80, false, 10, 66),
  ]) {
    testWidgets('plan reflects missed steps $missed before and after restart', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1150, 1000);
      addTearDown(tester.view.reset);
      final history = MemoryQuizHistoryStore();
      ProviderContainer start() {
        final scope = ProviderContainer(
          overrides: [quizHistoryProvider.overrideWithValue(history)],
        );
        addTearDown(scope.dispose);
        return scope;
      }

      final session = start();
      await tester.pumpWidget(
        UncontrolledProviderScope(container: session, child: const DuviApp()),
      );
      await tester.pumpAndSettle();
      await activate(tester, PlannerZh.openQuiz);
      await completeQuiz(tester, missed: missed);
      await activate(tester, QuizZh.plan);
      final current = session.read(studyProvider);
      final repairRows = find.text(Zh.tasks[1]).evaluate().length;
      expect(find.textContaining('本项得分率 $vectorPercent%'), findsOneWidget);
      if (repair) {
        expect(find.textContaining('本项得分率 50%，完整复习'), findsOneWidget);
        await activate(tester, Zh.tasks[1]);
        expect(find.text(LessonZh.titles[0]), findsOneWidget);
        await activate(tester, LessonZh.level[2]);
        expect(find.text(LessonZh.titles[2]), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await activate(tester, QuizZh.desk);

      expect(current.spent, StudyTask.practice.minutes);
      expect(current.completed, {StudyTask.practice});
      expect((await history.read()).length, 1);
      final reopened = start();
      await reopened.read(studyProvider.notifier).settled;
      final restored = reopened.read(studyProvider);
      expect(restored.spent, 0);
      expect(restored.completed, isEmpty);
      for (final day in [current, restored]) {
        expect(day.percent, score);
        expect(day.repair, repair);
        expect(day.cost(StudyTask.repair), repair ? 12 : 0);
        expect(day.cost(StudyTask.review), review);
        expect(total(day.plan) + day.spent, lessThanOrEqualTo(day.budget));
      }
      expect(repairRows, repair ? 1 : 0);
    });
  }
}
