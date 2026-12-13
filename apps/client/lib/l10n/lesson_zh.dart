abstract final class LessonZh {
  static const vectorTerm = '向量';
  static const diagram =
          '三角形 ABC，AB 为 3，AC 为 5。角平分线 AD 是实线，中线 AM 是虚线。D 在 M 左侧。',
      explain = '分层讲解',
      model = '解题模型',
      reason = '为什么这样学',
      select = '切换深度',
      common = '识别特征',
      steps = '通用步骤',
      scope = '适用条件',
      limit = '边界与反例',
      linked = '关联练习',
      family = '三角形中已知两边之比，求内角平分线在对边上的分点。',
      method =
          '① 圈出被平分的角。\n② 对应两条邻边，写出 BD\u00a0:\u00a0DC\u00a0=\u00a0AB\u00a0:\u00a0AC。\n③ 检查分点是否更靠近短边一侧。',
      applies = 'D 在边 BC 上，AD 平分内角 ∠BAC，且三点不共线。',
      exception = '若只知道 D 是中点，不能套用。外角平分线的交点不在边 BC 内，也不能直接按内分处理。',
      vector = '把两边都变成单位向量',
      vectorBody = '沿 AB 和 AC 各走 1 个单位，得到两个等长向量。以它们为邻边构造菱形，对角线就沿着角平分线。',
      vectorFormula = r'u=\frac{\overrightarrow{AB}}{|\overrightarrow{AB}|}\quad v=\frac{\overrightarrow{AC}}{|\overrightarrow{AC}|}',
      vectorHint = '长度为 0 的向量没有方向，不能单位化。两向量反向时和为 0，也不能用来指示方向。',
      finish = '完成并返回书桌',
      test = '开始五题测验',
      handout = '本章复习讲义',
      preview = '下一章预习',
      fallback = '暂无已审核视频，先读图文讲义。',
      finishBook = '已到本册末章。',
      chapter = '确认学校进度',
      inferred = '作业依据',
      example = '示例进度 · 尚无可用的作业证据',
      confirmed = '你已确认 · 以你的选择为准',
      wrong = '修正章节',
      line = '实线 AD 平分角度，虚线 AM 平分边长。',
      reveal = '查看提示',
      prereq = '前置知识';
  static const level = ['概念修复', '模型应用', '拓展方法'];
  static const reasons = [
    '你把中点当成了角平分线的落点，先分清两种条件。',
    '先用两边之比确定分点，再把这个方法迁移到向量题。',
    '最近测验正确率达到 80%，尝试用单位向量解释同一条线。',
  ];
  static const titles = ['角相等，不等于边相等', '先看两边，再分对边', '把长度的影响消去'];
  static const text = [
    '中线连接顶点和对边中点，保证 BM\u00a0=\u00a0MC。角平分线把一个角分成两个相等的角，保证 ∠BAD\u00a0=\u00a0∠DAC。只有 AB\u00a0=\u00a0AC 时，这两条线才重合。',
    '△ABD 和 △ACD 对 BC 的高相同，面积比等于底边比。换用两边和夹角求面积，平分后的两个角相等，正弦项约掉，便得到邻边比。',
    '先求 AB 和 AC 的单位向量，再把它们相加。两个单位向量构成菱形的邻边，经过公共顶点的对角线平分内角。直接相加原向量则指向中点。',
  ];
  static const formula = [
    r'AB \ne AC \Rightarrow D \ne M',
    'BD : DC = AB : AC = 3 : 5',
    r'\overrightarrow{AD} \parallel \frac{\overrightarrow{AB}}{|\overrightarrow{AB}|}+\frac{\overrightarrow{AC}}{|\overrightarrow{AC}|}',
  ];
  static const examples = [
    'AB = 4，AC = 6，BC = 5，求 BD。',
    '若 D 是中点且 AD 是内角平分线，能推出什么？',
  ];
  static const solutions = [
    '按 4 : 6 分成两段，BD = 5 × 4 / 10 = 2。',
    'BD : DC = 1 : 1，所以 AB = AC。',
  ];
  static const first = [
    '集合的概念',
    '等式性质与不等式性质',
    '函数的概念',
    '指数',
    '任意角和弧度制',
    '平面向量的概念',
    '基本立体图形',
    '随机抽样',
    '随机事件与概率',
  ];
  static const foundation = [
    '对象与分类',
    '实数的大小比较',
    '集合与对应关系',
    '乘方与开方',
    '角的度量',
    '有向线段',
    '多边形与平面向量',
    '总体与样本',
    '集合与随机抽样',
  ];
  static const notes = [
    '集合中的元素必须确定、互异，顺序不重要。试把 1 到 10 中的素数列成集合。',
    '不等式两边同时乘负数时，大小关系反向。用 2 < 3 验证一次。',
    '定义域中每个输入恰好对应一个输出。先看输入范围，再看对应法则。',
    '分数指数幂把开方与乘方联系起来。正数 a 的二分之一次方就是它的算术平方根。',
    '半径为 1 的圆中，弧长等于对应圆心角的弧度数。半圆对应 π 弧度。',
    '向量有大小和方向。先把两条有向线段平移到共同起点，再用平行四边形法则相加。',
    '观察课本：上、下底面平行且全等，侧棱相互平行，侧面是平行四边形。这是一种棱柱。对比棱锥，它的侧棱相交于一点。',
    '简单随机抽样要让每个个体有同样的机会被抽中。先确定总体，再编号、抽签。',
    '先列出一次试验的全部可能结果。事件对应其中一个子集；只有等可能时才能用计数比求概率。',
  ];
  static String confidence(int n, int all) => '本次作业共 $all 题，其中 $n 题涉及向量。';
}
