import 'package:duvi_client/features/quiz/quiz_widgets.dart';
import 'package:duvi_client/l10n/lesson_zh.dart';
import 'package:duvi_client/l10n/paper_zh.dart';
import 'package:duvi_client/l10n/reference_zh.dart';
import 'package:duvi_client/ui/study_text.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('top-level comma keeps a literal set separate from bare math', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: StudyText(r'\frac{1}{2}, A={1,2}')),
      ),
    );
    expect(find.textContaining('A={1,2}', findRichText: true), findsWidgets);
    expect(
      tester.widget<Equation>(find.byType(Equation)).source,
      r'\frac{1}{2}',
    );
  });
  testWidgets('handout selection and source copying preserve inline math', (
    tester,
  ) async {
    String? copied;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map<Object?, Object?>)['text'] as String;
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              StudyText.selectable('Question 1'),
              StudyText.selectable(r'Answer: $\frac{2}{3}$'),
              StudyText.selectable(r'Angle: \angle BAC'),
            ],
          ),
        ),
      ),
    );
    expect(find.byType(SelectableText), findsOneWidget);
    expect(find.text(GuideZh.copy), findsNWidgets(2));
    await tester.tap(find.text(GuideZh.copy).first);
    await tester.pump();
    expect(copied, r'Answer: $\frac{2}{3}$');
    await tester.tap(find.text(GuideZh.copy).last);
    await tester.pump();
    expect(copied, r'Angle: \angle BAC');
    expect(
      find.ancestor(
        of: find.byType(Math),
        matching: find.byType(SelectionArea),
      ),
      findsOneWidget,
    );
  });
  testWidgets('commas inside a bare set stay inside a single formula', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: StudyText(r'集合 \left\{1,2,3\right\} 中')),
      ),
    );
    expect(find.byType(Math), findsOneWidget);
    expect(find.text(PaperZh.formulaError), findsNothing);
  });
  testWidgets('mixed math and long lesson formulas fit narrow reading panes', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: SizedBox(
              width: 230,
              child: ListView(
                scrollCacheExtent: const ScrollCacheExtent.pixels(2000),
                children: [
                  const StudyText(PaperZh.samplePrompt),
                  const StudyText(r'“因此 $\frac{BD}{DC}=\frac{3}{5}$。”'),
                  const QuizHeading(r'求 \(\angle BAC\)'),
                  const QuizProse(r'得 \[\sqrt{9}=3\]'),
                  for (final formula in LessonZh.formula) Equation(formula),
                  const Equation(LessonZh.vectorFormula),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.byType(Math, skipOffstage: false), findsNWidgets(6));
    expect(find.text('求 ∠BAC'), findsOneWidget);
    expect(find.text(PaperZh.formulaError, skipOffstage: false), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bad math does not expose commands or lose surrounding prose', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: StudyText(r'先检查 $\frac{$ 再提交。'))),
    );
    expect(find.text(PaperZh.formulaError), findsOneWidget);
    expect(find.textContaining('再提交', findRichText: true), findsWidgets);
    expect(find.textContaining(r'\frac', findRichText: true), findsNothing);
  });

  testWidgets('short lesson formulas stay on a single narrow line', (
    tester,
  ) async {
    final examples = [
      (LessonZh.text.first, 'BM\u00a0=\u00a0MC'),
      (LessonZh.method, 'BD\u00a0:\u00a0DC\u00a0=\u00a0AB\u00a0:\u00a0AC'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 302,
            child: Column(
              children: [for (final (text, _) in examples) StudyText(text)],
            ),
          ),
        ),
      ),
    );
    for (final (text, formula) in examples) {
      final start = text.indexOf(formula);
      expect(start, greaterThanOrEqualTo(0));
      final paragraph = tester.renderObject<RenderParagraph>(find.text(text));
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: start + formula.length),
      );
      expect(boxes.map((box) => box.top).toSet(), hasLength(1));
    }
  });
}
