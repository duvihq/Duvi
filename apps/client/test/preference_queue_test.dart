import 'dart:async';

import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'features/quiz/quiz_history_store_test.dart' show record;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const history = LocalQuizHistoryStore();
  const channel = MethodChannel('plugins.flutter.io/shared_preferences');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const lessonKey = 'flutter.duvi.progress.v1.video';
  late Map<String, Object> disk;
  Completer<void>? holdRead;
  Completer<void>? started;
  setUp(() {
    SharedPreferences.resetStatic();
    disk = {lessonKey: '{"lesson":"bisector","scene":1}'};
    holdRead = null;
    started = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      final args = call.arguments as Map<Object?, Object?>?;
      switch (call.method) {
        case 'getAll':
          final snapshot = Map.of(disk);
          if (holdRead case final latch?) {
            holdRead = null;
            started!.complete();
            await latch.future;
          }
          return snapshot;
        case 'setString':
          disk[args!['key']! as String] = args['value']!;
          return true;
        case 'remove':
          disk.remove(args!['key']);
          return true;
        default:
          throw UnimplementedError(call.method);
      }
    });
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    SharedPreferences.resetStatic();
  });

  test('a delayed history reload cannot replace a newer lesson with its old position', () async {
    await history.append(record(1));
    final progress = await LearningProgress.open();
    final latch = holdRead = Completer<void>();
    started = Completer<void>();
    final pending = history.read();
    await started!.future;
    progress.save('video', {'lesson': 'bisector', 'scene': 3});
    // Let the queued write start while a platform snapshot is in flight.
    await Future<void>.delayed(Duration.zero);
    latch.complete();
    expect((await pending).single.id, 'quiz-1');
    await progress.flush();
    expect(progress.read('video')['scene'], 3);
    expect(disk[lessonKey], contains('"scene":3'));
    final reopened = await LearningProgress.open();
    expect(reopened.read('video')['scene'], 3);
    expect((await history.read()).single.id, 'quiz-1');
  });

  test(
    'failed history reads leave the queue ready for other sections and a clear',
    () async {
      final progress = await LearningProgress.open();
      disk['flutter.${LocalQuizHistoryStore.storageKey}'] = '{broken';
      final failure = expectLater(history.read(), throwsFormatException);
      progress.save('video', {'lesson': 'bisector', 'scene': 2});
      await history.clear();
      await failure;
      await progress.flush();
      expect(await history.read(), isEmpty);
      expect((await LearningProgress.open()).read('video')['scene'], 2);
    },
  );

  test('two appends, a clear and a new record respect user order', () async {
    final progress = await LearningProgress.open();
    final first = history.append(record(1));
    final second = history.append(record(2));
    progress.save('video', {'lesson': 'bisector', 'scene': 3});
    final clear = history.clear();
    final last = history.append(record(3));
    await Future.wait([first, second, clear, last, progress.flush()]);
    expect((await history.read()).single.id, 'quiz-3');
    expect((await LearningProgress.open()).read('video')['scene'], 3);
  });

  test(
    'a pending reload in an old cache cannot block a newly opened cache',
    () async {
      await LearningProgress.open();
      final latch = holdRead = Completer<void>();
      started = Completer<void>();
      final previous = history.read();
      await started!.future;
      SharedPreferences.resetStatic();
      final progress = await LearningProgress.open();
      progress.save('video', {'lesson': 'bisector', 'scene': 2});
      await Future<void>.delayed(Duration.zero);
      final beforeOldReadReturned = disk[lessonKey];
      latch.complete();
      await previous;
      await progress.flush();
      expect(beforeOldReadReturned, contains('"scene":2'));
      expect((await LearningProgress.open()).read('video')['scene'], 2);
    },
  );
}
