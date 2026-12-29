import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/paper/diagnosis.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/plan_score.dart';

void main() {
  late ProviderContainer container;
  late StudyController actions;
  StudyDay day() => container.read(studyProvider);

  setUp(() {
    container = ProviderContainer();
    addTearDown(container.dispose);
    actions = container.read(studyProvider.notifier);
  });

  test('complex numbers precede solids in the compulsory sequence', () {
    expect(Chapter.solids.index + 1, 8);
    expect(Chapter.statistics.index + 1, 9);
    expect(Chapter.probability.index + 1, 10);
  });

  test('a new misconception supersedes a previous perfect retest', () {
    actions.grade(planScore(20, 20));
    actions.record(Paper(PaperSource.homework, examples()));
    expect(day().plan.first.minutes, 12);
    expect(day().completed, isNot(contains(StudyTask.practice)));
  });

  test('an off-plan retest still consumes the daily allowance', () {
    actions.adjust(15);
    expect(day().cost(StudyTask.practice), 0);
    actions.grade(planScore(20, 20));
    expect(day().spent, 15);
    expect(day().plan, isEmpty);
    expect(day().week[1], isNotEmpty);
  });

  test('clearing a paper does not clear an earlier failed retest', () {
    actions.grade(planScore(8, 20));
    actions.record(Paper(PaperSource.homework, examples()));
    actions.reset();
    expect(day().repair, isTrue);
    expect(day().percent, 40);
    expect(day().plan.first.task, StudyTask.repair);
  });

  test('clearing a new diagnosis restores finished quiz work', () {
    actions.grade(planScore(8, 20));
    actions.complete(StudyTask.repair);
    actions.record(Paper(PaperSource.homework, examples()));
    expect(day().completed, isEmpty);
    actions.reset();
    expect(day().completed, {StudyTask.practice, StudyTask.repair});
    expect(day().spent, 27);
    expect(day().week.expand((p) => p).map((a) => a.task), [
      StudyTask.review,
      StudyTask.preview,
    ]);
  });

  test('a later failed quiz overrides repair work before the paper', () {
    actions.grade(planScore(8, 20));
    actions.complete(StudyTask.repair);
    actions.record(Paper(PaperSource.homework, examples()));
    actions.grade(planScore(9, 20));
    actions.reset();
    expect(day().completed, {StudyTask.practice});
    expect(day().week[1].first.task, StudyTask.repair);
  });

  test('a replacement paper releases work reopened only by the first', () {
    actions.grade(planScore(20, 20));
    actions.record(Paper(PaperSource.homework, examples()));
    expect(day().completed, isEmpty);
    actions.record(
      Paper(PaperSource.exam, examples(), remoteNeedsRepair: false),
    );
    expect(day().repair, isFalse);
    expect(day().completed, {StudyTask.practice});
    expect(day().cost(StudyTask.practice), 0);
    expect(day().spent, 15);
  });

  test('reset removes a skipped repair belonging only to that paper', () {
    actions.record(Paper(PaperSource.homework, examples()));
    actions.skip(StudyTask.repair);
    actions.skip(StudyTask.review);
    actions.reset();
    expect(day().repair, isFalse);
    expect(day().skipped, {StudyTask.review});
  });

  test('retest gets the next slot before unrelated review or preview', () {
    actions.record(Paper(PaperSource.homework, examples()));
    actions.adjust(30);
    expect(day().plan.map((a) => a.task), [
      StudyTask.repair,
      StudyTask.practice,
    ]);
  });

  test(
    'the 15 minute forecast queues the retest once and respects time spent',
    () {
      actions.record(Paper(PaperSource.homework, examples()));
      actions.adjust(15);
      final week = day().week;
      expect(week.length, 7);
      expect(week[0].single.minutes, 12);
      expect(week[1].single.task, StudyTask.practice);
      expect(week[2].single.task, StudyTask.review);
      expect(week[3].single.task, StudyTask.preview);
      actions.complete(StudyTask.repair);
      expect(day().plan, isEmpty);
      expect(day().week[1].single.task, StudyTask.practice);
      actions.complete(StudyTask.review);
      actions.grade(planScore(20, 20));
      expect(day().week.expand((p) => p).single.task, StudyTask.preview);
    },
  );

  test('skipping a prerequisite blocks its retest without completing it', () {
    actions.record(Paper(PaperSource.homework, examples()));
    actions.skip(StudyTask.repair);
    expect(day().completed, isEmpty);
    expect(day().plan.map((a) => a.task), [
      StudyTask.review,
      StudyTask.preview,
    ]);
    expect(day().week[1].map((a) => a.task), [
      StudyTask.repair,
      StudyTask.practice,
    ]);
    actions.restore(StudyTask.repair);
    expect(day().plan.first.task, StudyTask.repair);
    expect(day().skipped, isEmpty);
  });

  test('changing progress replaces only the school lesson and its node', () {
    expect(day().plan.last.lesson, Chapter.complex);
    actions.complete(StudyTask.review);
    actions.complete(StudyTask.preview);
    actions.confirm(Chapter.complex);
    expect(day().completed, {StudyTask.review});
    expect(day().plan.last.lesson, Chapter.solids);
    expect(day().plan.last.nodeId, Chapter.solids.firstNode);
    actions.confirm(Chapter.probability);
    expect(day().plan.last.lesson, Chapter.probability);
  });
}
