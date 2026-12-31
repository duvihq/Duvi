import 'dart:async';

import 'package:duvi_client/app.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/quiz/l10n/quiz_zh.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/quiz/quiz_models.dart';
import 'package:duvi_client/features/quiz/quiz_question_source.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../quiz/quiz_recall_test.dart' show scoredQuiz;

Future<void> _tap(WidgetTester tester, String label) async {
  final target = find.text(label).last;
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<ProviderContainer> _launch(
  WidgetTester tester,
  QuizHistoryStore history, {
  String route = '/lesson/repair',
}) async {
  final container = ProviderContainer(
    overrides: [quizHistoryProvider.overrideWithValue(history)],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(container: container, child: const DuviApp()),
  );
  await tester.pumpAndSettle();
  GoRouter.of(tester.element(find.byType(Scaffold).first)).go(route);
  await tester.pumpAndSettle();
  return container;
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  testWidgets(
    'a daily lesson targets one chosen scoring step and preserves the original record',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final history = MemoryQuizHistoryStore();
      final first = scoredQuiz(0, DateTime(2026, 12, 14, 10), {
        'ratio',
        'length',
        'dot',
      });
      await history.append(first);
      final app = await _launch(tester, history);
      final day = app.read(studyProvider);
      final xp = app.read(plannerProvider).rewards.xp;
      expect(find.text('按本节评分点练习'), findsOneWidget);
      expect(find.text('练习 · 选择正确的比例'), findsOneWidget);
      expect(find.text('练习 · BD 的长度'), findsOneWidget);
      expect(find.textContaining('练习 · '), findsNWidgets(2));
      await _tap(tester, '练习 · 选择正确的比例');
      await tester.enterText(find.byType(TextFormField), '813');
      await _back(tester);
      await _tap(tester, '练习 · 选择正确的比例');
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      for (final answer in ['8', '24']) {
        await tester.enterText(find.byType(TextFormField), answer);
        await tester.pump();
        await _tap(tester, QuizZh.submit);
        if (answer == '8') await _tap(tester, QuizZh.next);
      }
      expect(
        find.text(QuizZh.drillResult(QuizZh.bisector, 2, 2)),
        findsOneWidget,
      );
      expect(app.read(studyProvider), same(day));
      expect(app.read(plannerProvider).rewards.xp, xp);
      expect((await history.read()).single, same(first));
      await _tap(tester, QuizZh.drillRetest);
      expect(
        find.text(const DemoQuizQuestionSource().questions(1).first.prompt),
        findsOneWidget,
      );
      await _back(tester);
      expect(find.text('按本节评分点练习'), findsOneWidget);
      expect(app.read(studyProvider), same(day));
      expect((await history.read()).single, same(first));
      await _back(tester);
    },
  );

  testWidgets('a clear in another view prevents a stale drill from opening', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1024, 850);
    addTearDown(tester.view.reset);
    final history = MemoryQuizHistoryStore();
    await history.append(
      scoredQuiz(0, DateTime(2026, 12, 8, 10), {'ratio', 'dot'}),
    );
    final app = await _launch(tester, history, route: '/lesson/review');
    final day = app.read(studyProvider);
    const dot = '练习 · a · b 的值';
    expect(find.text(dot), findsOneWidget);
    expect(find.text('练习 · 选择正确的比例'), findsNothing);
    await history.clear();
    await _tap(tester, dot);
    expect(find.text(dot), findsNothing);
    expect(find.text('本机复测记录有变化，已更新本节练习。'), findsOneWidget);
    expect(find.byType(TextFormField), findsNothing);
    expect(app.read(studyProvider), same(day));
    await _back(tester);
  });

  testWidgets('reopen a recovered step, cancel and keep the formal result', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 740);
    addTearDown(tester.view.reset);
    final history = MemoryQuizHistoryStore();
    await history.append(scoredQuiz(0, DateTime(2026, 12, 8, 10), {'ratio'}));
    await history.append(scoredQuiz(1, DateTime(2026, 12, 8, 11), {}));
    final app = await _launch(tester, history);
    final day = app.read(studyProvider);
    expect(find.textContaining('已得分，待隔日复测'), findsOneWidget);
    expect(find.text('练习 · 选择正确的比例'), findsNothing);
    await _tap(tester, '回顾 · 选择正确的比例');
    expect(find.text('隔日回顾'), findsOneWidget);
    expect(find.textContaining('未得分'), findsNothing);
    await _back(tester);
    expect(app.read(studyProvider), same(day));
    expect(await history.read(), hasLength(2));
    await _back(tester);
  });

  testWidgets(
    'an unreadable history can be retried without sharing the storage error',
    (tester) async {
      final history = _Unavailable();
      await history.append(scoredQuiz(0, DateTime(2026, 12, 8, 10), {'ratio'}));
      final app = await _launch(tester, history);
      final day = app.read(studyProvider);
      const ratio = '练习 · 选择正确的比例';
      expect(find.text(ratio), findsOneWidget);
      history.failed = true;
      await _tap(tester, ratio);
      expect(find.text(ratio), findsNothing);
      expect(find.textContaining('synthetic store error'), findsNothing);
      expect(find.text('未能读取本机复测记录，点此重试').hitTestable(), findsOneWidget);
      history.failed = false;
      await _tap(tester, '未能读取本机复测记录，点此重试');
      expect(find.text(ratio), findsOneWidget);
      expect(app.read(studyProvider), same(day));
      await _back(tester);
    },
  );

  testWidgets('leaving while the score is being rechecked cancels navigation', (
    tester,
  ) async {
    final history = _Unavailable();
    await history.append(scoredQuiz(0, DateTime(2026, 12, 8, 10), {'ratio'}));
    final app = await _launch(tester, history);
    final day = app.read(studyProvider);
    final request = history.pending = Completer<List<ScoreRecord>>();
    await _tap(tester, '练习 · 选择正确的比例');
    expect(find.text('正在核对本机复测记录…'), findsOneWidget);
    expect(history.heldReads, 1);
    await _back(tester);
    history.pending = null;
    request.complete(await history.read());
    await tester.pumpAndSettle();
    expect(find.text(QuizZh.drill), findsNothing);
    expect(find.byType(TextFormField), findsNothing);
    expect(app.read(studyProvider), same(day));
    expect(history.heldReads, 1);
  });
}

class _Unavailable extends MemoryQuizHistoryStore {
  Completer<List<ScoreRecord>>? pending;
  int heldReads = 0;
  bool failed = false;

  @override
  Future<List<ScoreRecord>> read() async {
    if (failed) throw const FormatException('synthetic store error');
    if (pending case final request?) {
      heldReads++;
      return request.future;
    }
    return super.read();
  }
}
