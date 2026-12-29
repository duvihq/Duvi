import 'quiz_models.dart';
import 'quiz_question_source.dart';

typedef DrillItem = ({
  QuizQuestion question,
  int sourceNumber,
  QuizCriterion sourceStep,
  String hint,
});

typedef ScoredQuizStep = ({
  int number,
  QuizQuestion question,
  QuizCriterion step,
  int earned,
  int sequence,
  int nodeMastery,
});

/// A different rubric cannot safely be reconstructed from step scores alone.
List<ScoredQuizStep>? matchedQuizSteps(ScoreRecord record) {
  if (record.difficulty != 'foundation-v1' ||
      record.sequence < 0 ||
      record.sequence > 1000000) {
    return null;
  }
  final originals = const DemoQuizQuestionSource().questions(record.sequence);
  if (record.itemCount != originals.length ||
      record.steps.length != originals.expand((q) => q.criteria).length) {
    return null;
  }

  final matched = <ScoredQuizStep>[];
  final totals = <String, NodeScore>{};
  for (final (index, question) in originals.indexed) {
    final node = question.nodeId;
    final scoreForNode = record.nodes[node];
    if (scoreForNode == null || scoreForNode.maximum <= 0) return null;
    for (final step in question.criteria) {
      final score = record.steps['${question.id}/${step.id}'];
      if (score == null ||
          score.maximum != step.points ||
          (score.earned != 0 && score.earned != step.points)) {
        return null;
      }
      final previous = totals[node] ?? const NodeScore(0, 0);
      totals[node] = NodeScore(
        previous.earned + score.earned,
        previous.maximum + score.maximum,
      );
      matched.add((
        number: index + 1,
        question: question,
        step: step,
        earned: score.earned,
        sequence: record.sequence,
        nodeMastery: scoreForNode.mastery,
      ));
    }
  }
  if (record.nodes.length != totals.length ||
      record.earned != totals.values.fold<int>(0, (n, s) => n + s.earned) ||
      record.maximum != totals.values.fold<int>(0, (n, s) => n + s.maximum)) {
    return null;
  }
  for (final MapEntry(key: id, value: score) in totals.entries) {
    final node = record.nodes[id];
    if (node == null ||
        node.earned != score.earned ||
        node.maximum != score.maximum) {
      return null;
    }
  }

  return List.unmodifiable(matched);
}

/// A supported, perfect record returns an empty set rather than invented gaps.
List<List<DrillItem>>? quizDrillSets(ScoreRecord record) {
  final steps = matchedQuizSteps(record);
  if (steps == null) return null;
  return quizStepVariants(steps.where((item) => item.earned == 0));
}

List<List<DrillItem>> quizStepVariants(Iterable<ScoredQuizStep> selected) {
  final groups = <String, List<ScoredQuizStep>>{};
  for (final item in selected) {
    (groups[item.question.nodeId] ??= []).add(item);
  }
  final nodes = groups.keys.toList()
    ..sort((a, b) {
      final byScore = groups[a]!.first.nodeMastery.compareTo(
        groups[b]!.first.nodeMastery,
      );
      return byScore != 0 ? byScore : a.compareTo(b);
    });
  // Interleave two prompts per affected node. If one criterion remains,
  // vary the numbers a second time rather than mixing in an unrelated step.
  final sets = <List<DrillItem>>[];
  for (
    var offset = 0;
    groups.values.any((s) => offset < s.length);
    offset += 2
  ) {
    final items = <DrillItem>[];
    for (var round = 0; round < 2; round++) {
      for (final node in nodes) {
        final steps = groups[node]!;
        if (offset >= steps.length) continue;
        final index = offset + round < steps.length ? offset + round : offset;
        items.add(_variant(steps[index], round));
      }
    }
    sets.add(List.unmodifiable(items));
  }
  return List.unmodifiable(sets);
}

DrillItem _variant(ScoredQuizStep item, int round) {
  final sequence = item.sequence;
  final n = 3 + (sequence + round * 4) % 8;
  final m = n + 1;
  final scale = round + 2;
  final (prompt, label, expected, hint, explanation) = switch (item.step.id) {
    'ratio' => (
      '在 △ABC 中，AD 平分 ∠BAC，D 在 BC 上。已知 BD : DC = $n : $m，'
          'AB = ${n * scale}。求 AC。',
      'AC 的长度',
      m * scale,
      '先把邻边和对边上的两段按同一顺序配对。',
      'AB : AC = BD : DC = $n : $m。每份是 ${n * scale} / $n = $scale，'
          '所以 AC = $m × $scale = ${m * scale}。',
    ),
    'parts' => (
      '在 △ABC 中，AD 为内角平分线，D 在 BC 上。'
          'AB = ${n * scale}，AC = ${m * scale}。将 DC / BC 写成最简分数，分母是多少？',
      '最简分母',
      n + m,
      '先约简相邻两边的长度比，再看整条 BC 占多少份。',
      'BD : DC = AB : AC = $n : $m，所以 DC / BC = $m / ${n + m}。'
          '两段份数相邻又互质，分母就是 $n + $m = ${n + m}。',
    ),
    'length' => (
      '在 △ABC 中，AD 平分 ∠BAC，D 在 BC 上。'
          'AB : AC = $n : $m，DC = ${m * scale}。求 BC。',
      'BC 的长度',
      (n + m) * scale,
      '先从已知的 DC 反推一份的长度。BC 包含两段。',
      '由角平分线定理，BD : DC = $n : $m。每份 ${m * scale} / $m = $scale，'
          'BC = ($n + $m) × $scale = ${(n + m) * scale}。',
    ),
    'difference' => (
      '两个平面向量满足 a − b = ($n, −$m)，b = (−2, $scale)。求 a 的纵坐标。',
      'a 的纵坐标',
      scale - m,
      '先移项把 a 单独留在等式左侧，再按坐标计算。',
      'a = (a − b) + b，纵坐标是 −$m + $scale = ${scale - m}。',
    ),
    'dot' => (
      '平面向量 u = ($n, −$m)，v = ($scale, 1)。求 u · v。',
      '数量积',
      n * scale - m,
      '横坐标相乘，纵坐标相乘，再把两项相加。',
      'u · v = $n × $scale + (−$m) × 1 = ${n * scale - m}。',
    ),
    'perpendicular' => (
      '平面向量 a = ($n, $scale)，b = ($scale, t)。若 a 与 b 垂直，求 t。',
      't 的值',
      -n,
      '两个非零向量垂直时，数量积满足什么条件？',
      'a · b = $n × $scale + $scale × t = 0。两边同除以 $scale，得 t = −$n。',
    ),
    'x' => (
      '平面向量 u = (−$n, 1)，v = ($m, 2)。求 u + $scale v 的横坐标。',
      '横坐标',
      m * scale - n,
      '先把 v 的横坐标乘以系数，再与 u 的横坐标相加。',
      '横坐标是 −$n + $scale × $m = ${m * scale - n}。',
    ),
    'y' => (
      '平面向量 u = (1, $m)，v = (2, −$n)。求 u + $scale v 的纵坐标。',
      '纵坐标',
      m - n * scale,
      '只看第二个坐标，别漏掉 v 的负号。',
      '纵坐标是 $m + $scale × (−$n) = ${m - n * scale}。',
    ),
    'norm' => (
      '平面向量 w = (−$n, t)，已知 |w|² = ${n * n + m * m}，且 t > 0。求 t。',
      't 的值',
      m,
      '把模的平方写成两个坐标的平方和，再利用正负条件选根。',
      '(−$n)² + t² = ${n * n + m * m}，所以 t² = ${m * m}。'
          '由 t > 0 得 t = $m。',
    ),
    _ => throw StateError('Unsupported foundation criterion.'),
  };
  return (
    question: QuizQuestion(
      id: 'drill-$sequence-${item.step.id}-$round',
      nodeId: item.question.nodeId,
      topic: item.question.topic,
      prompt: prompt,
      criteria: [
        QuizCriterion(
          id: item.step.id,
          label: label,
          points: 1,
          expected: expected,
          explanation: explanation,
        ),
      ],
    ),
    sourceNumber: item.number,
    sourceStep: item.step,
    hint: hint,
  );
}
