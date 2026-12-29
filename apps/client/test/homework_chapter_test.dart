import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/lesson/homework_chapter.dart';
import 'package:flutter_test/flutter_test.dart';

Paper sheet(
  List<String> prompts, {
  PaperSource source = PaperSource.homework,
  bool sample = false,
}) => Paper(source, [
  for (final prompt in prompts) Entry(prompt, '学生提到了向量', Mark.unknown),
], isSample: sample);

void main() {
  const examples = <Chapter, List<String>>{
    Chapter.sets: ['写出集合 A 的子集。', '求 A 和 B 的交集。'],
    Chapter.logicAndInequalities: ['解一元二次不等式。', '画出二次函数的图象。'],
    Chapter.functions: ['比较两个函数的定义域。', '求函数的单调区间。'],
    Chapter.exponents: ['已知指数函数的值域。', '画出对数函数的图象。'],
    Chapter.trigonometry: ['三角函数的定义域是什么？', '已知 sin x，求 cos x。'],
    Chapter.vectors: ['根据平面向量求数量积。', '用平行四边形法则表示向量和。'],
    Chapter.complex: ['在复平面标点。', '复数 z 的实部是多少？'],
    Chapter.solids: ['求圆柱的表面积。', '棱柱有几个侧面？'],
    Chapter.statistics: ['分层随机抽样如何编号？', '这组数据的中位数是多少？'],
    Chapter.probability: ['求反面朝上的概率。', '这两个事件是互斥事件吗？'],
  };

  test('every chapter has two independent cues and an existing local node', () {
    expect(examples.keys.toSet(), Chapter.values.toSet());
    for (final MapEntry(key: chapter, value: prompts) in examples.entries) {
      final result = chapterEvidence(sheet([...prompts, '一元一次方程']))!;
      expect(result.suggestion, chapter, reason: chapter.name);
      expect(result.rows[chapter], [1, 2]);
      expect(result.distinctPrompts, 3);
      expect(result.suggestion?.firstNode, isNotEmpty);
      expect(() => result.rows[chapter]!.add(9), throwsUnsupportedError);
      expect(() => result.rows.clear(), throwsUnsupportedError);
    }
  });

  test('no inference on examples, practice, exams, steps or grading marks', () {
    final vector = examples[Chapter.vectors]!;
    expect(chapterEvidence(null), isNull);
    expect(chapterEvidence(sheet(vector, sample: true)), isNull);
    for (final source in [PaperSource.exam, PaperSource.practice]) {
      expect(chapterEvidence(sheet(vector, source: source)), isNull);
    }
    final blank = chapterEvidence(
      Paper(PaperSource.homework, const [
        Entry('', '向量', Mark.correct),
        Entry(' ', '另一个向量', Mark.wrong),
      ]),
    )!;
    expect(blank.suggestion, isNull);
    expect(blank.distinctPrompts, 0);
    expect(chapterEvidence(sheet(['题目一', '题目二']))?.rows, isEmpty);
  });

  test(
    'the recommended chapter requires two distinct prompts and a majority',
    () {
      final a = examples[Chapter.vectors]!;
      final b = examples[Chapter.probability]!;
      for (final prompts in [
        a.take(1).toList(),
        ['第1题：${a.first}', '2、${a.first}', '3. ${a.first}？'],
        [a.first, '  ${a.first} ', a.first.replaceFirst('平面', '平 面')],
        [...a, ...b],
        [...a, '无关甲', '无关乙'],
        [...a, b.first, '向量与概率的综合问题'],
        ['log(x) + sin(x)', '向量与复数的综合题', '不等式与集合'],
        ['空间向量的坐标', '求空间向量的数量积', '随机变量的概率'],
      ]) {
        expect(
          chapterEvidence(sheet(prompts))?.suggestion,
          isNull,
          reason: '$prompts',
        );
      }
    },
  );

  test('deduplication preserves original row references and avoids name collisions', () {
    final result = chapterEvidence(
      sheet(['', '求 sin x', ' 求sin x ', '求正弦函数的定义域', 'logic']),
    )!;
    expect(result.suggestion, Chapter.trigonometry);
    expect(result.rows, {
      Chapter.trigonometry: [2, 4],
    });
    expect(result.distinctPrompts, 3);
    final logarithms = chapterEvidence(
      sheet([r'解 \log_2(x)=3', '求 ln(x) 的定义域']),
    )!;
    expect(logarithms.suggestion, Chapter.exponents);
    final angles = chapterEvidence(sheet(['求 sinα', '求 cosβ']))!;
    expect(angles.suggestion, Chapter.trigonometry);
  });
}
