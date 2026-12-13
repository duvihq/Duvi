import 'package:duvi_client/features/quiz/quiz_widgets.dart';
import 'package:duvi_client/l10n/lesson_zh.dart';
import 'package:duvi_client/l10n/math_zh.dart';
import 'package:duvi_client/l10n/paper_zh.dart';
import 'package:duvi_client/l10n/reference_zh.dart';
import 'package:duvi_client/ui/study_text.dart';
import 'package:flutter/services.dart';
import 'package:flutter_math_fork/flutter_math.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'fraction speech distinguishes compound operands from outside terms',
    () {
      expect(speakMathZh(r'\frac{1+2}{3}'), '分母3，分子1加2，分数结束');
      expect(speakMathZh(r'\frac{1}{3}+2'), '三分之一加2');
      expect(speakMathZh(r'\frac{1}{2+3}'), '分母2加3，分子1，分数结束');
      expect(speakMathZh(r'\frac{\frac{1}{2}}{3}'), '分母3，分子二分之一，分数结束');
    },
  );

  test('unbraced TeX arguments consume one token', () {
    expect(speakMathZh(r'\frac12'), '二分之一');
    expect(speakMathZh(r'\frac ab'), 'b分之a');
    expect(speakMathZh(r'\frac1{23}'), '23分之一');
    expect(speakMathZh(r'\frac{12}{34}'), '34分之12');
    expect(speakMathZh(r'x^12'), 'x的 1 次方2');
  });

  test('TeX operators are spoken without exposing command names', () {
    expect(speakMathZh(r'a\cdot b'), 'a乘b');
    for (final operator in [r'\le', r'\leq']) {
      expect(speakMathZh('x$operator 2'), 'x小于等于2');
    }
    for (final operator in [r'\ge', r'\geq']) {
      expect(speakMathZh('x$operator 2'), 'x大于等于2');
    }
    expect(speakMathZh(r'\displaystyle x\!+1'), 'x加1');
  });

  testWidgets('rendered equations speak as one labeled Chinese formula', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Equation(LessonZh.formula.first),
              const StudyText(
                r'单位向量 $\vec{u} = \frac{\overrightarrow{AB}}{|\overrightarrow{AB}|}$',
              ),
            ],
          ),
        ),
      ),
    );
    for (final label in ['AB不等于AC推出D不等于M', '向量 u 等于向量 AB的模分之向量 AB']) {
      final node = tester.getSemantics(find.bySemanticsLabel(label));
      expect(node, matchesSemantics(label: label));
      expect(node.hasChildren, isFalse);
    }
    expect(find.bySemanticsLabel(RegExp(r'[\uE000-\uF8FF]')), findsNothing);
    semantics.dispose();
  });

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
}
