abstract final class LessonStepsZh {
  static const title = '按本节评分点练习';
  static const detail = '选一个步骤，做两道变式。练习不计分，也不会自动完成本课。';
  static const checking = '正在核对本机复测记录…';
  static const reload = '未能读取本机复测记录，点此重试';
  static const changed = '本机复测记录有变化，已更新本节练习。';
  static String source(String date, String name, int mastery) =>
      '最近保存的复测 · $date\n$name · 本项得分率 $mastery%';
  static String step(int number, int points, bool recovered) =>
      recovered ? '第 $number 题 · 已得分，待隔日复测' : '第 $number 题 · 未得分 0 / $points 分';
  static String start(String label, bool recovered) =>
      recovered ? '回顾 · $label' : '练习 · $label';
}
