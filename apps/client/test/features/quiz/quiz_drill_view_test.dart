import 'package:duvi_client/app.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/quiz/l10n/quiz_zh.dart';
import 'package:duvi_client/features/quiz/quiz_drill.dart';
import 'package:duvi_client/features/quiz/quiz_history_screen.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/quiz/quiz_models.dart';
import 'package:duvi_client/features/quiz/quiz_question_source.dart';
import 'package:duvi_client/features/video/video_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'quiz_drill_test.dart' show missedQuiz;
import 'quiz_history_store_test.dart' show record;

class _FailingReadStore extends MemoryQuizHistoryStore {
  bool unreadable = false;

  @override
  Future<List<ScoreRecord>> read() async {
    if (unreadable) throw const FormatException('Invalid history');
    return super.read();
  }
}

Future<void> _tap(WidgetTester tester, String text) async {
  final finder = find.text(text).last;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.tap(find.byType(BackButton));
  await tester.pumpAndSettle();
}

Future<ProviderContainer> _home(
  WidgetTester tester,
  QuizHistoryStore history,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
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
    300,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  return container;
}

Future<void> _answerDrill(
  WidgetTester tester,
  List<DrillItem> items, {
  Set<int> missed = const {},
}) async {
  for (final (i, item) in items.indexed) {
    expect(
      find.text(QuizZh.progress(i + 1, total: items.length)),
      findsOneWidget,
    );
    expect(find.text(item.question.prompt), findsOneWidget);
    final criterion = item.question.criteria.single;
    expect(find.text(criterion.explanation), findsNothing);
    final field = find.byType(TextFormField);
    await tester.ensureVisible(field);
    await tester.enterText(
      field,
      missed.contains(i) ? '100' : '${criterion.expected}',
    );
    await tester.pump();
    await _tap(tester, QuizZh.submit);
    expect(find.text(criterion.explanation), findsOneWidget);
    expect(find.text(QuizZh.drillHint), findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField)).readOnly, isTrue);
    if (i + 1 < items.length) await _tap(tester, QuizZh.next);
  }
  expect(find.text(QuizZh.drillDone), findsOneWidget);
  expect(find.text(QuizZh.next), findsNothing);
  expect(find.text(QuizZh.results), findsNothing);
}

Future<void> _retest(
  WidgetTester tester,
  int sequence, {
  Set<String> missed = const {},
}) async {
  final questions = const DemoQuizQuestionSource().questions(sequence);
  for (final (index, question) in questions.indexed) {
    expect(find.text(question.prompt), findsOneWidget);
    var field = 0;
    for (final criterion in question.criteria) {
      final miss = missed.contains(criterion.id);
      if (criterion.choices.isNotEmpty) {
        final selected =
            (criterion.expected.toInt() + (miss ? 1 : 0)) %
            criterion.choices.length;
        await _tap(tester, criterion.choices[selected]);
      } else {
        final input = find.byType(TextFormField).at(field++);
        await tester.ensureVisible(input);
        await tester.enterText(input, miss ? '100' : '${criterion.expected}');
        await tester.pump();
      }
    }
    await _tap(tester, QuizZh.submit);
    await _tap(tester, index == 4 ? QuizZh.results : QuizZh.next);
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  testWidgets(
    'a restored score leads to targeted practice, lessons and a fresh retest',
    (tester) async {
      const history = LocalQuizHistoryStore();
      final source = missedQuiz({'ratio', 'dot'});
      await history.append(source);
      final preferences = await SharedPreferences.getInstance();
      final stored = preferences.getString(LocalQuizHistoryStore.storageKey);
      final container = await _home(tester, history);
      final day = container.read(studyProvider);
      final xp = container.read(plannerProvider).rewards.xp;
      await _tap(tester, PlannerZh.openHistory);
      final items = quizDrillSets(source)!.single;
      await _tap(tester, QuizZh.drillStart(4));
      await _answerDrill(tester, items, missed: {0});
      expect(
        find.text(QuizZh.drillResult(QuizZh.bisector, 1, 2)),
        findsOneWidget,
      );
      expect(
        find.text(QuizZh.drillResult(QuizZh.vectors, 2, 2)),
        findsOneWidget,
      );

      for (final (node, id) in [
        (QuizZh.bisector, 'bisector'),
        (QuizZh.vectors, 'vectors'),
      ]) {
        await _tap(tester, QuizZh.drillLesson(node));
        expect(container.read(videoStudioProvider).activeLessonId, id);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text(QuizZh.drillDone), findsOneWidget);
      }
      expect(container.read(studyProvider), same(day));
      expect(container.read(plannerProvider).rewards.xp, xp);
      expect(preferences.getString(LocalQuizHistoryStore.storageKey), stored);
      await _tap(tester, QuizZh.drillRetest);
      expect(find.text(QuizZh.progress(1)), findsOneWidget);
      expect(await history.read(), hasLength(1));
      await _retest(tester, 1);
      expect(find.text(QuizZh.saved), findsOneWidget);
      expect(container.read(studyProvider).percent, 100);
      expect((await history.read()).map((r) => r.sequence), [1, 0]);
      await _back(tester);
      expect(find.text(QuizZh.drillStart(4)), findsNothing);
      expect(find.text(QuizZh.points(20, 20)), findsOneWidget);
      await _back(tester);
    },
  );

  testWidgets(
    'from a fresh result, leaving a drill loses only practice input',
    (tester) async {
      final history = MemoryQuizHistoryStore();
      final container = await _home(tester, history);
      await _tap(tester, PlannerZh.openQuiz);
      await _tap(tester, QuizZh.start);
      await _retest(tester, 0, missed: {'norm'});
      final original = (await history.read()).single;
      final day = container.read(studyProvider);
      await _tap(tester, QuizZh.reflect);
      await tester.enterText(find.byType(TextField).first, 'Keep this draft');
      await _tap(tester, QuizZh.keepReflection);
      await _tap(tester, QuizZh.drillStart(2));
      await tester.enterText(find.byType(TextField), '31');
      await tester.pump();
      expect(tester.testTextInput.setClientArgs!['autofill'], isNull);
      await _back(tester);
      expect(find.text(QuizZh.reflectionKept), findsOneWidget);
      expect(container.read(studyProvider), same(day));
      await _tap(tester, QuizZh.drillStart(2));
      expect(find.text('31'), findsNothing);
      await _answerDrill(tester, quizDrillSets(original)!.single);
      expect(find.text(QuizZh.drillLesson(QuizZh.bisector)), findsNothing);
      expect((await history.read()).single, same(original));
      expect(container.read(studyProvider), same(day));
      await _tap(tester, QuizZh.drillRetest);
      expect(find.text(QuizZh.progress(1)), findsOneWidget);
      await _retest(tester, 1);
      expect(find.text(QuizZh.comparable), findsOneWidget);
      await _back(tester);
      expect(find.text(QuizZh.reflectionKept), findsOneWidget);
      expect(find.text(QuizZh.saved), findsOneWidget);
      expect(find.text(QuizZh.drillStart(2)), findsOneWidget);
      expect(find.text(QuizZh.comparable), findsNothing);
      expect((await history.read()).map((r) => r.sequence), [1, 0]);
      await _back(tester);
    },
  );

  testWidgets(
    'latest supported evidence only, never older or cleared records',
    (tester) async {
      final history = MemoryQuizHistoryStore();
      await history.append(missedQuiz({'length'}));
      await history.append(record(1));
      await _home(tester, history);
      await _tap(tester, PlannerZh.openHistory);
      expect(find.text(QuizZh.drillUnknown), findsOneWidget);
      expect(find.text(QuizZh.drillStart(2)), findsNothing);
      await _back(tester);
      await history.append(missedQuiz({}, sequence: 2));
      await _tap(tester, PlannerZh.openHistory);
      expect(find.text(QuizZh.drill), findsNothing);
      await _back(tester);
      await history.append(missedQuiz({'x'}, sequence: 3));
      await _tap(tester, PlannerZh.openHistory);
      expect(find.text(QuizZh.drillStart(2)), findsOneWidget);
      await _tap(tester, QuizZh.clear);
      await _tap(tester, QuizZh.clear);
      expect(find.text(QuizZh.drill), findsNothing);
      expect(find.text(QuizZh.emptyTitle), findsOneWidget);
      expect(await history.read(), isEmpty);
      await _back(tester);
    },
  );

  testWidgets(
    'optional sets finish every missed step without replaying a grade',
    (tester) async {
      final history = MemoryQuizHistoryStore();
      final source = missedQuiz({
        for (final q in const DemoQuizQuestionSource().questions(0))
          for (final step in q.criteria) step.id,
      });
      await history.append(source);
      final container = await _home(tester, history);
      final day = container.read(studyProvider);
      await _tap(tester, PlannerZh.openHistory);
      await _tap(tester, QuizZh.drillStart(4));
      final sets = quizDrillSets(source)!;
      expect(sets.map((s) => s.length), [4, 4, 2]);
      for (final (index, items) in sets.indexed) {
        if (index > 0) await _tap(tester, QuizZh.drillContinue);
        await _answerDrill(tester, items);
      }
      expect(find.text(QuizZh.drillContinue), findsNothing);
      expect(find.text(QuizZh.drillLesson(QuizZh.bisector)), findsNothing);
      expect((await history.read()).single, same(source));
      expect(container.read(studyProvider), same(day));
      await _back(tester);
      await _back(tester);
    },
  );

  testWidgets(
    'clearing history from results removes the saved status and practice',
    (tester) async {
      final history = _FailingReadStore();
      await history.append(missedQuiz({'ratio'}));
      await _home(tester, history);
      await _tap(tester, PlannerZh.openQuiz);
      await _tap(tester, QuizZh.start);
      await _retest(tester, 1, missed: {'dot'});
      expect(find.text(QuizZh.saved), findsOneWidget);
      expect(find.text(QuizZh.comparable), findsOneWidget);
      expect(find.text(QuizZh.drillStart(2)), findsOneWidget);

      await _tap(tester, QuizZh.history);
      final stored = await history.read();
      history.unreadable = true;
      await _back(tester);
      expect(find.text(QuizZh.unverified), findsOneWidget);
      expect(find.text(QuizZh.drillStart(2)), findsNothing);
      expect(find.text(QuizZh.comparable), findsNothing);
      expect(find.text(QuizZh.retrySave), findsNothing);
      history.unreadable = false;
      expect(await history.read(), stored);
      await _tap(tester, QuizZh.history);
      await _back(tester);
      expect(find.text(QuizZh.saved), findsOneWidget);
      expect(find.text(QuizZh.comparable), findsOneWidget);
      expect(find.text(QuizZh.drillStart(2)), findsOneWidget);

      await _tap(tester, QuizZh.history);
      await _tap(tester, QuizZh.clear);
      await _tap(tester, QuizZh.clear);
      expect(await history.read(), isEmpty);
      await _back(tester);
      expect(find.text(QuizZh.resultTitle), findsOneWidget);
      expect(find.text(QuizZh.removed), findsOneWidget);
      expect(find.text(QuizZh.comparable), findsNothing);
      expect(find.text(QuizZh.saved), findsNothing);
      expect(find.text(QuizZh.drillStart(2)), findsNothing);
      expect(find.text(QuizZh.retrySave), findsNothing);
      await _back(tester);
    },
  );

  testWidgets('duplicate activations do not stack screens or skip feedback', (
    tester,
  ) async {
    final history = MemoryQuizHistoryStore();
    final source = missedQuiz({'dot'});
    await history.append(source);
    await _home(tester, history);
    await _tap(tester, PlannerZh.openHistory);
    Future<void> activateTwice(String label) async {
      final control = find.widgetWithText(FilledButton, label);
      await tester.ensureVisible(control);
      await tester.pumpAndSettle();
      final activate = tester.widget<FilledButton>(control).onPressed!;
      await tester.tap(control);
      activate();
      await tester.pumpAndSettle();
    }

    await activateTwice(QuizZh.drillStart(2));
    final field = find.byType(TextFormField);
    await tester.enterText(field, '2');
    await tester.pump();
    tester.view.physicalSize = const Size(1024, 840);
    await tester.pumpAndSettle();
    expect(find.text('2'), findsOneWidget);
    await activateTwice(QuizZh.submit);
    final feedback = find.bySemanticsLabel('${QuizZh.feedback} · 1 / 1 分');
    expect(tester.getSemantics(feedback), isSemantics(isLiveRegion: true));
    await activateTwice(QuizZh.next);
    expect(find.text(QuizZh.progress(2, total: 2)), findsOneWidget);
    expect(find.text(QuizZh.drillDone), findsNothing);
    await tester.enterText(field, '13');
    await tester.pump();
    await activateTwice(QuizZh.submit);
    expect(find.text(QuizZh.drillResult(QuizZh.vectors, 2, 2)), findsOneWidget);
    await activateTwice(QuizZh.drillRetest);
    expect(find.text(QuizZh.progress(1)), findsOneWidget);
    await _back(tester);
    expect(find.text(QuizZh.drillStart(2)), findsOneWidget);
    expect((await history.read()).single, same(source));
    await _back(tester);
  });

  for (final width in [320.0, 839.0, 840.0, 1024.0]) {
    testWidgets(
      'hint, entry, validation and feedback with large RTL text, $width',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 920);
        addTearDown(tester.view.reset);
        final source = missedQuiz({'parts'});
        final history = MemoryQuizHistoryStore();
        await history.append(source);
        final router = GoRouter(
          routes: [
            GoRoute(
              path: '/',
              builder: (_, _) => QuizHistoryScreen(historyStore: history),
            ),
          ],
        );
        addTearDown(router.dispose);
        await tester.pumpWidget(
          MaterialApp.router(
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: child!,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final item = quizDrillSets(source)!.single.first;
        await _tap(tester, QuizZh.drillStart(2));
        expect(find.text(item.hint), findsNothing);
        await _tap(tester, QuizZh.drillHint);
        expect(find.text(item.hint), findsOneWidget);
        final field = find.byType(TextFormField);
        await tester.ensureVisible(field);
        await tester.enterText(field, 'NaN');
        await tester.pump();
        expect(find.text(QuizZh.invalidNumber), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(
                find.widgetWithText(FilledButton, QuizZh.submit),
              )
              .onPressed,
          isNull,
        );
        await tester.enterText(field, '7');
        await tester.pump();
        await _tap(tester, QuizZh.submit);
        expect(
          find.text(item.question.criteria.single.explanation),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(find.text(QuizZh.drillStart(2)), findsOneWidget);
        expect(find.byType(TextFormField), findsNothing);
      },
    );
  }
}
