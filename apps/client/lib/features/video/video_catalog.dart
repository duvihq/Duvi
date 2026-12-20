import '../planner/planner_models.dart';
import 'video_models.dart';

List<VideoLesson> initialVideoCatalog() => const [
  VideoLesson(
    id: 'vectors',
    chapterLabel: '第 6 章 · 平面向量及其应用',
    title: '平面向量线性运算与数量积',
    sourceStyle: '基于人教 A 版教材 + 参考“一数”基础风格生成',
    version: 1,
    depth: VideoDepth.foundation,
    animationKind: ConceptAnimationKind.vectors,
    scenes: [
      VideoScene(
        title: '01 · 向量概念与平行四边形法则',
        narration: '先从“一数”经典几何直观切入：向量既有大小又有方向，相加时把第二个向量尾接到第一个向量的头。',
        formula: r'\vec{a} + \vec{b} = \vec{OC}',
        durationSeconds: 95,
        animationStep: 1,
      ),
      VideoScene(
        title: '02 · 坐标正交分解',
        narration: '建立直角坐标系后，向量加减与数乘直接转化为横纵坐标的代数运算，避免画图误差。',
        formula: r'\vec{a} = (x_1, y_1),\; \vec{a}\cdot\vec{b} = x_1 x_2 + y_1 y_2',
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
      '单位向量只定方向不改长度，看到角平分线先单位化相邻两边向量。',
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
        explanation: r'两非零向量垂直等价于数量积为 0：$1\cdot m + 2\cdot(-1) = 0 \Rightarrow m = 2$。',
      ),
    ],
    probeQuestion:
        '为了精准把视频从“一数”基础版升级到适合你的难度，先考你一个定位问题：'
        '面对“三角形内动点 P 求 PA·PB 最小值”，你会首选哪种思路？',
    probeChoices: [
      '会用极化恒等式：转化为 PM² - (AB/2)² 秒杀',
      '会建坐标系设参数，但极化恒等式和等和线还不太熟',
      '基础概念其实有点模糊，想先多看基础例题',
    ],
  ),
  VideoLesson(
    id: 'polynomials',
    chapterLabel: '初中代数 · 1月–3月主线',
    title: '整式乘法与因式分解通法',
    sourceStyle: '基于初中人教版教材 + 跨级提速版生成',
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
    techniques: [
      '先提公因式再套公式，避免直接十字相乘漏提系数。',
      '分解完成后用“代入 x=1 或展开首尾项”5 秒快速验算。',
    ],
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
    probeQuestion: '你目前对整式因式分解的掌握处于哪个位置？',
    probeChoices: [
      '基础十字相乘已熟练，想学主元法、待定系数法和浅奥拆项',
      '分组分解经常不知道怎么分组，需要总结口诀',
      '符号变换老出错，希望放慢节奏带练',
    ],
  ),
  VideoLesson(
    id: 'fractions',
    chapterLabel: '初中代数 · 4月–7月主线',
    title: '分式化简求值与分式方程',
    sourceStyle: '基于跨级全年规划动态生成',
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
      '先因式分解再找最简公分母，通分计算量直降一半。',
      '含参分式方程“无解”必分两类：整式方程本身无解，或解恰为增根。',
    ],
    pitfalls: [
      '化简求值自选代入数值时，切忌选到使原分母或除式为 0 的数！',
      '去分母时常数项忘记乘最简公分母。',
    ],
    exercises: [
      ChapterExercise(
        id: 'frac-q1',
        prompt: r'分式 $\frac{x-3}{x^2-9}$ 有意义时，$x$ 满足的条件是？',
        choices: ['x ≠ ±3', 'x ≠ 3', 'x ≠ -3', 'x 为任意实数'],
        correctIndex: 0,
        explanation: '看原分式分母 x²-9 = (x-3)(x+3) ≠ 0，必须同时满足 x ≠ 3 且 x ≠ -3，不能先约分再判断！',
      ),
    ],
    probeQuestion: '关于分式这一章，你最想重点突破哪块？',
    probeChoices: [
      '常规化简都会了，想挑战裂项相消与含参无解压轴题',
      '通分变号和验根流程容易漏步骤',
      '希望结合工程/行程应用题讲解建模',
    ],
  ),
  VideoLesson(
    id: 'bisector',
    chapterLabel: '几何专项 · 错题关联微课',
    title: '角平分线定理与中线辨析模型',
    sourceStyle: '结合拍卷高频错因定制生成',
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
        title: '02 · 面积法一键证明角平分线定理',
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
    pitfalls: [
      '切勿因为草图画得像等腰三角形，就直接默认 D 是 BC 中点。',
    ],
    exercises: [
      ChapterExercise(
        id: 'bis-q1',
        prompt: '在 △ABC 中，AB=3，AC=5，BC=6，AD 平分 ∠BAC 交 BC 于 D，则 BD 的长度为？',
        choices: ['9/4', '3', '15/4', '2'],
        correctIndex: 0,
        explanation: '由角平分线定理 BD:DC = AB:AC = 3:5，所以 BD = 6 × 3/(3+5) = 9/4。',
      ),
    ],
    probeQuestion: '角平分线基础定理已经明白了，你想继续进阶哪个方向？',
    probeChoices: [
      '进阶到外角平分线定理与阿波罗尼斯圆模型',
      '结合向量单位化表示角平分线方向',
      '再多做 2 道基础辅助线构造例题巩固',
    ],
  ),
];

/// Pure deterministic adaptation when no live BYOK provider is configured.
VideoLesson adaptLessonDeterministically({
  required VideoLesson current,
  required VideoFeedbackKind feedback,
  required String studentAnswer,
}) {
  final nextVersion = current.version + 1;
  final nextDepth = switch (feedback) {
    VideoFeedbackKind.tooEasy =>
      current.depth == VideoDepth.advanced
          ? VideoDepth.olympiad
          : VideoDepth.advanced,
    VideoFeedbackKind.tooHard => VideoDepth.foundation,
    VideoFeedbackKind.moreExamples =>
      current.depth == VideoDepth.foundation
          ? VideoDepth.standard
          : VideoDepth.advanced,
    VideoFeedbackKind.justRight => current.depth,
  };

  if (feedback == VideoFeedbackKind.tooEasy && current.id == 'vectors') {
    return current.copyWith(
      version: nextVersion,
      depth: nextDepth,
      sourceStyle: '已从“一数”基础版升级 → AI 定制进阶版（结合你的追问反馈）',
      adaptationLog: '你反馈基础内容过浅并回答了定位追问（$studentAnswer），已跳过基础概念，直接重构为极化恒等式、等和线与高考压轴建系技巧。',
      scenes: const [
        VideoScene(
          title: '01 · 极化恒等式秒杀动点数量积',
          narration: '跳过基础加减，直接用中点 M 把双动点数量积转化为单线段平方差，30 秒口算最值。',
          formula: r'\vec{PA}\cdot\vec{PB} = |\vec{PM}|^2 - \frac{1}{4}|\vec{AB}|^2',
          durationSeconds: 110,
          animationStep: 2,
        ),
        VideoScene(
          title: '02 · 等和线与基底系数和最值',
          narration: '当 P 在定直线或圆弧上移动时，利用平行线截距比直接读出 λ + μ 的极值。',
          formula: r'\vec{OP} = \lambda\vec{OA} + \mu\vec{OB},\quad \lambda+\mu = k',
          durationSeconds: 120,
          animationStep: 3,
        ),
        VideoScene(
          title: '03 · 压轴题：建系 vs 几何构造抉择',
          narration: '对比真题两解：直角/等腰结构 10 秒建系，一般三角形优先极化恒等式与角平分线单位向量。',
          formula: r'\vec{u} = \frac{\vec{AB}}{|\vec{AB}|} + \frac{\vec{AC}}{|\vec{AC}|}',
          durationSeconds: 125,
          animationStep: 3,
        ),
      ],
      techniques: const [
        '【进阶】动点数量积最值第一反应：找定点中点，直接上极化恒等式！',
        '【进阶】求 λ+μ 范围：画基准线 AB，平移找切点用等和线读比值。',
        '【进阶】角平分线向量：两邻边单位向量之和必沿内角平分线方向。',
      ],
    );
  }

  final focusLine = switch (feedback) {
    VideoFeedbackKind.tooEasy => '已提升至 ${nextDepth.name} 深度：删减基础定义，加入压轴通法与竞赛变式拆解。',
    VideoFeedbackKind.tooHard => '已切换为精讲慢速版：拆成更小的直观步骤，配合动画逐帧验证。',
    VideoFeedbackKind.moreExamples => '已扩充高频例题与一题多解对比，重点展示考场破题切入点。',
    VideoFeedbackKind.justRight => '保持当前节奏，补充一套针对性复盘要点。',
  };

  return current.copyWith(
    version: nextVersion,
    depth: nextDepth,
    sourceStyle: 'AI 定制 v$nextVersion · 根据学生反馈动态重构',
    adaptationLog: '$focusLine（依据回答：$studentAnswer）',
    techniques: [
      '【v$nextVersion 定制】$focusLine',
      ...current.techniques,
    ],
  );
}
