import 'dart:async';

import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/paper/diagnosis.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/quiz/l10n/quiz_zh.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/quiz/quiz_models.dart';
import 'package:duvi_client/features/quiz/quiz_question_source.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'features/quiz/quiz_history_store_test.dart' show record;
import 'support/plan_score.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer open(QuizHistoryStore store) {
    final container = ProviderContainer(
      overrides: [quizHistoryProvider.overrideWithValue(store)],
    );
    addTearDown(container.dispose);
    return container;
  }

  ProviderContainer openHeld(_HoldingStore store) {
    addTearDown(store.release);
    return open(store);
  }

  StudyDay day(ProviderContainer container) => container.read(studyProvider);

  test('a saved quiz restores evidence without charging time', () async {
    final store = MemoryQuizHistoryStore();
    await store.append(_quiz(id: 'weak', earned: 10, maximum: 20, weak: true));
    await store.append(_quiz(id: 'high', earned: 18, maximum: 20, weak: false));
    final container = open(store);
    await container.read(studyProvider.notifier).settled;
    final restored = day(container);
    expect(restored.percent, 90);
    expect(restored.repair, isFalse);
    expect(restored.spent, 0);
    expect(restored.completed, isEmpty);
    expect(restored.paper, isNull);
    expect(restored.savedQuiz, SavedQuiz.restored);
    expect(restored.hasPlanEvidence, isTrue);
    expect(restored.plan.first.task, StudyTask.review);
    expect(restored.plan.first.minutes, 6);
  });

  test('a weak repair node schedules repair at full length', () async {
    final store = MemoryQuizHistoryStore();
    await store.append(_quiz(id: 'weak', earned: 10, maximum: 20, weak: true));
    final container = open(store);
    await container.read(studyProvider.notifier).settled;
    final restored = day(container);
    expect(restored.percent, 50);
    expect(restored.repair, isTrue);
    expect(restored.spent, 0);
    expect(restored.completed, isEmpty);
    expect(restored.plan.first.task, StudyTask.repair);
    expect(restored.plan.first.minutes, 12);
  });

  test('a strong repair node stays closed when the total is low', () async {
    final store = MemoryQuizHistoryStore();
    await store.append(
      _quiz(id: 'mixed', earned: 12, maximum: 20, mixed: true),
    );
    final container = open(store);
    await container.read(studyProvider.notifier).settled;
    final restored = day(container);
    expect(restored.percent, 60);
    expect(restored.repair, isFalse);
    expect(restored.spent, 0);
    expect(restored.plan.first.task, StudyTask.review);
    expect(restored.plan.first.minutes, 10);
    expect(
      restored.plan.map((item) => item.task),
      isNot(contains(StudyTask.repair)),
    );
  });

  test('clearing a paper preserves node evidence over a weak total', () async {
    final store = MemoryQuizHistoryStore();
    await store.append(
      _quiz(id: 'mixed', earned: 12, maximum: 20, mixed: true),
    );
    final container = open(store);
    final actions = container.read(studyProvider.notifier);
    await actions.settled;
    final plan = day(container).plan;
    actions.record(Paper(PaperSource.exam, examples()));
    expect(day(container).repair, isTrue);
    actions.reset();
    expect(day(container).repair, isFalse);
    expect(day(container).plan, plan);
  });

  test('a successful retest retires an earlier quiz repair', () async {
    final store = MemoryQuizHistoryStore();
    await store.append(_quiz(id: 'weak', earned: 10, maximum: 20, weak: true));
    final container = open(store);
    final actions = container.read(studyProvider.notifier);
    await actions.settled;
    expect(day(container).repair, isTrue);
    actions.grade(planScore(20, 20));
    expect(day(container).repair, isFalse);
    expect(day(container).cost(StudyTask.repair), 0);
    expect(day(container).spent, StudyTask.practice.minutes);
  });

  test('no saved quiz leaves the plan without evidence', () async {
    final container = open(MemoryQuizHistoryStore());
    await container.read(studyProvider.notifier).settled;
    final restored = day(container);
    expect(restored.savedQuiz, SavedQuiz.absent);
    expect(restored.hasPlanEvidence, isFalse);
    expect(restored.percent, isNull);
    expect(restored.spent, 0);
  });

  test(
    'clearing quiz scores preserves the remote diagnosis over local heuristics',
    () async {
      final container = open(MemoryQuizHistoryStore());
      final actions = container.read(studyProvider.notifier);
      await actions.settled;
      for (final repair in [false, true]) {
        actions.record(
          Paper(
            PaperSource.homework,
            examples(),
            remotePaperId: 'paper-1',
            remoteNeedsRepair: repair,
          ),
        );
        expect(day(container).repair, repair);
        actions.grade(planScore(1, 5));
        actions.dropClearedQuiz();
        expect(day(container).repair, repair);
        expect(day(container).percent, isNull);
      }
    },
  );

  test('clearing history drops restored evidence and keeps a paper', () async {
    final store = MemoryQuizHistoryStore();
    await store.append(_quiz(id: 'weak', earned: 10, maximum: 20, weak: true));
    final container = open(store);
    final actions = container.read(studyProvider.notifier);
    await actions.settled;
    actions.record(Paper(PaperSource.homework, examples()));
    await store.clear();
    actions.dropClearedQuiz();
    final cleared = day(container);
    expect(cleared.paper, isNotNull);
    expect(cleared.percent, isNull);
    expect(cleared.repair, isTrue);
    expect(cleared.spent, 0);
    expect(cleared.savedQuiz, SavedQuiz.absent);
    expect(cleared.hasPlanEvidence, isTrue);
  });

  test(
    'clearing history with no other evidence returns to onboarding',
    () async {
      final store = MemoryQuizHistoryStore();
      await store.append(
        _quiz(id: 'weak', earned: 10, maximum: 20, weak: true),
      );
      final container = open(store);
      final actions = container.read(studyProvider.notifier);
      await actions.settled;
      await store.clear();
      actions.dropClearedQuiz();
      final cleared = day(container);
      expect(cleared.percent, isNull);
      expect(cleared.repair, isFalse);
      expect(cleared.spent, 0);
      expect(cleared.completed, isEmpty);
      expect(cleared.hasPlanEvidence, isFalse);
      expect(cleared.savedQuiz, SavedQuiz.absent);
    },
  );

  test('a late read does not overwrite work or add time', () async {
    final store = _HoldingStore([
      _quiz(id: 'weak', earned: 10, maximum: 20, weak: true),
    ]);
    final container = openHeld(store);
    final actions = container.read(studyProvider.notifier);
    actions.grade(planScore(20, 20));
    store.release();
    await actions.settled;
    final active = day(container);
    expect(active.percent, 100);
    expect(active.spent, StudyTask.practice.minutes);
    expect(active.completed, contains(StudyTask.practice));
    expect(active.savedQuiz, SavedQuiz.absent);
  });

  test('a late read keeps a budget chosen while history loads', () async {
    final store = _HoldingStore([
      _quiz(id: 'weak', earned: 10, maximum: 20, weak: true),
    ]);
    final container = openHeld(store);
    final actions = container.read(studyProvider.notifier);
    actions.adjust(30);
    store.release();
    await actions.settled;
    final active = day(container);
    expect(active.budget, 30);
    expect(active.percent, isNull);
    expect(active.spent, 0);
    expect(active.savedQuiz, SavedQuiz.absent);
  });

  test('a late read keeps a paper started while history loads', () async {
    final store = _HoldingStore([
      _quiz(id: 'weak', earned: 10, maximum: 20, weak: true),
    ]);
    final container = openHeld(store);
    final actions = container.read(studyProvider.notifier);
    actions.record(Paper(PaperSource.homework, examples()));
    store.release();
    await actions.settled;
    final active = day(container);
    expect(active.paper, isNotNull);
    expect(active.percent, isNull);
    expect(active.spent, 0);
  });

  test('resetting a new paper cannot revive a stale startup read', () async {
    final store = _HoldingStore([
      _quiz(id: 'weak', earned: 10, maximum: 20, weak: true),
    ]);
    final container = openHeld(store);
    final actions = container.read(studyProvider.notifier);
    actions.record(Paper(PaperSource.homework, examples()));
    actions.reset();
    store.release();
    await actions.settled;
    expect(day(container).paper, isNull);
    expect(day(container).percent, isNull);
    expect(day(container).savedQuiz, SavedQuiz.absent);
  });

  test('clearing during the read discards the saved quiz', () async {
    final store = _HoldingStore([
      _quiz(id: 'weak', earned: 10, maximum: 20, weak: true),
    ]);
    final container = openHeld(store);
    final actions = container.read(studyProvider.notifier);
    actions.dropClearedQuiz();
    store.release();
    await actions.settled;
    final cleared = day(container);
    expect(cleared.percent, isNull);
    expect(cleared.repair, isFalse);
    expect(cleared.spent, 0);
    expect(cleared.hasPlanEvidence, isFalse);
    expect(cleared.savedQuiz, SavedQuiz.absent);
  });

  testWidgets('reopening with a saved quiz restores the plan', (tester) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(SharedPreferences.resetStatic);
    await const LocalQuizHistoryStore().append(record(1));
    await _pumpPhone(tester, const ProviderScope(child: DuviApp()));
    await _tap(tester, PlannerZh.horizonDaily);

    expect(find.text(Zh.restart), findsNothing);
    expect(find.text(Zh.tasks[1]), findsOneWidget);
    expect(find.textContaining('没有本项分数，按总得分率 75%'), findsOneWidget);
    expect(find.text(Zh.used(StudyTask.practice.minutes)), findsNothing);
  });

  testWidgets('no saved quiz keeps the forecast empty', (tester) async {
    await _pumpPhone(
      tester,
      ProviderScope(
        overrides: [
          quizHistoryProvider.overrideWithValue(MemoryQuizHistoryStore()),
        ],
        child: const DuviApp(),
      ),
    );
    await _tap(tester, PlannerZh.horizonDaily);
    expect(find.text(Zh.restart), findsOneWidget);
    expect(find.text(_tomorrow()), findsNothing);
    expect(find.text(Zh.noHistory), findsOneWidget);
  });

  testWidgets('clearing saved history returns to an empty forecast', (
    tester,
  ) async {
    final store = MemoryQuizHistoryStore();
    await store.append(_quiz(id: 'weak', earned: 10, maximum: 20, weak: true));
    await _pumpPhone(
      tester,
      ProviderScope(
        overrides: [quizHistoryProvider.overrideWithValue(store)],
        child: const DuviApp(),
      ),
    );
    await _tap(tester, PlannerZh.horizonDaily);
    expect(find.text(Zh.restart), findsNothing);
    expect(find.text(Zh.tasks[1]), findsOneWidget);
    expect(find.text(Zh.used(StudyTask.practice.minutes)), findsNothing);

    await _tap(tester, PlannerZh.openHistory);
    await _tap(tester, QuizZh.clear);
    await _tap(tester, QuizZh.clear);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(Zh.restart),
      -250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text(Zh.restart), findsOneWidget);
    expect(find.text(Zh.tasks[1]), findsNothing);
  });
}

ScoreRecord _quiz({
  required String id,
  required int earned,
  required int maximum,
  bool weak = false,
  bool mixed = false,
}) {
  final Map<String, NodeScore> nodes;
  if (weak) {
    nodes = const {
      DemoQuizQuestionSource.bisectorNode: NodeScore(2, 8),
      DemoQuizQuestionSource.vectorNode: NodeScore(8, 12),
    };
  } else if (mixed) {
    nodes = const {
      DemoQuizQuestionSource.bisectorNode: NodeScore(8, 8),
      DemoQuizQuestionSource.vectorNode: NodeScore(4, 12),
    };
  } else {
    nodes = const {
      DemoQuizQuestionSource.bisectorNode: NodeScore(8, 8),
      DemoQuizQuestionSource.vectorNode: NodeScore(10, 12),
    };
  }
  return planScore(earned, maximum, id: id, nodes: nodes);
}

String _tomorrow() {
  final now = DateTime.now();
  return Zh.date(DateTime(now.year, now.month, now.day + 1));
}

Future<void> _pumpPhone(WidgetTester tester, Widget app) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 844);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String label) async {
  final finder = find.text(label);
  if (finder.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      finder,
      250,
      scrollable: find.byType(Scrollable).first,
    );
  }
  await tester.ensureVisible(finder.last);
  await tester.pumpAndSettle();
  await tester.tap(finder.last);
  await tester.pumpAndSettle();
}

class _HoldingStore implements QuizHistoryStore {
  _HoldingStore(this.records);
  final List<ScoreRecord> records;
  final Completer<void> _gate = Completer<void>();

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Future<List<ScoreRecord>> read() async {
    await _gate.future;
    return List.unmodifiable(records);
  }

  @override
  Future<void> append(ScoreRecord record) async {}

  @override
  Future<void> clear() async {}
}
