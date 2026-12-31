import 'dart:convert';

import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/planner/checkpoint_items.dart';
import 'package:duvi_client/features/planner/checkpoint_round.dart';
import 'package:duvi_client/features/planner/planner_catalog.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/planner/planner_models.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/video/video_catalog.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

CheckpointDraft fill(CheckpointDraft draft, int first, int second) {
  final steps = draft.item.question.criteria;
  return draft.edit(steps.first.id, '$first').edit(steps.last.id, '$second');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'all 90 exercises match the worked math and link to existing lessons',
    () {
      final lessons = initialVideoCatalog().map((item) => item.id).toSet();
      final gates = StudyTrackId.values.expand(defaultCheckpointGates);
      final ids = <String>{};
      final prompts = <String>{};

      for (final gate in gates) {
        for (var variant = 0; variant < checkpointVariants; variant++) {
          final n = variant + 3;
          final (first, second) = switch (gate.id) {
            'g1' => (2 * n + 3, n * n + 3 * n),
            'g2' => (n, n + 3),
            'g3' => (n, (n + 1) * (n + 1) - n * n),
            'g4' => n.isOdd ? (n, 0) : (n + 1, 1),
            'g5' => (n, n + 1),
            'hg1' => (2 * n + 1, -n - 1),
            'hg2' => (n, n + 1),
            'hg3' => (2 * n * n - 2 * n + 1, n + 2 * (1 - n)),
            'hg4' => (n * n, (n + 1) * (n + 1) - n * n),
            'hg5' => (1, n),
            _ => fail('Missing verification for ${gate.id}'),
          };
          final draft = CheckpointDraft(gate.id, variant);
          final question = draft.item.question;
          expect(lessons, contains(draft.item.lessonId));
          expect(question.nodeId, matches(r'^math\.[a-z_]+\.[a-z_]+$'));
          expect(ids.add(question.id), isTrue);
          expect(prompts.add(question.prompt), isTrue);
          expect(question.criteria, hasLength(2));
          expect(
            question.criteria.map((step) => step.expected),
            everyElement(isA<int>()),
          );
          expect(question.criteria.first.id, isNot(question.criteria.last.id));
          expect(
            fill(draft, first, second).grade().passed,
            isTrue,
            reason: question.prompt,
          );
          final partial = fill(draft, first, second + 1).grade();
          expect(partial.passed, isFalse);
          expect(partial.score.earned, 1);
          expect(fill(draft, first + 1, second).grade().score.earned, 1);
        }
      }
      expect(ids, hasLength(90));
      expect(() => checkpointItem('g2', -1), throwsRangeError);
      expect(() => checkpointItem('g2', checkpointVariants), throwsRangeError);
      expect(() => checkpointItem('missing', 0), throwsArgumentError);
    },
  );

  test('whole answers never get tolerance or floating point credit', () {
    final equation = CheckpointDraft('g4', 0).edit('candidate', '03.0');
    for (final value in ['0.0000001', '−0.000000000000001', '0.5']) {
      final answer = equation.edit('roots', value);
      expect(answer.complete, isTrue);
      expect(answer.grade().score.earned, 1, reason: value);
    }
    for (final value in ['1e-8', '1e-999', '3E0', '+', '3x']) {
      final invalid = equation.edit('roots', value);
      expect(invalid.complete, isFalse, reason: value);
      expect(invalid.grade, throwsStateError);
    }
    expect(equation.edit('roots', '−0.0').grade().passed, isTrue);
    final factors = CheckpointDraft('g2', 0).edit('large', '6');
    expect(factors.edit('small', '3.0000009').grade().passed, isFalse);
    expect(
      factors.edit('small', '3.00000000000000001').grade().passed,
      isFalse,
    );
    expect(factors.edit('small', ' +003.00 ').grade().passed, isTrue);
    expect(fill(CheckpointDraft('hg1', 0), 7, -4).grade().passed, isTrue);
  });

  test('stale, locked and incomplete checks do not advance either track', () {
    final app = ProviderContainer();
    addTearDown(app.dispose);
    final initial = app.read(plannerProvider);
    final controller = app.read(plannerProvider.notifier);
    final draft = initial.checkpoint('g2');
    for (final value in ['', '   ', 'NaN', 'Infinity', 'answer', '1e999']) {
      final incomplete = draft.edit('small', value).edit('large', '6');
      expect(incomplete.complete, isFalse);
      expect(controller.submitCheckpoint(incomplete), isNull);
      expect(app.read(plannerProvider), same(initial));
    }
    final full = fill(draft, 3, 6);
    final locked = fill(initial.checkpoint('g3'), 3, 7);
    expect(controller.submitCheckpoint(locked), isNull);
    controller.selectTrack(StudyTrackId.highSchoolVectors);
    expect(controller.submitCheckpoint(full), isNull);
    expect(app.read(plannerProvider).variants, isEmpty);

    controller.selectTrack(StudyTrackId.grade5ToJuniorAlgebra);
    expect(controller.submitCheckpoint(fill(draft, 3, 8))?.passed, isFalse);
    expect(controller.submitCheckpoint(full), isNull);
    expect(app.read(plannerProvider).rewards.xp, initial.rewards.xp);
    expect(app.read(plannerProvider).gates[1].status, GateStatus.active);
    final next = fill(app.read(plannerProvider).checkpoint('g2'), 4, 7);
    expect(controller.submitCheckpoint(next)?.passed, isTrue);
    expect(controller.submitCheckpoint(next), isNull);
    expect(app.read(plannerProvider).rewards.xp, initial.rewards.xp + 40);
  });

  test('both maps finish in order and replay does not duplicate credit', () {
    final app = ProviderContainer();
    addTearDown(app.dispose);
    final controller = app.read(plannerProvider.notifier);
    var xp = app.read(plannerProvider).rewards.xp;
    for (final track in StudyTrackId.values) {
      controller.selectTrack(track);
      for (final gate in defaultCheckpointGates(track)) {
        for (var attempt = 0; attempt < 2; attempt++) {
          final draft = app.read(plannerProvider).checkpoint(gate.id);
          final steps = draft.item.question.criteria;
          final solved = fill(
            draft,
            steps[0].expected.toInt(),
            steps[1].expected.toInt(),
          );
          expect(controller.submitCheckpoint(solved)?.passed, isTrue);
          if (attempt == 0 && gate.status != GateStatus.completed) {
            xp += gate.xpReward;
          }
          final state = app.read(plannerProvider);
          expect(state.rewards.xp, xp);
          expect(state.gates[gate.order - 1].status, GateStatus.completed);
        }
      }
      expect(
        app
            .read(plannerProvider)
            .gates
            .every((g) => g.status == GateStatus.completed),
        isTrue,
      );
    }
  });

  test(
    'only the next variant survives a miss and invalid saved keys are ignored',
    () async {
      const track = StudyTrackId.grade5ToJuniorAlgebra;
      const key = 'duvi.progress.v1.planner';
      SharedPreferences.setMockInitialValues({
        key: jsonEncode({
          track.name: {
            'variants': {'g2': -1, 'g3': '3', 'g4': 9, 'g5': 4, 'hg1': 2},
          },
        }),
      });
      Future<ProviderContainer> start() async {
        final store = await LearningProgress.open();
        final app = ProviderContainer(
          overrides: [progressProvider.overrideWithValue(store)],
        );
        addTearDown(app.dispose);
        return app;
      }

      final app = await start();
      final state = app.read(plannerProvider);
      expect(state.variants, {'g5': 4});
      final wrong = fill(state.checkpoint('g2'), 12345678, 6);
      final controller = app.read(plannerProvider.notifier);
      expect(controller.submitCheckpoint(wrong)?.passed, isFalse);
      controller.selectTrack(StudyTrackId.highSchoolVectors);
      await app.read(progressProvider).flush();
      final preferences = await SharedPreferences.getInstance();
      final saved = preferences.getString(key)!;
      expect(saved, isNot(contains('12345678')));
      expect(saved, isNot(contains(wrong.item.question.prompt)));
      expect(preferences.get(LocalQuizHistoryStore.storageKey), isNull);

      final reopened = await start();
      expect(reopened.read(plannerProvider).variants, isEmpty);
      reopened.read(plannerProvider.notifier).selectTrack(track);
      final restored = reopened.read(plannerProvider);
      expect(restored.variants, {'g2': 1, 'g5': 4});
      expect(restored.rewards.xp, state.rewards.xp);
      expect(restored.gates[1].status, GateStatus.active);
      expect(
        restored.checkpoint('g2').item.question.prompt,
        isNot(wrong.item.question.prompt),
      );
    },
  );
}
