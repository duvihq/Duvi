import '../planner_models.dart';

abstract final class PlannerZh {
  static const localTopics = '本机讲义与自测 · 选择一个基础知识点';
  static const unavailableTopic = '暂时没有对应的讲义。';
  static String videoFor(String title) => '$title · $openVideoStudio';

  static String review(String title) => '错题重练 · $title';

  static const navPlan = '学习规划',
      headline = '数学全景学习规划',
      sub = '全系列阶梯 · 动态全年节奏 · 月/日任务方法 · 闯关激励',
      trackLabel = '当前轨道',
      horizonSeries = '全系列阶梯',
      horizonAnnual = '全年规划',
      horizonMonthly = '月度计划',
      horizonDaily = '每日计划',
      recalibrate = '在本机调整全年计划',
      recalibrating = '正在等待模型建议…',
      adviceSent = '已发出请求。停止等待会忽略回复，已发出的请求仍可能计费。',
      stopAdvice = '停止等待',
      dismissAdvice = '收起建议',
      adviceLabel = '模型建议 · 仅供参考，未改动本机计划',
      adviceFailed = '未能获取有效建议，本机计划已保留。',
      sendAdvice = '同意发送并获取建议',
      localAdjustedBadge = '本机已校准',
      rewardTitle = '闯关激励与成长值',
      levelProgress = '本级进度',
      checkpointMapTitle = '本阶段闯关地图',
      seriesTitle = '学科全系列进阶体系（7 级细分）',
      seriesHint = '从课本基础到同步提高、中/高考过关，直至小学浅奥/深奥、初联、高联一试二试与 CMO。点击任意层级设为目标。',
      annualTitle = '全年动态学习规划',
      annualHint = '初始值为示例，自评不影响测验成绩。每次都从基础计划计算，先为自评达到 85% 的模块提速，再按顺序给低于 65% 的模块分配空出的月份。',
      monthlyTitle = '月度阶段任务与学习方法',
      monthlyHint = '每个阶段拆解明确的学习任务与配套学习方法，完成打卡即可赢取积分。通过闯关练习后解锁下一关。',
      dailyTitle = '今日学习执行',
      dailyMethodsTitle = '今日配套学习方法',
      animationCardTitle = '概念动画与微课预览',
      animationCardSub = '不止文字与静态图：拖动或播放下方数学动画，也可直接进入 AI 教学视频深学。',
      openVideoStudio = '进入教学视频',
      openPaperCapture = '去拍卷诊断',
      openQuiz = '做五题测验',
      openHistory = '成长记录',
      openSchool = '课堂同步',
      openReference = '参考资料',
      masteryLabel = '自评掌握度',
      targetTier = '设为当前目标',
      currentTarget = '当前目标',
      completed = '已通关',
      active = '闯关中',
      locked = '待解锁',
      startGate = '开始闯关',
      practiceGate = '已通关 · 再练一次',
      replay = '复习不重复计分',
      replayPassed = '两步都答对了，复习完成。',
      retryGate = '换道同类题再试',
      reviewLesson = '回看相关基础课',
      backToMap = '返回闯关地图',
      tryAnother = '先核对还没答对的步骤，再试一道变式。',
      checkpointInstructions = '两步都答对即可过关。可填整数或小数，答案仅在本次练习中使用，不计入五题复测。',
      checkpointNumber = '请输入整数或小数，例如 −2 或 3.5',
      studyTasks = '核心学习任务',
      studyMethods = '配套学习方法',
      shiftBannerTitle = '进度动态调整记录',
      playAnimation = '播放动画',
      pauseAnimation = '暂停动画',
      prevStep = '上一步',
      nextStep = '下一步',
      reduceMotionNote = '已遵循系统减弱动态效果：请点击步进按钮分步查看';

  static String gateAction(String title, String action) => '$title · $action';
  static String gateReward(int points) => '通关可得 $points 积分';
  static String passed(int points) => '两步都答对了，本关已通过。获得 $points 积分。';
  static String yourStep(String label, String value) => '$label · 你的答案 $value';

  static String xpSummary(RewardProfile rewards) =>
      '${rewards.xp} 积分 · Lv.${rewards.level} · 升级还差 ${rewards.xpToNextLevel} 积分';

  static String rankTitle(int level) => switch (level) {
    1 => '启航探索者',
    2 => '概念构建师',
    3 => '模型解题手',
    4 => '专题破壁者',
    _ => '压轴冲锋官',
  };

  static String trackName(StudyTrackId id) => switch (id) {
    StudyTrackId.grade5ToJuniorAlgebra => '小学五年级 · 跨级初中代数轨道',
    StudyTrackId.highSchoolVectors => '高中数学 · 人教 A 版同步进阶',
  };

  static String trackNote(StudyTrackId id) => switch (id) {
    StudyTrackId.grade5ToJuniorAlgebra =>
      '从小学数学衔接初中代数，逐步学习整式、分式与函数。',
    StudyTrackId.highSchoolVectors =>
      '紧跟高中必修同步进度，结合平面向量与角平分线专项修复稳步进阶。',
  };

  static String horizonLabel(PlanHorizon horizon) => switch (horizon) {
    PlanHorizon.series => horizonSeries,
    PlanHorizon.annual => horizonAnnual,
    PlanHorizon.monthly => horizonMonthly,
    PlanHorizon.daily => horizonDaily,
  };

  static String tierGroup(CurriculumTier tier) => switch (tier) {
    CurriculumTier.textbook => '第一级 · 课本知识',
    CurriculumTier.syncBoost || CurriculumTier.schoolExam => '第二级 · 同步提高',
    CurriculumTier.examPass => '第三级 · 中/高考过关',
    CurriculumTier.examCapstone ||
    CurriculumTier.juniorOlympiad ||
    CurriculumTier.seniorOlympiad => '第四级 · 压轴与竞赛',
  };

  static String tierTitle(CurriculumTier tier) => switch (tier) {
    CurriculumTier.textbook => 'L1 课本基础',
    CurriculumTier.syncBoost => 'L2 同步提高',
    CurriculumTier.schoolExam => 'L3 校考/月考提分',
    CurriculumTier.examPass => 'L4 中/高考过关',
    CurriculumTier.examCapstone => 'L5 中/高考压轴',
    CurriculumTier.juniorOlympiad => 'L6 浅奥 / 深奥 / 初联',
    CurriculumTier.seniorOlympiad => 'L7 高联一试二试 / CMO',
  };

  static String tierDetail(CurriculumTier tier) => switch (tier) {
    CurriculumTier.textbook => '夯实定义、定理推导与课本例题，做到概念零盲区。',
    CurriculumTier.syncBoost => '覆盖课堂高频变式与题型归类，打通知识点串联。',
    CurriculumTier.schoolExam => '月考/期中综合模块训练，限时提速并清零易错点。',
    CurriculumTier.examPass => '紧扣考纲主干与真题通法，稳稳拿下全部基础与中档分。',
    CurriculumTier.examCapstone => '数形结合、分类讨论、构造法与动态几何压轴专项突破。',
    CurriculumTier.juniorOlympiad => '小学浅奥、深奥与全国初中数学联赛（初联）数论/几何/组合专题。',
    CurriculumTier.seniorOlympiad => '高中数学联赛（高联一试、二试）与 CMO 四大模块深度冲刺。',
  };

  static String monthRange(int startMonth, int endMonth) =>
      startMonth == endMonth ? '$startMonth月' : '$startMonth月–$endMonth月';

  static String masteryPercent(int mastery) => '$mastery%';

  static String paceShiftAccelerated(String title, int monthsSaved) =>
      '$title · 自评达到 85%，比基础计划缩短 $monthsSaved 个月。';

  static String paceShiftReinforced(String title) =>
      '$title · 自评低于 65%，分到 1 个月巩固时间。';

  static String paceShiftUnchanged(String title) =>
      '$title · 自评低于 65%，本次未增加时间，保留原时长。';

  static String paceShiftSteady() => '各模块保持基础计划的时长。';

  static String adviceNotice(String origin, int minutes) =>
      '可选：向 $origin 发送学习路线、目标、每天 $minutes 分钟的预算、模块名称、月份和自评。模型服务可能计费。';

  static String animationStepLabel(int step, int total) => '第 ${step + 1} / $total 步';

  static String animationTitle(ConceptAnimationKind kind) => switch (kind) {
    ConceptAnimationKind.vectors => '平面向量：平行四边形合成与正交分解动画',
    ConceptAnimationKind.polynomials => '整式与分式：面积因式分解与约分动画',
    ConceptAnimationKind.angleBisector => '几何模型：角平分线 AD 与中线 AM 动态辨析',
  };

  static List<String> animationSteps(ConceptAnimationKind kind) => switch (kind) {
    ConceptAnimationKind.vectors => const [
      '第 1 步：固定起点 O，画出向量 a 与向量 b 的方向与模长',
      '第 2 步：平移向量 b 使其尾接 a 的头，形成平行四边形合向量 a+b',
      '第 3 步：投影到 x/y 坐标轴，将几何运算转为坐标分量运算',
      '第 4 步：观察夹角变化对数量积 a·b = |a||b|cosθ 的影响',
    ],
    ConceptAnimationKind.polynomials => const [
      '第 1 步：构造边长为 (x+a) 与 (x+b) 的矩形面积模型',
      '第 2 步：拆分为 x²、ax、bx、ab 四块面积，直观理解十字相乘',
      '第 3 步：提取分子与分母的公因式 (x+2)，标记分母不为零的限制',
      '第 4 步：约去公因式，完成分式最简化简并验根',
    ],
    ConceptAnimationKind.angleBisector => const [
      '第 1 步：在 △ABC 中取 AB=3、AC=5，确定中点 M（BM=MC）',
      '第 2 步：作 ∠BAC 的角平分线 AD，观察 D 明显偏向较短边 B 侧',
      '第 3 步：过 D 向两边作等高垂线，由面积比推出 BD:DC = AB:AC = 3:5',
      '第 4 步：对比结论：只有等腰三角形中线与角平分线才重合！',
    ],
  };
}
