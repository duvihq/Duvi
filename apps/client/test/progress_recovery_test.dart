import 'dart:async';
import 'dart:convert';

import 'package:duvi_client/core/learning_progress.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Disk extends Fake implements SharedPreferences {
  final writes = <String>[];
  final saved = <String, String>{};
  final unavailable = <String>{};
  final rejected = <String>{};
  Completer<bool>? hold;

  @override
  Object? get(String key) => saved[key];

  @override
  Future<bool> setString(String key, String value) async {
    writes.add(key);
    if (unavailable.contains(key)) throw StateError('synthetic storage error');
    if (rejected.contains(key)) return false;
    final latch = hold;
    hold = null;
    if (latch != null && !await latch.future) return false;
    saved[key] = value;
    return true;
  }
}

void main() {
  const plan = 'duvi.progress.v1.planner';
  const video = 'duvi.progress.v1.video';
  const day = 'duvi.progress.v1.study';
  const scores = 'duvi.quiz.scores.v1';

  test(
    'independent failures retain snapshots and only retry affected sections',
    () async {
      final disk = _Disk();
      disk.saved[scores] = 'existing quiz data';
      disk.saved[day] = '{"budget":15}';
      disk.unavailable.add(plan);
      disk.rejected.add(video);
      final progress = LearningProgress(disk);
      progress.save('planner', {'xp': 140});
      progress.save('video', {'scene': 1});
      progress.save('study', {'budget': 30});
      await progress.flush();
      expect(progress.storage.value, ProgressStorage.unsaved);
      expect(progress.read('planner'), {'xp': 140});
      expect(progress.read('video'), {'scene': 1});
      expect(LearningProgress(disk).read('study'), {'budget': 30});
      disk.unavailable.clear();
      await progress.retry();
      expect(progress.storage.value, ProgressStorage.unsaved);
      expect(LearningProgress(disk).read('planner'), {'xp': 140});
      expect(disk.saved.containsKey(video), isFalse);
      disk.rejected.clear();
      await progress.retry();
      expect(progress.storage.value, ProgressStorage.ready);
      expect(LearningProgress(disk).read('video'), {'scene': 1});
      await progress.retry();
      expect(disk.writes, [plan, video, day, plan, video, video]);
      expect(disk.saved[scores], 'existing quiz data');
    },
  );

  test('two taps and edits while retrying never replay stale values', () async {
    final disk = _Disk();
    disk.rejected.add(plan);
    final progress = LearningProgress(disk);
    progress.save('planner', {'xp': 120});
    await progress.flush();
    disk.rejected.clear();
    final latch = disk.hold = Completer<bool>();
    final first = progress.retry();
    final duplicate = progress.retry();
    await Future<void>.delayed(Duration.zero);
    expect(progress.storage.value, ProgressStorage.retrying);
    expect(disk.writes, [plan, plan]);
    progress.save('planner', {'xp': 140});
    progress.save('planner', {'xp': 160});
    expect(progress.read('planner'), {'xp': 160});
    latch.complete(true);
    await Future.wait([first, duplicate, progress.flush()]);
    expect(disk.writes, [plan, plan, plan]);
    expect(progress.storage.value, ProgressStorage.ready);
    expect(jsonDecode(disk.saved[plan]!), {'xp': 160});
  });

  test('a later rejected value survives an older successful retry', () async {
    final disk = _Disk();
    disk.rejected.add(video);
    final progress = LearningProgress(disk);
    progress.save('video', {'scene': 0});
    await progress.flush();
    disk.rejected.clear();
    final latch = disk.hold = Completer<bool>();
    final retry = progress.retry();
    await Future<void>.delayed(Duration.zero);
    progress.save('video', {'scene': 2});
    disk.rejected.add(video);
    latch.complete(true);
    await retry;
    await progress.flush();
    expect(progress.storage.value, ProgressStorage.unsaved);
    expect(LearningProgress(disk).read('video'), {'scene': 0});
    expect(progress.read('video'), {'scene': 2});
    disk.rejected.clear();
    await progress.retry();
    expect(LearningProgress(disk).read('video'), {'scene': 2});
    expect(progress.storage.value, ProgressStorage.ready);
  });

  test(
    'another successful edit clears the warning for its own section',
    () async {
      final disk = _Disk();
      disk.rejected.add(day);
      final progress = LearningProgress(disk);
      progress.save('study', {'budget': 15});
      await progress.flush();
      expect(progress.storage.value, ProgressStorage.unsaved);
      disk.rejected.clear();
      progress.save('study', {'budget': 25});
      await progress.flush();
      expect(progress.storage.value, ProgressStorage.ready);
      await progress.retry();
      expect(disk.writes, [day, day]);
      expect(LearningProgress(disk).read('study'), {'budget': 25});
    },
  );

  test(
    'a failed initial open cannot replace progress with session defaults',
    () async {
      final disk = _Disk();
      disk.saved[plan] = '{"xp":240}';
      var attempts = 0;
      final progress = await LearningProgress.open(
        load: () async {
          if (++attempts == 1) throw StateError('synthetic failure');
          return disk;
        },
      );
      progress.save('planner', {'xp': 120});
      await progress.retry();
      await progress.flush();
      expect(progress.storage.value, ProgressStorage.sessionOnly);
      expect(progress.read('planner'), {'xp': 120});
      expect(disk.writes, isEmpty);
      expect(attempts, 1);
      expect(LearningProgress(disk).read('planner'), {'xp': 240});
    },
  );
}
