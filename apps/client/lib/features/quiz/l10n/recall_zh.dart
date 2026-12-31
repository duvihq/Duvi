import '../quiz_recall.dart';
import 'quiz_zh.dart';

abstract final class RecallZh {
  static const title = '隔日回顾';
  static const schedule = '订正后，换一天做五题复测，看看这一步能否再次得分。按本机日期计算。变式题不更新记录。';
  static const method = '这里只对比评分步骤。沿用前面结果得到的方法分也计入。';
  static const continueSet = '继续回顾其他步骤';
  static const retestNotice = '正式复测会更新记录和计划。订正当天再次得分仍要隔日复测。';
  static String pending(int count) => '待隔日复测 · $count 步';
  static String checked(int count) => '隔日再次得分 · $count 步';
  static String review(int count) => '回顾 $count 道变式题';
  static String more(int count) => '查看另外 $count 步';
  static String label(int number, String step) => '第 $number 题 · $step';
  static String reason(int number, String step) =>
      '回顾已得分的步骤 · ${label(number, step)}';
  static String evidence(RecoveredStep step) {
    final loss = QuizZh.date(step.missedAt);
    final recovery = QuizZh.date(step.recoveredAt);
    final points = step.current.step.points;
    final check = step.checkedAt;
    final next = localQuizDay(step.recoveredAt).add(const Duration(days: 1));
    final status = check == null
        ? '建议从 ${next.toIso8601String().split('T').first.replaceAll('-', '.')} 起再测'
        : '${QuizZh.date(check)} 再得 $points 分';
    return '$loss 失分\n$recovery 得 $points 分\n$status';
  }
}
