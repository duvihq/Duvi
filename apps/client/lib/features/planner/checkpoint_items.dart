import '../quiz/quiz_models.dart';

const checkpointVariants = 9;

typedef CheckpointItem = ({QuizQuestion question, String lessonId});

CheckpointItem checkpointItem(String gateId, int variant) {
  RangeError.checkValueInInterval(variant, 0, checkpointVariants - 1);
  final n = 3 + variant;
  final a = n + 1;
  final b = n + 3;
  final candidate = n.isOdd ? n : a;

  QuizCriterion step(String id, String label, int answer, String explanation) =>
      QuizCriterion(
        id: id,
        label: label,
        points: 1,
        expected: answer,
        explanation: explanation,
      );

  CheckpointItem item(
    String node,
    String lesson,
    String topic,
    String prompt,
    QuizCriterion first,
    QuizCriterion second,
  ) => (
    lessonId: lesson,
    question: QuizQuestion(
      id: 'checkpoint-$gateId-$variant',
      nodeId: node,
      topic: topic,
      prompt: prompt,
      criteria: List.unmodifiable([first, second]),
    ),
  );

  const vectors = 'math.vectors.operations';
  const distribution = 'math.algebra.distributive_property';
  const rational = 'math.algebra.rational_expressions';
  return switch (gateId) {
    'g1' => item(
      distribution,
      'polynomials',
      '整式展开',
      '一个长方形的两条邻边长分别为 x + $n 和 x + $b。将面积写成 x² + ax + b。',
      step(
        'linear',
        '一次项系数 a',
        n + b,
        '两块长条的面积之和是 ($n + $b)x，所以 a = ${n + b}。',
      ),
      step('constant', '常数项 b', n * b, '剩下的小长方形面积为 $n × $b = ${n * b}。'),
    ),
    'g2' => item(
      distribution,
      'polynomials',
      '因式分解',
      '把 x² − ${n + b}x + ${n * b} 分解为 (x − a)(x − b)，其中 0 < a < b。',
      step(
        'small',
        '较小的数 a',
        n,
        '展开可知 a + b = ${n + b}，ab = ${n * b}。满足两式的较小数是 $n。',
      ),
      step(
        'large',
        '较大的数 b',
        b,
        '用和减去较小数得 b = ${n + b} − $n = $b。再验算 $n × $b = ${n * b}。',
      ),
    ),
    'g3' => item(
      rational,
      'fractions',
      '分式的取值范围',
      '考虑分式 (x² − ${n * n}) / (x − $n)。先看原式的分母，再约分求值。',
      step('excluded', 'x 不能等于几？', n, '原分母 x − $n 不能为 0，约分后也要保留 x ≠ $n。'),
      step(
        'value',
        '当 x = $a 时，原式的值',
        a + n,
        '分子为 (x − $n)(x + $n)。约分后代入得到 $a + $n = ${a + n}。',
      ),
    ),
    'g4' => item(
      'math.algebra.linear_equations',
      'fractions',
      '分式方程验根',
      '解方程 1 / (x − $n) = ${n + candidate} / (x² − ${n * n})。两边同乘原式的最简公分母，再检验。',
      step(
        'candidate',
        '所得整式方程的根',
        candidate,
        '同乘 (x − $n)(x + $n) 后得到 x + $n = ${n + candidate}，候选根为 $candidate。',
      ),
      candidate == n
          ? step(
              'roots',
              '原方程有几个解？',
              0,
              '当 x = $n 时原分母为 0。唯一的候选根是增根，原方程有 0 个解。',
            )
          : step(
              'roots',
              '原方程有几个解？',
              1,
              '当 x = $candidate 时，原分母均不为 0，两边都等于 1。原方程有 1 个解。',
            ),
    ),
    'g5' => item(
      rational,
      'fractions',
      '裂项相消',
      n == 3
          ? '把 1/(1×2) + 1/(2×3) + 1/(3×4) 写成最简正分数 a/b。'
          : '把 1/(1×2) + 1/(2×3) + … + 1/($n×$a) 写成最简正分数 a/b。',
      step(
        'numerator',
        '分子 a',
        n,
        '每一项 1/[k(k + 1)] 都等于 1/k − 1/(k + 1)。相消后是 1 − 1/$a = $n/$a。',
      ),
      step('denominator', '分母 b', a, '最后保留下来的分母是 $a。相邻整数 $n 和 $a 互质，无需再约分。'),
    ),
    'hg1' => item(
      vectors,
      'vectors',
      '向量的线性运算',
      '已知向量 a = ($n, 1)，b = (−1, $b)。求向量 2a − b 的坐标。',
      step('x', '横坐标', 2 * n + 1, '横坐标为 2 × $n − (−1) = ${2 * n + 1}。'),
      step('y', '纵坐标', 2 - b, '纵坐标为 2 × 1 − $b = ${2 - b}。'),
    ),
    'hg2' => item(
      'math.geometry.angle_bisector',
      'bisector',
      '角平分线与中线',
      '在 △ABC 中，AB = ${2 * n}，AC = ${2 * a}，BC = ${n + a}。内角平分线 AD 交 BC 于 D。',
      step(
        'bd',
        '线段 BD 的长度',
        n,
        'BD : DC = AB : AC = $n : $a。两段和为 ${n + a}，所以 BD = $n。',
      ),
      step('dc', '线段 DC 的长度', a, 'DC = ${n + a} − $n = $a。邻边不等，D 不是中点。'),
    ),
    'hg3' => item(
      vectors,
      'vectors',
      '从点到向量',
      '在平面直角坐标系中，A(1, $n)，B($a, 1)，C(2, ${n + 2})。记向量 AB 为 u，向量 AC 为 v。',
      step(
        'norm',
        'u 的模长的平方',
        n * n + (n - 1) * (n - 1),
        '终点坐标减起点坐标，得 u = ($n, ${1 - n})，所以 |u|² = $n² + (${1 - n})² = ${n * n + (n - 1) * (n - 1)}。',
      ),
      step(
        'dot',
        '数量积 u · v',
        2 - n,
        'v = (1, 2)，所以 u · v = $n × 1 + (${1 - n}) × 2 = ${2 - n}。',
      ),
    ),
    'hg4' => item(
      vectors,
      'vectors',
      '中点与数量积',
      'M 是线段 AB 的中点，AB = ${2 * n}，PM = $a。用中点将向量 PA 和 PB 分解。',
      step(
        'radius',
        '线段 AM 的长度平方',
        n * n,
        'AM = AB / 2 = $n，所以 AM² = ${n * n}。',
      ),
      step(
        'dot',
        '向量 PA 与 PB 的数量积',
        2 * n + 1,
        '向量 MA 与 MB 互为相反向量。展开后交叉项抵消，得到 PM² − AM² = ${a * a} − ${n * n} = ${2 * n + 1}。',
      ),
    ),
    'hg5' => item(
      vectors,
      'vectors',
      '共线条件',
      'O、A、B 三点不共线，P 在直线 AB 上。用向量表示 OP = (x + 1)OA + (2x − ${3 * n})OB。',
      step(
        'sum',
        '向量 OA 和 OB 的系数之和',
        1,
        '可写成 OP = OA + t(OB − OA) = (1 − t)OA + t OB。两个系数之和是 1。',
      ),
      step(
        'parameter',
        '实数 x 的值',
        n,
        '令 x + 1 + 2x − ${3 * n} = 1，解得 x = $n。P 可在线段的延长线上。',
      ),
    ),
    _ => throw ArgumentError.value(gateId, 'gateId'),
  };
}
