import 'package:duvi_client/features/quiz/l10n/quiz_zh.dart';
import 'package:duvi_client/features/quiz/quiz_history_screen.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/quiz/quiz_models.dart';
import 'package:duvi_client/features/quiz/quiz_question_source.dart';
import 'package:duvi_client/features/quiz/quiz_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

GoRouter mountRouter(
  QuizHistoryStore store,
  ValueChanged<ScoreRecord> onComplete,
) => GoRouter(
  initialLocation: '/quiz',
  routes: [
    GoRoute(
      path: '/',
      builder: (_, _) => const Scaffold(body: Text('Desk')),
    ),
    GoRoute(
      path: '/plan',
      builder: (_, _) => const Scaffold(body: Text('Plan')),
    ),
    GoRoute(
      path: '/quiz',
      builder: (_, state) => QuizScreen(
        onComplete: onComplete,
        historyStore: store,
        entry: state.uri.queryParameters['start'] == '1'
            ? QuizEntry.firstQuestion
            : QuizEntry.intro,
      ),
    ),
    GoRoute(
      path: '/history',
      builder: (_, _) => QuizHistoryScreen(historyStore: store),
    ),
  ],
);

Future<void> activate(WidgetTester tester, String label) async {
  final finder = find.text(label).last;
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> completeQuiz(
  WidgetTester tester, {
  bool fromIntro = true,
  Set<String> missed = const {},
}) async {
  const source = DemoQuizQuestionSource();
  if (fromIntro) await activate(tester, QuizZh.start);
  for (var i = 0; i < 5; i++) {
    final question = source.questions(0)[i];
    expect(
      find.text(
        [
          QuizZh.choiceTitle,
          QuizZh.numberTitle,
          QuizZh.choiceTitle,
          QuizZh.mixedTitle,
          QuizZh.numberTitle,
        ][i],
      ),
      findsOneWidget,
    );
    var fieldIndex = 0;
    for (final criterion in question.criteria) {
      final value = missed.contains(criterion.id)
          ? criterion.expected + 1
          : criterion.expected;
      if (criterion.choices.isNotEmpty) {
        final row = find.widgetWithText(
          RadioListTile<int>,
          criterion.choices[value.toInt() % criterion.choices.length],
        );
        await tester.ensureVisible(row);
        await tester.tap(row);
      } else {
        final field = find.byType(TextFormField).at(fieldIndex++);
        await tester.ensureVisible(field);
        await tester.enterText(field, '$value');
      }
      await tester.pump();
    }
    await activate(tester, QuizZh.submit);
    expect(find.textContaining(QuizZh.feedback), findsOneWidget);
    expect(find.text(QuizZh.reviewTitle), findsOneWidget);
    expect(find.text(QuizZh.supportLabel), findsNothing);
    await activate(tester, i == 4 ? QuizZh.results : QuizZh.next);
  }
}

class FlakyStore extends MemoryQuizHistoryStore {
  var writes = 0;
  @override
  Future<void> append(ScoreRecord record) async {
    writes++;
    if (writes == 1) {
      throw const QuizHistoryStorageException('Storage unavailable');
    }
    await super.append(record);
  }
}

class FlakyClearStore extends MemoryQuizHistoryStore {
  var clears = 0;
  @override
  Future<void> clear() async {
    if (++clears == 1) {
      throw const QuizHistoryStorageException('Clear unavailable');
    }
    await super.clear();
  }
}

void main() {
  testWidgets(
    'retest score is a single live region and frozen radios cannot take focus',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final router = mountRouter(MemoryQuizHistoryStore(), (_) {});
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await activate(tester, QuizZh.start);
      final question = const DemoQuizQuestionSource().questions(0).first;
      for (final criterion in question.criteria) {
        await activate(tester, criterion.choices[criterion.expected.toInt()]);
      }
      await activate(tester, QuizZh.submit);
      final feedback = find.bySemanticsLabel('${QuizZh.feedback} · 4 / 4 分');
      expect(tester.getSemantics(feedback), isSemantics(isLiveRegion: true));
      for (final radio in find.byType(RadioListTile<int>).evaluate()) {
        expect(Focus.of(radio).descendantsAreFocusable, isFalse);
      }
      for (final criterion in question.criteria) {
        for (final choice in criterion.choices) {
          final radio = find.bySemanticsLabel(choice);
          if (radio.evaluate().isNotEmpty) {
            expect(
              tester.getSemantics(radio),
              isSemantics(isEnabled: false, isFocusable: false),
            );
          }
        }
      }
      semantics.dispose();
    },
  );

  testWidgets(
    'completes all five questions once, retains reflection only in memory',
    (tester) async {
      tester.view.physicalSize = const Size(1024, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = MemoryQuizHistoryStore();
      final callbacks = <ScoreRecord>[];
      final router = mountRouter(store, callbacks.add);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      await completeQuiz(tester);
      expect(callbacks.single.earned, 20);
      expect(callbacks.single.maximum, 20);
      expect(callbacks.single.nodes, hasLength(2));
      expect((await store.read()).single, same(callbacks.single));
      expect(find.text(QuizZh.saved), findsOneWidget);
      await activate(tester, QuizZh.reflect);
      for (var i = 0; i < 3; i++) {
        final field = find.byType(TextField).at(i);
        await tester.ensureVisible(field);
        await tester.tap(field);
        await tester.pump();
        expect(tester.testTextInput.setClientArgs!['autofill'], isNull);
        await tester.enterText(field, 'Private reflection $i');
      }
      await activate(tester, QuizZh.keepReflection);
      await activate(tester, QuizZh.reflect);
      expect(find.text('Private reflection 0'), findsOneWidget);
      await activate(tester, QuizZh.keepReflection);
      expect(callbacks.length, 1);
      await activate(tester, QuizZh.history);
      expect(find.text(QuizZh.historyPrivacy), findsOneWidget);
      await activate(tester, QuizZh.clear);
      await activate(tester, QuizZh.clear);
      expect(await store.read(), isEmpty);
      expect(find.text(QuizZh.emptyTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unreadable scores require confirmation before removal', (
    tester,
  ) async {
    const key = LocalQuizHistoryStore.storageKey;
    SharedPreferences.setMockInitialValues({key: false, 'other': 42});
    addTearDown(SharedPreferences.resetStatic);
    final router = mountRouter(
      const LocalQuizHistoryStore(),
      (_) => fail('No score'),
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(find.text(QuizZh.loadFailed), findsOneWidget);
    await activate(tester, QuizZh.retry);
    await activate(tester, QuizZh.clear);
    await activate(tester, QuizZh.cancel);
    final preferences = await SharedPreferences.getInstance();
    expect(preferences.get(key), isFalse);
    expect(find.text(QuizZh.loadFailed), findsOneWidget);
    await activate(tester, QuizZh.clear);
    await activate(tester, QuizZh.clear);
    expect(find.text(QuizZh.start), findsOneWidget);
    expect(preferences.containsKey(key), isFalse);
    expect(preferences.get('other'), 42);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed save retries without calling completion a second time', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1024, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = FlakyStore();
    var calls = 0;
    final router = mountRouter(store, (_) => calls++);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await completeQuiz(tester);
    expect(find.text(QuizZh.saveFailed), findsOneWidget);
    await activate(tester, QuizZh.retrySave);
    expect(calls, 1);
    expect((await store.read()).length, 1);
    expect(find.text(QuizZh.saved), findsOneWidget);
  });

  testWidgets('failed history clear retains evidence and permits retry', (
    tester,
  ) async {
    final store = FlakyClearStore();
    final router = mountRouter(store, (_) {});
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await completeQuiz(tester);
    await activate(tester, QuizZh.history);
    await activate(tester, QuizZh.clear);
    await activate(tester, QuizZh.clear);
    expect(find.text(QuizZh.clearFailed), findsOneWidget);
    expect((await store.read()).length, 1);
    expect(tester.takeException(), isNull);
    await activate(tester, QuizZh.clear);
    await activate(tester, QuizZh.clear);
    expect(find.text(QuizZh.emptyTitle), findsOneWidget);
    expect(await store.read(), isEmpty);
  });

  testWidgets('returning from history refreshes the original quiz intro', (
    tester,
  ) async {
    final store = MemoryQuizHistoryStore();
    final router = mountRouter(store, (_) {});
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await activate(tester, QuizZh.history);
    expect(find.text(QuizZh.emptyTitle), findsOneWidget);
    expect(find.text(QuizZh.clear), findsNothing);
    await activate(tester, QuizZh.start);
    expect(find.text(QuizZh.start), findsNothing);
    await completeQuiz(tester, fromIntro: false);
    expect((await store.read()).single.sequence, 0);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text(QuizZh.emptyTitle), findsNothing);
    expect(find.text(QuizZh.points(20, 20)), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await activate(tester, QuizZh.start);
    const source = DemoQuizQuestionSource();
    expect(find.text(source.questions(1).first.prompt), findsOneWidget);
    expect(find.text(source.questions(0).first.prompt), findsNothing);
  });

  for (final width in [320.0, 839.0, 840.0, 1024.0]) {
    testWidgets('readable at $width pixels with 200% text and RTL', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final router = mountRouter(MemoryQuizHistoryStore(), (_) {});
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: child!,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await activate(tester, QuizZh.start);
      expect(find.textContaining('AC\u00a0=\u00a03'), findsOneWidget);
      expect(find.text(QuizZh.supportLabel), findsOneWidget);
      await activate(tester, '2 : 3');
      await activate(tester, QuizZh.submit);
      await activate(tester, QuizZh.next);
      for (var i = 0; i < 2; i++) {
        final field = find.byType(TextFormField).at(i);
        await tester.ensureVisible(field);
        await tester.enterText(field, i == 0 ? '5' : '1');
      }
      await tester.pump();
      await activate(tester, QuizZh.submit);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('radio choice supports keyboard without revealing a grade', (
    tester,
  ) async {
    final router = mountRouter(MemoryQuizHistoryStore(), (_) {});
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    await activate(tester, QuizZh.start);
    final submit = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, QuizZh.submit),
    );
    expect(submit.onPressed, isNull);
    await tester.ensureVisible(find.text('2 : 3'));
    await tester.tap(find.text('2 : 3'));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(find.textContaining(QuizZh.feedback), findsNothing);
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, QuizZh.submit),
          )
          .onPressed,
      isNotNull,
    );
  });
}
