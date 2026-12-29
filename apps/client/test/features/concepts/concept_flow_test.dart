import 'dart:convert';

import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/concepts/concept_notes.dart';
import 'package:duvi_client/features/concepts/concept_screen.dart';
import 'package:duvi_client/features/concepts/l10n/concept_zh.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  testWidgets(
    'planner to lookup, self-check and prerequisites, back preserves the draft',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1000);
      addTearDown(tester.view.reset);
      final store = await LearningProgress.open();
      final app = ProviderContainer(
        overrides: [progressProvider.overrideWithValue(store)],
      );
      addTearDown(app.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(container: app, child: const DuviApp()),
      );
      await tester.pumpAndSettle();
      final before = app.read(studyProvider);
      final points = app.read(plannerProvider).rewards.xp;
      await _tap(tester, find.text(ConceptZh.title));
      expect(find.text(ConceptZh.count(conceptNotes.length)), findsOneWidget);
      final field = find.byType(TextField);
      final input = tester.widget<TextField>(field);
      expect(input.enableIMEPersonalizedLearning, isFalse);
      expect(input.autofillHints, isNull);
      expect(input.enableSuggestions, isFalse);
      await tester.enterText(field, 'xyz-fake-query');
      await tester.pumpAndSettle();
      expect(find.text(ConceptZh.none), findsOneWidget);
      await _tap(tester, find.text(ConceptZh.browse));
      expect(find.text(ConceptZh.count(conceptNotes.length)), findsOneWidget);

      final note = noteForSlug('math-linear-functions')!;
      final term = note.aliases.last;
      await tester.enterText(field, term);
      await tester.pumpAndSettle();
      await _tap(tester, find.text(note.title));
      expect(find.text(note.example), findsOneWidget);
      final wrong = note.choices.first;
      await _tap(tester, find.text(wrong.label));
      expect(find.text(wrong.feedback), findsOneWidget);
      final first = noteForNode(note.prerequisites.single)!;
      final second = noteForNode(first.prerequisites.single)!;
      await _tap(tester, find.text(first.title));
      expect(find.text(first.question), findsOneWidget);
      await _tap(tester, find.text(second.title));
      expect(find.text(second.question), findsOneWidget);
      expect(find.text(ConceptZh.prerequisite), findsNothing);
      for (var i = 0; i < 2; i++) {
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      expect(find.text(wrong.feedback), findsOneWidget);
      await _tap(tester, find.text(ConceptZh.retry));
      final correct = note.choices[note.correct];
      await _tap(tester, find.text(correct.label));
      expect(find.text(correct.feedback), findsOneWidget);
      expect(
        find.text(ConceptZh.checkChoice(ConceptZh.correct, correct.label)),
        findsOneWidget,
      );
      await _tap(tester, find.text(ConceptZh.again));
      expect(find.text(correct.feedback), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.text, term);
      await _tap(tester, find.byTooltip(ConceptZh.clear));
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(app.read(plannerProvider).rewards.xp, points);
      expect(app.read(studyProvider).spent, before.spent);
      expect(app.read(studyProvider).percent, before.percent);
      await store.flush();
      final preferences = await SharedPreferences.getInstance();
      final saved = jsonEncode({
        for (final key in preferences.getKeys()) key: preferences.get(key),
      });
      for (final value in [term, note.slug, wrong.label, 'xyz-fake-query']) {
        expect(saved, isNot(contains(value)));
      }
      await _tap(tester, find.text(ConceptZh.title));
      expect(tester.widget<TextField>(field).controller!.text, isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'narrow large-text cards keep distinct immediate feedback for every choice',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.reset);
      for (final note in conceptNotes) {
        await tester.pumpWidget(
          MaterialApp(
            theme: studioTheme(),
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 800),
                textScaler: TextScaler.linear(2),
              ),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: ConceptScreen(note.slug, key: ValueKey(note.slug)),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final screen = find.byType(ConceptScreen);
        final list = find
            .descendant(of: screen, matching: find.byType(Scrollable))
            .first;
        for (final (index, choice) in note.choices.indexed) {
          final button = find.text(choice.label);
          if (button.evaluate().isEmpty) {
            await tester.scrollUntilVisible(button, 300, scrollable: list);
          }
          await _tap(tester, button);
          expect(find.text(choice.feedback), findsOneWidget);
          final correct = index == note.correct;
          final status = correct ? ConceptZh.correct : ConceptZh.incorrect;
          expect(
            find.text(ConceptZh.checkChoice(status, choice.label)),
            findsOneWidget,
          );
          await _tap(
            tester,
            find.text(correct ? ConceptZh.again : ConceptZh.retry),
          );
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'an unavailable deep link offers the index without echoing input',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/concepts/unrecognized-fixture',
        routes: [
          GoRoute(path: '/concepts', builder: (_, _) => const ConceptLibrary()),
          GoRoute(
            path: '/concepts/:slug',
            builder: (_, state) => ConceptScreen(state.pathParameters['slug']!),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(theme: studioTheme(), routerConfig: router),
      );
      await tester.pumpAndSettle();
      expect(find.text(ConceptZh.unavailable), findsOneWidget);
      expect(find.textContaining('unrecognized-fixture'), findsNothing);
      await _tap(tester, find.text(ConceptZh.back));
      expect(find.byType(ConceptLibrary), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
