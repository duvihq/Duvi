import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/concepts/concept_notes.dart';
import 'package:duvi_client/features/concepts/concept_screen.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/lesson/lesson.dart';
import 'package:duvi_client/features/lesson/solids.dart';
import 'package:duvi_client/features/planner/annual_study_links.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/planner/planner_catalog.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/planner/planner_models.dart';
import 'package:duvi_client/features/video/video_catalog.dart';
import 'package:duvi_client/features/video/video_controller.dart';
import 'package:duvi_client/l10n/lesson_zh.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _tap(WidgetTester tester, Finder target) async {
  expect(target, findsOneWidget);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

void main() {
  test('never send a module to a lesson on a different subject', () {
    final videos = {
      for (final track in StudyTrackId.values)
        for (final item in defaultAnnualMilestones(track))
          item.id: switch (item.resource) {
            AnnualVideo(:final lessonId) => lessonId,
            AnnualReadings() => null,
          },
    };
    expect(videos, {
      'poly': 'polynomials',
      'frac': 'fractions',
      'linear': null,
      'geo': 'bisector',
      'trig': null,
      'vec': 'vectors',
      'solid': null,
      'prob': null,
    });
  });

  test('each reading points to one authoritative concept or chapter', () {
    final topics = <String, List<String>>{};
    final videos = initialVideoCatalog().map((l) => l.id);
    for (final track in StudyTrackId.values) {
      final revised = recalibrateAnnualMilestones(
        defaultAnnualMilestones(track),
      );
      for (final item in revised.milestones) {
        switch (item.resource) {
          case AnnualVideo(:final lessonId):
            expect(videos, contains(lessonId));
          case AnnualReadings(:final nodes):
            topics[item.id] = nodes;
            for (final node in nodes) {
              final chapter = Chapter.values.any((c) => c.firstNode == node);
              expect(noteForNode(node) != null, !chapter, reason: node);
            }
        }
      }
    }
    expect(topics, {
      'linear': ['math.functions.linear_functions'],
      'trig': [Chapter.trigonometry.firstNode],
      'solid': [Chapter.complex.firstNode, Chapter.solids.firstNode],
      'prob': [
        'math.statistics.mean_median',
        'math.probability.equally_likely_outcomes',
      ],
    });
  });

  testWidgets(
    'all annual resources open from the real planner and back preserves the plan',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      addTearDown(SharedPreferences.resetStatic);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      final app = ProviderContainer();
      addTearDown(app.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: app, child: const DuviApp()),
      );
      await tester.pumpAndSettle();
      app.read(studyProvider.notifier).confirm(Chapter.sets);
      await tester.pumpAndSettle();
      final before = app.read(studyProvider);
      final xp = app.read(plannerProvider).rewards.xp;
      await _tap(tester, find.text(PlannerZh.horizonAnnual));
      for (final track in StudyTrackId.values) {
        await _tap(tester, find.text(PlannerZh.trackName(track)));
        expect(app.read(plannerProvider).track, track);
        for (final module in defaultAnnualMilestones(track)) {
          final row = find.byWidgetPredicate(
            (w) => w is AnnualStudyLinks && w.milestone.id == module.id,
          );
          Finder action(String label) =>
              find.descendant(of: row, matching: find.text(label));
          switch (module.resource) {
            case AnnualVideo(:final lessonId):
              await _tap(tester, action(PlannerZh.openVideoStudio));
              expect(app.read(videoStudioProvider).activeLessonId, lessonId);
              await _back(tester);
            case AnnualReadings(:final nodes):
              expect(action(PlannerZh.openVideoStudio), findsNothing);
              for (final node in nodes) {
                if (noteForNode(node) case final note?) {
                  await _tap(tester, action(note.title));
                  expect(
                    tester
                        .widget<ConceptScreen>(find.byType(ConceptScreen))
                        .slug,
                    note.slug,
                  );
                  expect(find.text(note.question), findsOneWidget);
                  final correct = note.choices[note.correct];
                  await _tap(tester, find.text(correct.label));
                  expect(find.text(correct.feedback), findsOneWidget);
                } else {
                  final topic = Chapter.values.singleWhere(
                    (c) => c.firstNode == node,
                  );
                  await _tap(tester, action(LessonZh.first[topic.index]));
                  expect(
                    tester
                        .widget<ChapterReview>(find.byType(ChapterReview))
                        .chapter,
                    topic,
                  );
                  expect(find.text(LessonZh.reviewOnly), findsOneWidget);
                  expect(
                    find.byType(Solids),
                    topic == Chapter.solids ? findsOneWidget : findsNothing,
                  );
                  final (question, answer) = LessonZh.selfCheck[topic.index];
                  await _tap(tester, find.text(question));
                  expect(find.text(answer), findsOneWidget);
                  expect(find.text(LessonZh.finish), findsNothing);
                }
                await _back(tester);
              }
          }
          expect(app.read(plannerProvider).horizon, PlanHorizon.annual);
          expect(app.read(plannerProvider).track, track);
          expect(app.read(plannerProvider).rewards.xp, xp);
          expect(app.read(studyProvider).chapter, before.chapter);
          expect(app.read(studyProvider).spent, before.spent);
          expect(app.read(studyProvider).completed, before.completed);
          expect(tester.takeException(), isNull);
        }
      }
    },
  );
}
