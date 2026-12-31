abstract final class DailyEntryZh {
  static const loading = '正在读取本机学习记录…';
  static const firstQuiz = '先做五题，安排今天的学习';
  static const scope = '角平分线与平面向量 · 离线练习';
  static const retest = '进入五题复测';
  static const lesson = '开始学习';
  static const plan = '查看学习计划';
  static const later = '查看后续安排，或调整每天的学习时间。';
  static const nextRound = '明天将开启新一轮学习。';

  static String next(String name) => '今日下一步 · $name';
  static String detail(String duration, String reason) =>
      '约 $duration · $reason';
}
