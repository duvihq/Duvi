import 'package:duvi_client/app.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/quiz/l10n/quiz_zh.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/quiz/quiz_question_source.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'quiz_recall_test.dart' show scoredQuiz;

const _history = LocalQuizHistoryStore();

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
}

Future<ProviderContainer> _openHistory(
  WidgetTester tester,
  QuizHistoryStore history,
) async {
  final container = ProviderContainer(
    overrides: [quizHistoryProvider.overrideWithValue(history)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const DuviApp()),
  );
  await tester.pumpAndSettle();
  GoRouter.of(tester.element(find.byType(Scaffold).first)).go('/');
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    find.text(PlannerZh.openHistory),
    480,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await _tap(tester, PlannerZh.openHistory);
  return container;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  testWidgets(
    'review a correction from home without changing formal evidence',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 740);
      addTearDown(tester.view.reset);
      await _history.append(
        scoredQuiz(0, DateTime(2026, 12, 31, 9), {'ratio'}),
      );
      await _history.append(scoredQuiz(1, DateTime(2026, 12, 31, 10), {}));
      final preferences = await SharedPreferences.getInstance();
      final scores = preferences.getString(LocalQuizHistoryStore.storageKey);
      final container = await _openHistory(tester, _history);
      final day = container.read(studyProvider);
      final xp = container.read(plannerProvider).rewards.xp;
      expect(find.text('待隔日复测 · 1 步'), findsOneWidget);
      expect(find.textContaining('2027.01.01'), findsOneWidget);
      expect(find.text(QuizZh.drill), findsNothing);
      await _tap(tester, '回顾 2 道变式题');
      expect(find.text('隔日回顾'), findsOneWidget);
      expect(find.textContaining('未得分'), findsNothing);
      await tester.enterText(find.byType(TextFormField), '12');
      await _back(tester);
      expect(find.text('待隔日复测 · 1 步'), findsOneWidget);
      await _tap(tester, '回顾 2 道变式题');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      for (final answer in ['10', '27']) {
        await tester.enterText(find.byType(TextFormField), answer);
        await tester.pump();
        await _tap(tester, QuizZh.submit);
        if (answer == '10') await _tap(tester, QuizZh.next);
      }
      expect(
        find.text(QuizZh.drillResult(QuizZh.bisector, 2, 2)),
        findsOneWidget,
      );
      expect(preferences.getString(LocalQuizHistoryStore.storageKey), scores);
      expect(container.read(plannerProvider).rewards.xp, xp);
      expect(container.read(studyProvider), same(day));
      await _tap(tester, QuizZh.drillRetest);
      final question = const DemoQuizQuestionSource().questions(2).first;
      expect(find.text(question.prompt), findsOneWidget);
      await _back(tester);
      expect(find.text('待隔日复测 · 1 步'), findsOneWidget);
      expect(preferences.getString(LocalQuizHistoryStore.storageKey), scores);
      await _tap(tester, QuizZh.clear);
      await _tap(tester, QuizZh.clear);
      expect(find.text(QuizZh.emptyTitle), findsOneWidget);
      expect(find.text('待隔日复测 · 1 步'), findsNothing);
      expect(await _history.read(), isEmpty);
      await _back(tester);
    },
  );

  testWidgets(
    'all nine steps fit a narrow history and stay available after reopening',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 720);
      addTearDown(tester.view.reset);
      final history = MemoryQuizHistoryStore();
      final questions = const DemoQuizQuestionSource().questions(0);
      await history.append(
        scoredQuiz(0, DateTime(2026, 3, 4), {
          for (final q in questions)
            for (final step in q.criteria) step.id,
        }),
      );
      await history.append(scoredQuiz(1, DateTime(2026, 3, 5), {}));
      await _openHistory(tester, history);
      expect(find.text('待隔日复测 · 9 步'), findsOneWidget);
      final last = '第 5 题 · ${questions.last.criteria.last.label}';
      expect(find.text(last), findsNothing);
      await _tap(tester, '查看另外 8 步');
      expect(find.text(last), findsOneWidget);
      await _tap(tester, '回顾 4 道变式题');
      expect(find.text(QuizZh.progress(1, total: 4)), findsOneWidget);
      await _back(tester);
      await _back(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      await history.append(scoredQuiz(2, DateTime(2026, 3, 6), {}));
      await _openHistory(tester, history);
      expect(find.text('隔日再次得分 · 9 步'), findsOneWidget);
      expect(find.text('回顾 4 道变式题'), findsNothing);
      expect(find.text(QuizZh.drillRetest), findsNothing);
      await _back(tester);
    },
  );

  testWidgets(
    'distinct days confirm one step while a new loss stays separate',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final history = MemoryQuizHistoryStore();
      final start = DateTime(2026, 10, 27);
      await history.append(scoredQuiz(0, start, {'ratio', 'parts'}));
      await history.append(
        scoredQuiz(1, DateTime(2026, 10, 27, 23, 59), {'parts'}),
      );
      await history.append(scoredQuiz(2, DateTime(2026, 10, 28), {'dot'}));
      await _openHistory(tester, history);
      expect(find.text('待隔日复测 · 1 步'), findsOneWidget);
      expect(find.text('隔日再次得分 · 1 步'), findsOneWidget);
      expect(find.text(QuizZh.drillStart(2)), findsOneWidget);
      expect(find.textContaining('第 1 题 · 选择正确的比例'), findsOneWidget);
      await _tap(tester, QuizZh.drillRetest);
      expect(find.text(QuizZh.progress(1)), findsOneWidget);
      await _back(tester);
      expect(await history.read(), hasLength(3));
      await _tap(tester, '回顾 2 道变式题');
      expect(find.textContaining('第 2 题'), findsOneWidget);
      expect(find.textContaining('未得分'), findsNothing);
      await _back(tester);
      await _back(tester);
    },
  );
}
