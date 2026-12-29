import 'package:duvi_client/app.dart';
import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/lesson/lesson.dart';
import 'package:duvi_client/features/lesson/solids.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/l10n/lesson_zh.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Paper homework({bool sample = false}) => Paper(PaperSource.homework, const [
  Entry('复数 z = 1 + 2i，求其模。', 'sensitive step', Mark.correct),
  Entry('', '', Mark.unknown),
  Entry('写出 z 的共轭复数。', '', Mark.unknown),
  Entry('求函数的单调区间。', '', Mark.wrong),
], isSample: sample);

Future<void> tap(WidgetTester t, Finder target) async {
  await t.ensureVisible(target);
  await t.pumpAndSettle();
  await t.tap(target);
  await t.pumpAndSettle();
}

bool selected(WidgetTester t, Chapter chapter) =>
    t.widget<ChoiceChip>(find.byType(ChoiceChip).at(chapter.index)).selected;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(SharedPreferences.resetStatic);

  testWidgets('homework opens a chapter suggestion without changing the plan', (
    t,
  ) async {
    final app = ProviderContainer();
    addTearDown(app.dispose);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(1200, 960);
    addTearDown(t.view.reset);
    final actions = app.read(studyProvider.notifier)..record(homework());
    await actions.settled;
    final before = app.read(studyProvider);
    await t.pumpWidget(
      UncontrolledProviderScope(container: app, child: const DuviApp()),
    );
    await t.pumpAndSettle();
    await tap(t, find.text(Zh.chapter(Chapter.vectors)));
    expect(find.byType(School), findsOneWidget);
    expect(selected(t, Chapter.complex), isTrue);
    expect(app.read(studyProvider), same(before));
    expect(find.textContaining('第 1、3 项'), findsOneWidget);
    expect(find.textContaining('sensitive step'), findsNothing);
    expect(find.textContaining('1 + 2i'), findsNothing);
    await tap(t, find.text(LessonZh.chapter));
    expect(app.read(studyProvider).chapter, Chapter.complex);
    expect(app.read(studyProvider).plan.last.nodeId, Chapter.solids.firstNode);
    expect(app.read(studyProvider).spent, 0);
    await tap(t, find.textContaining('开始预习'));
    expect(find.byType(Solids), findsOneWidget);
    final question = LessonZh.selfCheck[Chapter.solids.index];
    await tap(t, find.text(question.$1));
    expect(find.text(question.$2), findsOneWidget);
    await tap(t, find.text(LessonZh.finish));
    expect(app.read(studyProvider).spent, StudyTask.preview.minutes);
    expect(app.read(studyProvider).completed, {StudyTask.preview});
    expect(find.text(Zh.chapter(Chapter.complex)), findsOneWidget);
  });

  testWidgets(
    'a previous confirmation wins and a correction can be cancelled',
    (t) async {
      final app = ProviderContainer();
      addTearDown(app.dispose);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      addTearDown(t.view.reset);
      final actions = app.read(studyProvider.notifier)
        ..confirm(Chapter.sets)
        ..record(homework());
      await actions.settled;
      await t.pumpWidget(
        UncontrolledProviderScope(
          container: app,
          child: MaterialApp(theme: studioTheme(), home: const School()),
        ),
      );
      await t.pumpAndSettle();
      expect(selected(t, Chapter.sets), isTrue);
      await tap(t, find.textContaining('先看第 7 章'));
      expect(selected(t, Chapter.complex), isTrue);
      expect(app.read(studyProvider).chapter, Chapter.sets);
      await tap(t, find.byType(ChoiceChip).last);
      expect(app.read(studyProvider).chapter, Chapter.sets);
      actions.reset();
      await t.pumpAndSettle();
      expect(find.textContaining('第 1、3 项'), findsNothing);
      expect(selected(t, Chapter.sets), isTrue);
      await tap(t, find.byType(ChoiceChip).last);
      await tap(t, find.text(LessonZh.chapter));
      expect(find.text(LessonZh.finishBook), findsOneWidget);
      expect(find.textContaining('开始本章复习'), findsOneWidget);
      expect(find.textContaining('开始预习'), findsNothing);
      expect(
        app.read(studyProvider).plan.last.nodeId,
        Chapter.probability.firstNode,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('a narrow, enlarged view can browse without a scheduled slot', (
    t,
  ) async {
    final app = ProviderContainer();
    addTearDown(app.dispose);
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(320, 760);
    addTearDown(t.view.reset);
    final actions = app.read(studyProvider.notifier)
      ..adjust(15)
      ..confirm(Chapter.exponents)
      ..record(homework(sample: true));
    await actions.settled;
    await t.pumpWidget(
      UncontrolledProviderScope(
        container: app,
        child: MaterialApp(
          theme: studioTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: child!,
            ),
          ),
          home: const School(),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(app.read(studyProvider).cost(StudyTask.preview), 0);
    expect(find.textContaining('本机比对'), findsNothing);
    await t.scrollUntilVisible(
      find.text(LessonZh.backToPlan),
      440,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    expect(find.textContaining('开始预习'), findsNothing);
    expect(find.text(LessonZh.backToPlan), findsOneWidget);
    final exercise = LessonZh.selfCheck[Chapter.trigonometry.index];
    await tap(t, find.text(exercise.$1));
    expect(find.text(exercise.$2), findsOneWidget);
    expect(app.read(studyProvider).spent, 0);
    expect(app.read(studyProvider).completed, isEmpty);

    actions.record(homework());
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.textContaining('先看第 7 章'),
      -440,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    expect(find.textContaining('先看第 7 章'), findsOneWidget);
    await tap(t, find.textContaining('先看第 7 章'));
    expect(selected(t, Chapter.complex), isTrue);
    expect(app.read(studyProvider).chapter, Chapter.exponents);
    actions.record(
      Paper(PaperSource.homework, const [Entry('只有一道向量题。', '', Mark.unknown)]),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('至少两题且过半'), findsOneWidget);
    expect(find.textContaining('先看第 7 章'), findsNothing);
    expect(selected(t, Chapter.exponents), isTrue);
    expect(t.takeException(), isNull);
  });
}
