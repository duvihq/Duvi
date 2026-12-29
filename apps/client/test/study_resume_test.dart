import 'dart:async';
import 'dart:convert';

import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/planner/planner_models.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/quiz/quiz_models.dart';
import 'package:duvi_client/features/quiz/quiz_question_source.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/plan_score.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);
  late DateTime now;
  setUp(() => now = DateTime(2021, 1, 1, 9));

  Future<ProviderContainer> start() async {
    final store = await LearningProgress.open();
    final app = ProviderContainer(
      overrides: [
        progressProvider.overrideWithValue(store),
        studyClockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(app.dispose);
    await app.read(studyProvider.notifier).settled;
    return app;
  }

  Future<void> flush(ProviderContainer app) =>
      app.read(progressProvider).flush();

  test('the same math day survives restart and a track switch', () async {
    final app = await start();
    final actions = app.read(studyProvider.notifier);
    actions.adjust(60);
    actions.confirm(Chapter.complex);
    actions.complete(StudyTask.review);
    actions.skip(StudyTask.preview);
    app
        .read(plannerProvider.notifier)
        .selectTrack(StudyTrackId.highSchoolVectors);
    await flush(app);

    final reopened = await start();
    final day = reopened.read(studyProvider);
    expect(day.budget, 60);
    expect(day.chapter, Chapter.complex);
    expect(day.spent, StudyTask.review.minutes);
    expect(day.completed, {StudyTask.review});
    expect(day.skipped, {StudyTask.preview});
    expect(day.previous, isNull);
    expect(
      reopened.read(plannerProvider).track,
      StudyTrackId.highSchoolVectors,
    );
    reopened
        .read(plannerProvider.notifier)
        .selectTrack(StudyTrackId.grade5ToJuniorAlgebra);
    expect(reopened.read(studyProvider), same(day));
    reopened.read(studyProvider.notifier).restore(StudyTask.preview);
    await flush(reopened);
    final again = await start();
    expect(again.read(studyProvider).skipped, isEmpty);
    expect(again.read(studyProvider).plan.last.lesson, Chapter.solids);
  });

  test('a 15-minute budget can reach the forecast retest tomorrow', () async {
    SharedPreferences.setMockInitialValues({
      'duvi.progress.v1.study': jsonEncode({
        'date': '2020-12-31',
        'budget': 15,
        'chapter': Chapter.complex.name,
        'spent': 10,
        'completed': ['review'],
        'skipped': <String>[],
      }),
    });
    final day = (await start()).read(studyProvider);
    expect(day.plan.first.task, StudyTask.practice);
    expect(day.plan.single.minutes, 15);
    expect(day.completed, isEmpty);
    expect(day.spent, 0);
  });

  test('a weak result restores once with its actual daily work', () async {
    final app = await start();
    final record = planScore(
      16,
      20,
      nodes: const {
        DemoQuizQuestionSource.bisectorNode: NodeScore(4, 8),
        DemoQuizQuestionSource.vectorNode: NodeScore(12, 12),
      },
    );
    final actions = app.read(studyProvider.notifier);
    actions.grade(record);
    await app.read(quizHistoryProvider).append(record);
    actions.skip(StudyTask.repair);
    await flush(app);

    final reopened = await start();
    final day = reopened.read(studyProvider);
    expect(day.savedQuiz, SavedQuiz.restored);
    expect(day.repair, isTrue);
    expect(day.spent, 15);
    expect(day.completed, {StudyTask.practice});
    expect(day.skipped, {StudyTask.repair});
    final next = reopened.read(studyProvider.notifier);
    next.grade(record);
    expect(reopened.read(studyProvider), same(day));
    next.restore(StudyTask.repair);
    next.complete(StudyTask.repair);
    await flush(reopened);
    final onceMore = await start();
    final finished = onceMore.read(studyProvider);
    expect(finished.spent, 27);
    expect(finished.completed, {StudyTask.practice, StudyTask.repair});
    expect(finished.cost(StudyTask.repair), 0);
    expect(finished.cost(StudyTask.review), 6);
    await onceMore.read(quizHistoryProvider).clear();
    onceMore.read(studyProvider.notifier).dropClearedQuiz();
    await flush(onceMore);
    final afterClear = (await start()).read(studyProvider);
    expect(afterClear.percent, isNull);
    expect(afterClear.repair, isFalse);
    expect(afterClear.hasPlanEvidence, isFalse);
    expect(afterClear.spent, 27);
  });

  test('a transient paper cannot replace reusable work on disk', () async {
    final app = await start();
    final actions = app.read(studyProvider.notifier);
    final record = planScore(20, 20, id: 'private-score-id');
    actions.grade(record);
    await app.read(quizHistoryProvider).append(record);
    actions.record(
      Paper(
        PaperSource.exam,
        const [Entry('private-question', 'private-answer', Mark.wrong)],
        remotePaperId: 'private-paper-id',
        remoteNeedsRepair: true,
      ),
    );
    actions.report('private-report');
    actions.skip(StudyTask.repair);
    actions.adjust(90);
    expect(app.read(studyProvider).completed, isEmpty);
    await flush(app);
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString('duvi.progress.v1.study');
    expect(raw, isNotNull);
    final data = jsonDecode(raw!) as Map<String, Object?>;
    expect(
      data.keys.toSet().difference({
        'date',
        'budget',
        'chapter',
        'spent',
        'completed',
        'skipped',
        'covered',
      }),
      isEmpty,
    );
    expect(raw, isNot(contains('private-')));
    expect(raw, isNot(contains(DemoQuizQuestionSource.bisectorNode)));
    final restored = (await start()).read(studyProvider);
    expect(restored.paper, isNull);
    expect(restored.reports, isEmpty);
    expect(restored.skipped, isEmpty);
    expect(restored.repair, isFalse);
    expect(restored.spent, 15);
    expect(restored.completed, {StudyTask.practice});
    expect(restored.budget, 90);
  });

  test(
    'a 15-minute track finishes one pass before review can repeat',
    () async {
      final first = await start();
      final actions = first.read(studyProvider.notifier);
      actions.confirm(Chapter.complex);
      actions.adjust(15);
      final forecast = first.read(studyProvider).week;
      expect(forecast.take(3).map((p) => p.single.task), [
        StudyTask.review,
        StudyTask.practice,
        StudyTask.preview,
      ]);
      actions.complete(StudyTask.review);
      await flush(first);
      now = DateTime(2021, 1, 2);
      final second = await start();
      expect(second.read(studyProvider).plan, forecast[1]);
      final record = planScore(20, 20);
      second.read(studyProvider.notifier).grade(record);
      await second.read(quizHistoryProvider).append(record);
      await flush(second);
      now = DateTime(2021, 1, 3);
      final third = await start();
      expect(third.read(studyProvider).plan, forecast[2]);
      third.read(studyProvider.notifier).complete(StudyTask.preview);
      final end = third.read(studyProvider);
      expect(end.week.expand((p) => p), isEmpty);
      expect(end.spent, 8);
      await flush(third);
      now = DateTime(2021, 1, 4);
      final next = (await start()).read(studyProvider);
      expect(next.plan, forecast.first);
      expect(next.covered, isEmpty);
      expect(next.completed, isEmpty);
      expect(next.spent, 0);
      expect(next.chapter, Chapter.complex);
    },
  );

  test(
    'fresh evidence and a changed chapter reopen only relevant work',
    () async {
      final app = await start();
      final actions = app.read(studyProvider.notifier);
      actions.confirm(Chapter.complex);
      actions.complete(StudyTask.preview);
      actions.complete(StudyTask.review);
      now = DateTime(2021, 1, 2);
      actions.refreshToday();
      final first = app.read(studyProvider);
      expect(first.completed, isEmpty);
      expect(first.covered, {StudyTask.review, StudyTask.preview});
      expect(first.plan.single.task, StudyTask.practice);
      actions.confirm(Chapter.solids);
      expect(app.read(studyProvider).plan.last.lesson, Chapter.statistics);
      expect(app.read(studyProvider).covered, {StudyTask.review});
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
      final current = app.read(studyProvider);
      expect(current.covered, isEmpty);
      expect(current.plan.first.task, StudyTask.review);
      expect(current.spent, 15);
    },
  );

  test(
    'a live paper can span midnight without losing its prerequisite',
    () async {
      final app = await start();
      final actions = app.read(studyProvider.notifier);
      actions.confirm(Chapter.vectors);
      actions.adjust(15);
      actions.record(
        Paper(PaperSource.homework, const [
          Entry('synthetic', 'step', Mark.wrong),
        ], remoteNeedsRepair: true),
      );
      final initial = app.read(studyProvider);
      expect(initial.plan.single.task, StudyTask.repair);
      actions.complete(StudyTask.repair);
      now = DateTime(2021, 1, 2);
      actions.refreshToday();
      final next = app.read(studyProvider);
      expect(next.plan, initial.week[1]);
      expect(next.plan.single.task, StudyTask.practice);
      expect(next.completed, isEmpty);
      expect(next.paper, isNotNull);
      expect(next.spent, 0);
      await flush(app);
      final restarted = (await start()).read(studyProvider);
      expect(restarted.paper, isNull);
      expect(restarted.repair, isFalse);
      expect(restarted.budget, 15);
      expect(restarted.spent, 0);
    },
  );

  test(
    'crossing midnight restores prior work when a new paper is cleared',
    () async {
      final app = await start();
      final actions = app.read(studyProvider.notifier);
      actions.grade(planScore(20, 20));
      now = DateTime(2021, 1, 2);
      actions.record(
        Paper(PaperSource.exam, const [
          Entry('synthetic', 'step', Mark.wrong),
        ], remoteNeedsRepair: true),
      );
      final active = app.read(studyProvider);
      expect(active.finished, isNot(contains(StudyTask.practice)));
      expect(active.cost(StudyTask.practice), 15);
      actions.reset();
      final reset = app.read(studyProvider);
      expect(reset.completed, isEmpty);
      expect(reset.finished, {StudyTask.practice});
      expect(reset.spent, 0);
      expect(reset.cost(StudyTask.practice), 0);
    },
  );

  test(
    'invalid day snapshots cannot grant completion or block a day',
    () async {
      for (final bad in [
        {'spent': -1},
        {'spent': 5000},
        {'date': '2021-02-31'},
        {'date': '2099-01-01'},
        {
          'completed': ['review', 'review'],
        },
        {
          'completed': ['unknown'],
        },
        {'completed': true},
        {
          'skipped': ['practice'],
        },
        {
          'covered': ['practice'],
        },
        {
          'skipped': ['review'],
          'covered': ['review'],
        },
      ]) {
        SharedPreferences.setMockInitialValues({
          'duvi.progress.v1.study': jsonEncode({
            'budget': 105,
            'chapter': 'unrecognized',
            'date': '2021-01-01',
            'spent': 15,
            'completed': ['practice'],
            'skipped': <String>[],
            ...bad,
          }),
        });
        final day = (await start()).read(studyProvider);
        expect(day.budget, 45, reason: bad.toString());
        expect(day.chapter, isNull);
        expect(day.spent, 0);
        expect(day.skipped, isEmpty);
        expect(day.finished, isEmpty);
      }
    },
  );

  test(
    'the published round and actual local days agree for every budget chip',
    () {
      final start = DateTime(2020, 12, 30);
      for (final budget in [15, 30, 45, 60, 90]) {
        for (final repair in [true, false]) {
          for (final score in [null, 79, 80]) {
            for (final skip in [null, ...StudyTask.values]) {
              var day = StudyDay(
                date: start,
                budget: budget,
                chapter: Chapter.complex,
                paperNeedsRepair: repair,
                evidence: score == null
                    ? null
                    : QuizEvidence(
                        id: 'synthetic',
                        percent: score,
                        repairPercent: score,
                        reviewPercent: score,
                      ),
                skipped: {?skip},
              );
              final forecast = day.week;
              final last = forecast.lastIndexWhere((plan) => plan.isNotEmpty);
              for (var i = 0; i <= last; i++) {
                expect(day.plan, forecast[i]);
                expect(day.spent, 0);
                expect(day.completed, isEmpty);
                for (final item in forecast[i]) {
                  day = day.change(
                    done: {...day.completed, item.task},
                    used: day.spent + day.cost(item.task),
                  );
                }
                expect(day.spent, lessThanOrEqualTo(budget));
                expect(day.plan, isEmpty);
                day = day.onDate(
                  DateTime(start.year, start.month, start.day + i + 1),
                );
              }
              expect(day.covered, isEmpty);
              expect(day.plan, isNotEmpty);
            }
          }
        }
      }
    },
  );

  test('a paper suspends earlier skips only until it is closed', () async {
    final app = await start();
    final actions = app.read(studyProvider.notifier);
    final score = planScore(8, 20);
    actions.grade(score);
    await app.read(quizHistoryProvider).append(score);
    actions.skip(StudyTask.repair);
    final paper = Paper(PaperSource.homework, const [
      Entry('synthetic', 'step', Mark.wrong),
    ], remoteNeedsRepair: true);
    actions.record(paper);
    expect(app.read(studyProvider).skipped, isEmpty);
    actions.adjust(60);
    await flush(app);
    final resumed = await start();
    expect(resumed.read(studyProvider).skipped, {StudyTask.repair});
    actions.reset();
    expect(app.read(studyProvider).skipped, {StudyTask.repair});
    actions.record(paper);
    actions.complete(StudyTask.repair);
    actions.reset();
    expect(app.read(studyProvider).skipped, isEmpty);
    final again = resumed.read(studyProvider.notifier);
    again.record(paper);
    now = DateTime(2021, 1, 2);
    again.reset();
    expect(resumed.read(studyProvider).skipped, isEmpty);
    await flush(app);
    await flush(resumed);
  });

  test('midnight alone cannot discard a pending history read', () async {
    final store = _HoldingHistory();
    final app = ProviderContainer(
      overrides: [
        quizHistoryProvider.overrideWithValue(store),
        studyClockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(app.dispose);
    final actions = app.read(studyProvider.notifier);
    now = DateTime(2021, 1, 2);
    actions.refreshToday();
    store.waiter.complete([planScore(8, 20)]);
    await actions.settled;
    final day = app.read(studyProvider);
    expect(day.date, now);
    expect(day.repair, isTrue);
    expect(day.spent, 0);
    expect(day.savedQuiz, SavedQuiz.restored);
  });

  test('a new grade after midnight wins over a late startup read', () async {
    final store = _HoldingHistory();
    final app = ProviderContainer(
      overrides: [
        quizHistoryProvider.overrideWithValue(store),
        studyClockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(app.dispose);
    final actions = app.read(studyProvider.notifier);
    now = DateTime(2021, 1, 2);
    actions.grade(planScore(20, 20));
    store.waiter.complete([planScore(8, 20)]);
    await actions.settled;
    final day = app.read(studyProvider);
    expect(day.date, now);
    expect(day.repair, isFalse);
    expect(day.spent, 15);
    expect(day.percent, 100);
  });
}

final class _HoldingHistory extends MemoryQuizHistoryStore {
  final waiter = Completer<List<ScoreRecord>>();
  @override
  Future<List<ScoreRecord>> read() => waiter.future;
}
