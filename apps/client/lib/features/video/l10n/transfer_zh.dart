abstract final class TransferZh {
  static const start = '换一道题检验';
  static const title = '同类题练习';
  static const note = '两步都填整数。这里不计分，练习不会清除原题的错题提醒，也不会保存你的输入。';
  static const focus = '看原题提示';
  static const invalid = '请填写整数';
  static const check = '核对两步';
  static const another = '再换一道';
  static const retry = '回去重做原题';
  static const review = '回看相关例题';
  static const reminder = '回到原题并答对后，错题提醒才会消失。';
  static String sign(String label) => '切换正负号 · $label';
  static String prompt(int index, int count) => '第 $index / $count 题';
  static String result(int passed) => '答对 $passed / 2 步';
  static String feedback(String step, int answer, int expected) =>
      answer == expected
      ? '$step · $answer，正确'
      : '$step · 填了 $answer，应为 $expected';
}
