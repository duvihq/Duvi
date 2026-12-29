import 'video_catalog.dart';
import 'video_models.dart';

typedef TransferStep = ({String label, int expected, String explanation});
typedef TransferExample = ({
  String prompt,
  TransferStep first,
  TransferStep second,
});
typedef TransferPractice = ({String focus, List<TransferExample> examples});

int? transferInteger(String text) {
  final raw = text.trim().replaceAll('−', '-');
  if (!RegExp(r'^[+-]?[0-9]{1,6}$').hasMatch(raw)) return null;
  return int.tryParse(raw, radix: 10);
}

/// These distractors and worked examples belong only to this local catalog.
/// A matching ID alone is insufficient for a changed exercise or new choices.
TransferPractice? transferPractice(ChapterExercise exercise, int? selected) {
  if (selected == null ||
      selected < 0 ||
      selected >= exercise.choices.length ||
      selected == exercise.correctIndex ||
      !initialVideoCatalog().any((l) => l.exercises.contains(exercise))) {
    return null;
  }
  final (focus, make) = switch ((exercise.id, selected)) {
    ('vec-q1', 1) => ('模长相乘后，还要乘夹角的余弦。', _angle),
    ('vec-q1', 2) => ('数量积用余弦，注意不要和正弦混用。', _angle),
    ('vec-q1', 3) => ('先看夹角是锐角还是钝角，再判断数量积的正负。', _angle),
    ('vec-q2', 1) => ('列出数量积等于零的式子，移项时留意符号。', _perpendicular),
    ('vec-q2', 2) => ('先把纵坐标相乘，再看未知数的系数。', _perpendicular),
    ('vec-q2', 3) => ('垂直时数量积为零。检查系数和移项后的符号。', _perpendicular),
    ('poly-q1', 1) => ('常数项为正时，两数同号。再看一次项的符号。', _factor),
    ('poly-q1', 2) => ('两数的积要等于常数项，和也要等于一次项系数。', _factor),
    ('poly-q1', 3) => ('先用常数项的正负判断两数是否同号。', _factor),
    ('frac-q1', 1) => ('原分母的负根也要排除，即使对应因式可以约去。', _domain),
    ('frac-q1', 2) => ('原分母的正根也要排除，即使对应因式可以约去。', _domain),
    ('frac-q1', 3) => ('分式有意义的条件是原分母不为零。', _domain),
    ('bis-q1', 1) => ('角平分线不一定平分对边。先比较两条邻边。', _bisector),
    ('bis-q1', 2) => ('BD 对应 AB，DC 对应 AC。先按这个顺序写比例。', _bisector),
    ('bis-q1', 3) => ('用整条底边的长度除以总份数，先求出每份的长度。', _bisector),
    _ => (null, null),
  };
  if (focus == null || make == null) return null;
  return (
    focus: focus,
    examples: List.unmodifiable([
      for (var i = 0; i < 3; i++) make((selected - 1 + i) % 3),
    ]),
  );
}

TransferExample _angle(int index) {
  final a = 4 + 2 * index;
  final b = 3 + index;
  final product = a * b;
  final (degrees, sign) = index == 1 ? (120, -1) : (60, 1);
  final dot = sign * product ~/ 2;
  return (
    prompt: '向量 a、b 的模分别为 $a、$b，夹角是 $degrees°。求数量积 a · b。',
    first: (
      label: '两向量模长的积',
      expected: product,
      explanation: '|a| × |b| = $a × $b = $product。',
    ),
    second: (
      label: '数量积',
      expected: dot,
      explanation:
          'cos $degrees° = $sign/2，所以 a · b = $product × ($sign/2) = $dot。',
    ),
  );
}

TransferExample _perpendicular(int index) {
  final a = index + 2;
  final b = index + 3;
  final c = index == 1 ? -a : a;
  final product = b * c;
  final m = -product ~/ a;
  return (
    prompt: '向量 a = ($a, $b) 和 b = (m, $c) 垂直。求 m。',
    first: (
      label: '两个纵坐标的积',
      expected: product,
      explanation: '$b × ($c) = $product。',
    ),
    second: (
      label: 'm 的值',
      expected: m,
      explanation: '数量积为 0，所以 ${a}m + ($product) = 0。移项后除以 $a，得 m = $m。',
    ),
  );
}

TransferExample _factor(int index) {
  final (p, q) = const [(-5, -2), (-7, 3), (4, 9)][index];
  final sum = p + q;
  final product = p * q;
  String signed(int n) => n < 0 ? '− ${n.abs()}' : '+ $n';
  return (
    prompt:
        '把 x² ${signed(sum)}x ${signed(product)} 写成 (x + p)(x + q)，其中 p < q。',
    first: (
      label: '较小的数 p',
      expected: p,
      explanation: '找积为 $product、和为 $sum 的两个整数。($p) × ($q) = $product。',
    ),
    second: (
      label: '较大的数 q',
      expected: q,
      explanation: '($p) + ($q) = $sum。按从小到大排列得 p = $p，q = $q。',
    ),
  );
}

TransferExample _domain(int index) {
  final a = 2 + index;
  final b = 4 + index;
  final top = index == 1 ? 'x − $a' : 'x + $b';
  return (
    prompt: '分式 ($top) / [(x − $a)(x + $b)] 有意义时，x 不能取哪两个值？',
    first: (
      label: '不能取的负数',
      expected: -b,
      explanation: '令 x + $b = 0，得到 x = −$b。原分母为零，必须排除。',
    ),
    second: (
      label: '不能取的正数',
      expected: a,
      explanation: '令 x − $a = 0，得到 x = $a。约分不能改变原式的取值范围。',
    ),
  );
}

TransferExample _bisector(int index) {
  final (a, b) = const [(2, 3), (5, 3), (4, 5)][index];
  final total = a + b;
  final base = 2 * total;
  return (
    prompt:
        '在 △ABC 中，AD 平分 ∠BAC，D 在 BC 上。已知 AB = ${3 * a}，AC = ${3 * b}，BC = $base，求 BD。',
    first: (
      label: '最简比下 BC 的总份数',
      expected: total,
      explanation: 'BD : DC = AB : AC = $a : $b，共 $a + $b = $total 份。',
    ),
    second: (
      label: 'BD 的长度',
      expected: a * 2,
      explanation: '每份长 $base / $total = 2。BD 占 $a 份，长为 2 × $a = ${2 * a}。',
    ),
  );
}
