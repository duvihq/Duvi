import '../planner/planner_models.dart';
import 'l10n/video_zh.dart';
import 'video_models.dart';
import 'video_scripts.dart';

List<VideoLesson> initialVideoCatalog() => const [
  VideoLesson(
    id: 'vectors',
    chapterLabel: '第 6 章 · 平面向量及其应用',
    title: '平面向量线性运算与数量积',
    sourceStyle: VideoZh.original,
    version: 1,
    depth: VideoDepth.foundation,
    animationKind: ConceptAnimationKind.vectors,
    scenes: [
      VideoScene(
        title: '01 · 向量概念与平行四边形法则',
        narration: '向量既有大小又有方向。相加时，把第二个箭头的尾部平移到第一个箭头的头部。连接起点和终点就得到和向量。',
        formula: r'\vec{a} + \vec{b} = \vec{OC}',
        durationSeconds: 95,
        animationStep: 1,
      ),
      VideoScene(
        title: '02 · 坐标正交分解',
        narration: '建立直角坐标系后，向量加减与数乘直接转化为横纵坐标的代数运算，避免画图误差。',
        formula:
            r'\vec{a} = (x_1, y_1),\; \vec{a}\cdot\vec{b} = x_1 x_2 + y_1 y_2',
        durationSeconds: 110,
        animationStep: 2,
      ),
      VideoScene(
        title: '03 · 数量积与夹角几何意义',
        narration: '数量积等于模长乘积再乘夹角余弦，可用来秒判垂直关系与投影长度。',
        formula: r'\vec{a}\cdot\vec{b} = |\vec{a}||\vec{b}|\cos\theta',
        durationSeconds: 105,
        animationStep: 3,
      ),
    ],
    techniques: [
      '几何法与建系坐标法双轨并行：图形规则优先建系，对称动点优先中点转化。',
      '求模长先平方：把 |a - b| 转化为 √(|a|² - 2a·b + |b|²)。',
      '将非零向量除以它的模长，方向不变，长度变成 1。',
    ],
    pitfalls: [
      '向量夹角必须共起点！三角形内角若首尾相接，夹角是外角 180° - θ。',
      '数量积满足交换律与分配律，但不满足结合律 (a·b)c ≠ a(b·c)。',
    ],
    exercises: [
      ChapterExercise(
        id: 'vec-q1',
        prompt: r'已知 $|\vec{a}|=2, |\vec{b}|=3$，且两向量夹角为 $60^\circ$，则 $\vec{a}\cdot\vec{b}$ 等于多少？',
        choices: ['3', '6', '3√3', '-3'],
        correctIndex: 0,
        explanation: r'直接套用数量积定义：$\vec{a}\cdot\vec{b}=|\vec{a}||\vec{b}|\cos 60^\circ = 2\times 3\times \frac{1}{2} = 3$。',
      ),
      ChapterExercise(
        id: 'vec-q2',
        prompt: r'已知 $\vec{a}=(1,2), \vec{b}=(m,-1)$，若 $\vec{a}\perp\vec{b}$，则实数 $m$ 的值为？',
        choices: ['2', '-2', '1/2', '-1/2'],
        correctIndex: 0,
        explanation:
            r'两非零向量垂直等价于数量积为 0：$1\cdot m + 2\cdot(-1) = 0 \Rightarrow m = 2$。',
      ),
    ],
    focuses: [VideoFocus.angle, VideoFocus.coordinates],
  ),
  VideoLesson(
    id: 'polynomials',
    chapterLabel: '初中代数 · 1月–3月主线',
    title: '整式乘法与因式分解通法',
    sourceStyle: VideoZh.original,
    version: 1,
    depth: VideoDepth.standard,
    animationKind: ConceptAnimationKind.polynomials,
    scenes: [
      VideoScene(
        title: '01 · 面积模型看乘法公式',
        narration: '用边长 (x+a) 与 (x+b) 的矩形面积拆分，一眼看懂多项式展开与十字相乘的互逆关系。',
        formula: r'(x+a)(x+b) = x^2 + (a+b)x + ab',
        durationSeconds: 90,
        animationStep: 1,
      ),
      VideoScene(
        title: '02 · 因式分解四步决策树',
        narration: '牢记“一提（公因式）、二套（平方差/完全平方）、三分组、四十字”，分解必彻底。',
        formula: r'a^2 - b^2 = (a+b)(a-b)',
        durationSeconds: 100,
        animationStep: 2,
      ),
      VideoScene(
        title: '03 · 换元法与配方法拔高',
        narration: '遇到四次多项式或对称结构，先整体换元降次，再二次分解。',
        formula: r'(x^2+x)^2 - 8(x^2+x) + 12 = (x^2+x-2)(x^2+x-6)',
        durationSeconds: 110,
        animationStep: 3,
      ),
    ],
    techniques: ['先提公因式再套公式，避免直接十字相乘漏提系数。', '分解后展开所有项，逐项与原式核对系数。'],
    pitfalls: [
      '分解不彻底：如 x⁴ - 1 必须继续分解到 (x²+1)(x+1)(x-1)。',
      '提取负号时括号内每一项都要同步变号。',
    ],
    exercises: [
      ChapterExercise(
        id: 'poly-q1',
        prompt: r'将多项式 $x^2 - 5x + 6$ 在实数范围内因式分解，结果是？',
        choices: ['(x-2)(x-3)', '(x+2)(x+3)', '(x-1)(x-6)', '(x+1)(x-6)'],
        correctIndex: 0,
        explanation: '常数项 6 = (-2)×(-3)，且 (-2)+(-3) = -5，因此分解为 (x-2)(x-3)。',
      ),
    ],
    focuses: [VideoFocus.factorPair, VideoFocus.signs],
  ),
  VideoLesson(
    id: 'fractions',
    chapterLabel: '初中代数 · 4月–7月主线',
    title: '分式化简求值与分式方程',
    sourceStyle: VideoZh.original,
    version: 1,
    depth: VideoDepth.standard,
    animationKind: ConceptAnimationKind.polynomials,
    scenes: [
      VideoScene(
        title: '01 · 先标限制再约分',
        narration: '分式化简第一步永远是写出分母不为零的取值范围，再对分子分母同步因式分解。',
        formula: r'\frac{x^2-4}{x^2+4x+4} = \frac{x-2}{x+2}\quad (x \neq -2)',
        durationSeconds: 95,
        animationStep: 2,
      ),
      VideoScene(
        title: '02 · 分式方程与增根判定',
        narration: '两边同乘最简公分母化为整式方程后，必须把解代回最简公分母检验是否为 0。',
        formula: r'\frac{1}{x-1} = \frac{m}{x^2-1} \Rightarrow x+1 = m',
        durationSeconds: 115,
        animationStep: 3,
      ),
    ],
    techniques: [
      '先因式分解再找最简公分母，再分别补齐每个分母缺少的因式。',
      '含参分式方程“无解”必分两类：整式方程本身无解，或解恰为增根。',
    ],
    pitfalls: ['化简求值自选代入数值时，切忌选到使原分母或除式为 0 的数！', '去分母时常数项忘记乘最简公分母。'],
    exercises: [
      ChapterExercise(
        id: 'frac-q1',
        prompt: r'分式 $\frac{x-3}{x^2-9}$ 有意义时，$x$ 满足的条件是？',
        choices: ['x ≠ ±3', 'x ≠ 3', 'x ≠ -3', 'x 为任意实数'],
        correctIndex: 0,
        explanation:
            '看原分式分母 x²-9 = (x-3)(x+3) ≠ 0，必须同时满足 x ≠ 3 且 x ≠ -3，不能先约分再判断！',
      ),
    ],
    focuses: [VideoFocus.domain, VideoFocus.roots],
  ),
  VideoLesson(
    id: 'bisector',
    chapterLabel: '几何专项 · 错题关联微课',
    title: '角平分线定理与中线辨析模型',
    sourceStyle: VideoZh.original,
    version: 1,
    depth: VideoDepth.foundation,
    animationKind: ConceptAnimationKind.angleBisector,
    scenes: [
      VideoScene(
        title: '01 · 为什么 AD 不等于中线 AM？',
        narration: '在不等腰三角形中，角平分线把对边按邻边比例切分，交点 D 总是偏向更短的那条边。',
        formula: r'\frac{BD}{DC} = \frac{AB}{AC} = \frac{3}{5}',
        durationSeconds: 85,
        animationStep: 2,
      ),
      VideoScene(
        title: '02 · 面积法证明角平分线定理',
        narration: '角平分线上的点到两边距离相等，所以 △ABD 与 △ACD 同高比底，面积比等于邻边比。',
        formula: r'\frac{S_{\triangle ABD}}{S_{\triangle ACD}} = \frac{BD}{DC} = \frac{AB}{AC}',
        durationSeconds: 95,
        animationStep: 3,
      ),
    ],
    techniques: [
      '见到角平分线立即联想三大辅助线：向两边作垂线、截长补短、构造平行出等腰。',
      '只有等腰三角形顶角的角平分线才“三线合一”与中线重合。',
    ],
    pitfalls: ['切勿因为草图画得像等腰三角形，就直接默认 D 是 BC 中点。'],
    exercises: [
      ChapterExercise(
        id: 'bis-q1',
        prompt: '在 △ABC 中，AB=3，AC=5，BC=6，AD 平分 ∠BAC 交 BC 于 D，则 BD 的长度为？',
        choices: ['9/4', '3', '15/4', '2'],
        correctIndex: 0,
        explanation: '由角平分线定理 BD:DC = AB:AC = 3:5，所以 BD = 6 × 3/(3+5) = 9/4。',
      ),
    ],
    focuses: [VideoFocus.ratio, VideoFocus.midpoint],
  ),
];

VideoLesson adaptLessonDeterministically({
  required VideoLesson current,
  required VideoPath path,
  int? restoredVersion,
}) {
  if (current.path == path || !current.focuses.contains(path.focus)) {
    return current;
  }
  final script = lessonScripts[path.focus]!;
  final (depth, steps) = switch (path.feedback) {
    VideoFeedbackKind.tooEasy => (
      VideoDepth.advanced,
      [script.challenge, script.transfer],
    ),
    VideoFeedbackKind.tooHard => (
      VideoDepth.foundation,
      [script.concept, script.setup, script.solve, script.check],
    ),
    VideoFeedbackKind.moreExamples => (
      VideoDepth.standard,
      [script.setup, script.solve, script.check, script.contrast],
    ),
    VideoFeedbackKind.tooFast ||
    VideoFeedbackKind.justRight => (current.depth, const <LessonStep>[]),
  };
  if (steps.isEmpty) return current;
  return current.adapt(
    sourceStyle: VideoZh.localSource(path),
    version: restoredVersion ?? current.version + 1,
    depth: depth,
    path: path,
    scenes: [
      for (final (index, step) in steps.indexed)
        VideoScene(
          title: '${index + 1} · ${step.$1}',
          narration: step.$2,
          formula: step.$3,
          animationStep: script.diagramStep,
        ),
    ],
    techniques: [script.technique],
    pitfalls: [script.pitfall],
    adaptationLog: VideoZh.localSummary(path),
  );
}

VideoFocus? reviewFocus(String exerciseId, int wrongChoice) =>
    switch (exerciseId) {
      'vec-q1' => VideoFocus.angle,
      'vec-q2' => VideoFocus.coordinates,
      'poly-q1' => wrongChoice == 1 ? VideoFocus.signs : VideoFocus.factorPair,
      'frac-q1' => VideoFocus.domain,
      'bis-q1' => wrongChoice == 1 ? VideoFocus.midpoint : VideoFocus.ratio,
      _ => null,
    };
