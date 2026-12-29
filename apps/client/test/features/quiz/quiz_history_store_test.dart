import 'dart:convert';

import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/quiz/quiz_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

ScoreRecord record(int index) => ScoreRecord(
  id: 'quiz-$index',
  sequence: index,
  completedAt: DateTime.utc(2026, 12, 13),
  earned: 3,
  maximum: 4,
  itemCount: 1,
  nodes: const {'math.vectors.operations': NodeScore(3, 4)},
  steps: const {
    'question/x': NodeScore(1, 2),
    'question/norm': NodeScore(2, 2),
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  const store = LocalQuizHistoryStore();

  test(
    'round-trips only anonymous score evidence, never answers or reflections',
    () async {
      await store.append(record(1));
      final restored = (await store.read()).single;
      expect(restored.earned, 3);
      expect(restored.maximum, 4);
      expect(restored.nodes.values.single.mastery, 75);
      expect(restored.steps.length, 2);
      expect(restored.band, 'B');
      final preferences = await SharedPreferences.getInstance();
      final raw = preferences.getString(LocalQuizHistoryStore.storageKey)!;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final records = decoded['records'] as List<dynamic>;
      expect((records.single as Map<String, dynamic>).keys.toSet(), {
        'id',
        'sequence',
        'completedAt',
        'earned',
        'maximum',
        'itemCount',
        'difficulty',
        'nodes',
        'steps',
      });
      expect(raw, isNot(contains('answers')));
      expect(raw, isNot(contains('reflection')));
      expect(raw, isNot(contains('band')));
    },
  );

  test('serializes concurrent writes and retries idempotently', () async {
    await Future.wait([store.append(record(1)), store.append(record(2))]);
    expect((await store.read()).map((r) => r.id), ['quiz-2', 'quiz-1']);
    await store.append(record(2));
    expect((await store.read()).length, 2);
  });

  test('bounds retention at 50 and clears all local score data', () async {
    for (var i = 0; i < 52; i++) {
      await store.append(record(i));
    }
    final history = await store.read();
    expect(history.length, 50);
    expect(history.first.sequence, 51);
    expect(history.last.sequence, 2);
    await store.clear();
    expect(await store.read(), isEmpty);
  });

  test('non-text score values survive failed reads and appends', () async {
    for (final invalid in [
      false,
      7,
      ['non-text'],
    ]) {
      SharedPreferences.setMockInitialValues({
        LocalQuizHistoryStore.storageKey: invalid,
      });
      final saved = await SharedPreferences.getInstance();
      await expectLater(store.read(), throwsFormatException);
      await expectLater(store.append(record(1)), throwsFormatException);
      expect(saved.get(LocalQuizHistoryStore.storageKey), invalid);
    }
    await store.clear();
    await store.append(record(2));
    expect((await store.read()).single.sequence, 2);
  });

  test('corrupt data is not silently overwritten, clear recovers', () async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(LocalQuizHistoryStore.storageKey, '{broken');
    await expectLater(store.read(), throwsFormatException);
    await expectLater(store.append(record(1)), throwsFormatException);
    expect(preferences.getString(LocalQuizHistoryStore.storageKey), '{broken');
    await store.clear();
    await store.append(record(2));
    expect((await store.read()).single.sequence, 2);
  });

  test(
    'rejects mismatched totals rather than displaying misleading history',
    () async {
      await store.append(record(1));
      final preferences = await SharedPreferences.getInstance();
      final data = jsonDecode(
        preferences.getString(LocalQuizHistoryStore.storageKey)!,
      ) as Map<String, dynamic>;
      final records = data['records'] as List<dynamic>;
      (records.single as Map<String, dynamic>)['earned'] = 4;
      await preferences.setString(
        LocalQuizHistoryStore.storageKey,
        jsonEncode(data),
      );
      await expectLater(store.read(), throwsFormatException);
    },
  );
}
