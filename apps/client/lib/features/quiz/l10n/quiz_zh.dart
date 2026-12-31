abstract final class QuizZh {
  static const quiz = '五题复测';
  static const close = '关闭';
  static const back = '返回';
  static const title = '把会的方法，\n再用一次。';
  static const intro = '从角平分线到平面向量，用五道小题检验关键步骤。不是比快，是看清哪里真正会了。';
  static const scope = '本次复测范围';
  static const firstPair = '第 1–2 题';
  static const lastThree = '第 3–5 题';
  static const supportLabel = '本题作答提示';
  static const bisector = '角平分线';
  static const vectors = '平面向量';
  static const bisectorDetail = '比例关系 · 线段长度';
  static const vectorsDetail = '坐标运算 · 数量积 · 模长';
  static const metadata = '5 道题  /  20 分  /  基础难度';
  static const demo = '离线演示 · 自编题';
  static const demoDetail = '这些是预先准备的练习题。提交后会按步骤给出参考分数，不是正式考试成绩。';
  static const start = '开始复测';
  static const history = '成长记录';
  static const submit = '提交并看步骤';
  static const next = '下一题';
  static const results = '查看复测结果';
  static const drill = '失分步骤练习';
  static String drillSource(DateTime stamp) => '依据 ${date(stamp)} 的复测';
  static const drillNotice = '练习分仅供对照。关闭后不保存，不影响掌握度、积分和计划时间。';
  static const drillUnknown = '这次记录缺少可匹配的评分步骤，暂时无法生成变式题。';
  static const drillHint = '看一点提示';
  static const drillDone = '本轮练习回顾';
  static const drillContinue = '继续练其他失分步骤';
  static const drillRetest = '开始独立五题复测';
  static const drillRetestNote = '用新一组五题检验自己，交卷后更新成长记录和学习计划。';
  static String drillStart(int count) => '练习 $count 道变式题';
  static String drillReason(int number, String label, int points) =>
      '复测第 $number 题「$label」未得分（0 / $points 分）';
  static String drillResult(String node, int correct, int count) =>
      '$node · 答对 $correct / $count 题';
  static String drillLesson(String node) => '回看$node讲解';
  static const answer = '作答';
  static const feedback = '本题步骤反馈';
  static const correct = '已得分';
  static const followThrough = '方法分 · 沿用前值';
  static const missing = '待巩固';
  static const inputHelp = '输入数字，可用负数或小数';
  static const invalidNumber = '请输入有效的有限数字';
  static const resultTitle = '这一次，\n方法留下了证据。';
  static const resultSubtitle = '先看每个知识点，再看总分。';
  static const estimate = '掌握度估计';
  static const estimateDetail = '以本次知识点得分率估计，不代表标准化测量。变化只比较共同知识点。';
  static const firstRecord = '暂无可比较的前次记录';
  static const comparisonWarning = '试卷总分、题量、范围或难度不同，不可直接比较总分或等级；下方只比较共同知识点。';
  static const comparable = '相同范围与基础难度；不同题目仍有测量差异。';
  static const noSharedNodes = '两次记录没有共同知识点，不展示变化。';
  static const scoreDisplay = '等级按原始分向下取整后计算，仅用于展示；不是知识点等级。';
  static const rubric = '逐题评分依据';
  static const reflect = '写下这次的方法';
  static const reflectionTitle = '留给下次的三句话';
  static const reflectionIntro = '不需要写得漂亮，只要下次做题时用得上。';
  static const reflectionLabels = [
    '上一次，具体错在哪里？',
    '这一次，我用了什么方法？',
    '下一次，先检查哪一步？',
  ];
  static const reflectionHints = [
    '例如：把角平分线两边的比例写反了',
    '例如：先写比例，再代入边长',
    '例如：检查向量相减时的负号',
  ];
  static const reflectionPrivacy = '反思仅保留在当前页面的内存中，离开后不会保存，也不会上传。';
  static const keepReflection = '留在本次会话';
  static const reflectionKept = '反思已留在本次会话，可再次打开修改。';
  static const desk = '返回书桌';
  static const plan = '查看调整后的计划';
  static const newQuiz = '再做一组';
  static const saving = '正在保存本机成绩…';
  static const saved = '成绩已保存在本机 · 不含答案与反思';
  static const checking = '正在核对本机记录…';
  static const removed = '本机记录中已没有这次成绩。仍可在本页回看本次作答。';
  static const unverified = '暂时无法确认本机记录。可重新打开成长记录核对。';
  static const saveFailed = '成绩未保存。页面中的结果仍在，可重试保存。';
  static const retrySave = '重试保存';
  static const loadFailed = '暂时无法读取本机成绩。请重试，或清除损坏的历史后重新开始。';
  static const retry = '重新读取';
  static const clear = '清除成绩记录';
  static const clearTitle = '清除这台设备的成绩记录？';
  static const clearDetail = '将删除本机全部复测分数和知识点记录，无法撤销。反思没有保存在设备上。';
  static const cancel = '保留记录';
  static const clearFailed = '清除未完成，请重试。';
  static const emptyTitle = '做完一组题，看看你学会了什么';
  static const emptyDetail = '完成第一组五题复测后，这里会展示分数、等级和知识点变化。不预填任何模拟成绩。';
  static const historyPrivacy = '仅保留最近 50 次本机匿名成绩。不保存姓名、答案或反思，不跨设备同步。';
  static const choiceTitle = '选出一个答案';
  static const choiceBody = '点选你认为正确的一项。想改答案时，直接点另一项即可。';
  static const numberTitle = '逐项填写数值';
  static const numberBody = '每个输入框只填一个数，不必写单位或计算过程。可以输入负数和小数。';
  static const mixedTitle = '先填数，再选择';
  static const mixedBody = '在输入框里填入计算结果，再根据结果选择一项。两部分分别计分。';
  static const supportNote = '提交前可以修改，提交后可查看评分依据。';
  static const reviewTitle = '对照答案看方法';
  static const reviewBody = '看看每个评分点的说明，对照你的作答，找出需要核对的地方。';
  static const historyHint = '比较两次复测时，先看相同知识点的得分变化。题目范围不同，总分不宜直接比较。';
  static const evidenceTitle = '来自本次作答的线索';
  static const neutralEvidence = '先从一个未得分的评分点开始，核对它需要的证据。';
  static const loading = '正在读取本机记录';
  static const difficulty = '基础 · 演示复测';
  static const unknownNode = '其他知识点';
  static String progress(int current, {int total = 5}) =>
      '第 $current 题，共 $total 题';
  static String questionNumber(int current) =>
      '问题 ${current.toString().padLeft(2, '0')}';
  static String points(int earned, int maximum) => '$earned / $maximum 分';
  static String maximum(int points) => '$points 分';
  static String step(int index) => '评分点 ${index + 1}';
  static String selected(String value) => '你的作答：$value';
  static String band(String value) => '$value 等级';
  static String mastery(int percent) => '$percent%';
  static String delta(int value) => '${value > 0 ? '+' : ''}$value 个百分点';
  static String scopeSummary(int items, int maximum) =>
      '$items 题 · 满分 $maximum 分';
  static String date(DateTime date) {
    final local = date.toLocal();
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${local.year}.${pad(local.month)}.${pad(local.day)}  ${pad(local.hour)}:${pad(local.minute)}';
  }

  static String evidence(int index, int earned, int maximum) =>
      '第 $index 题留下了 $earned / $maximum 分的步骤证据。可以从这道题核对方法。';
}
