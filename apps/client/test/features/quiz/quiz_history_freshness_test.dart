import 'dart:convert';

import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'quiz_history_store_test.dart' show record;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('plugins.flutter.io/shared_preferences');
  const store = LocalQuizHistoryStore();
  late Map<String, Object> disk;
  late bool writesAccepted;
  late bool clearsAccepted;
  String? invalidReply;

  setUp(() {
    disk = {};
    invalidReply = null;
    writesAccepted = true;
    clearsAccepted = true;
    SharedPreferences.resetStatic();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          final args = call.arguments as Map<Object?, Object?>?;
          if (call.method == invalidReply) return 'unsupported';
          switch (call.method) {
            case 'getAll':
              return Map<String, Object>.of(disk);
            case 'setString':
              if (!writesAccepted) return false;
              disk[args!['key']! as String] = args['value']!;
              return true;
            case 'remove':
              if (!clearsAccepted) return false;
              disk.remove(args!['key']);
              return true;
            default:
              throw UnimplementedError(call.method);
          }
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
    SharedPreferences.resetStatic();
  });

  test(
    'unexpected platform errors are recoverable at every boundary',
    () async {
      final storageFailure = throwsA(isA<QuizHistoryStorageException>());
      invalidReply = 'getAll';
      await expectLater(store.read(), storageFailure);
      invalidReply = null;
      await store.append(record(1));
      invalidReply = 'getAll';
      await expectLater(store.read(), storageFailure);
      invalidReply = 'setString';
      await expectLater(store.append(record(2)), storageFailure);
      expect((await store.read()).single.sequence, 1);
      invalidReply = null;
      await store.append(record(2));
      invalidReply = 'remove';
      await expectLater(store.clear(), storageFailure);
      expect((await store.read()).map((r) => r.sequence), [2, 1]);
      invalidReply = null;
      await store.clear();
      expect(await store.read(), isEmpty);
    },
  );

  test('reads another tab updates and preserves them during append', () async {
    await store.append(record(1));
    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(LocalQuizHistoryStore.storageKey)!;
    final external = jsonDecode(raw) as Map<String, dynamic>;
    final entries = external['records'] as List<dynamic>;
    final second = Map<String, dynamic>.from(entries.single as Map);
    second['id'] = 'quiz-2';
    second['sequence'] = 2;
    entries.insert(0, second);
    disk['flutter.${LocalQuizHistoryStore.storageKey}'] = jsonEncode(external);
    expect(preferences.getString(LocalQuizHistoryStore.storageKey), raw);
    expect((await store.read()).map((r) => r.id), ['quiz-2', 'quiz-1']);

    final third = Map<String, dynamic>.from(second);
    third['id'] = 'quiz-3';
    third['sequence'] = 3;
    entries.insert(0, third);
    disk['flutter.${LocalQuizHistoryStore.storageKey}'] = jsonEncode(external);
    await store.append(record(4));
    expect((await store.read()).map((r) => r.id), [
      'quiz-4',
      'quiz-3',
      'quiz-2',
      'quiz-1',
    ]);
  });

  test(
    'rejected platform writes and clears are recoverable exceptions',
    () async {
      writesAccepted = false;
      await expectLater(store.append(record(1)), throwsA(isA<Exception>()));
      expect(await store.read(), isEmpty);
      writesAccepted = true;
      await store.append(record(1));
      expect((await store.read()).length, 1);
      clearsAccepted = false;
      await expectLater(store.clear(), throwsA(isA<Exception>()));
      expect((await store.read()).length, 1);
      clearsAccepted = true;
      await store.clear();
      expect(await store.read(), isEmpty);
    },
  );
}
