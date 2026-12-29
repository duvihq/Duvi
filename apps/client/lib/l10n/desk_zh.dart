import '../core/domain/study_plan.dart';

abstract final class Zh {
  static const desk = '我的书桌',
      plan = '学习计划',
      navPlan = '学习规划',
      navVideos = '教学视频',
      navCapture = '拍卷诊断',
      history = '成长记录',
      subject = '高中数学',
      edition = '人教 A 版 · 高一',
      sample = '示例学生',
      subjects = '我的学科',
      other = ['语文', '英语', '物理', '化学', '生物'],
      pending = '暂未开放',
      close = '关闭',
      today = '今日计划',
      review = '待复习',
      example = '示例',
      headline = '今天，从一道题开始',
      sub = '拍下批改过的试卷，找出做错的步骤。',
      capture = '拍卷诊断',
      demo = '体验样卷',
      viewPlan = '全部计划',
      continueRead = '开始复习',
      angle = '角平分线与中线',
      clue = '同一个顶点出发，两条线一定重合吗？',
      matched = '已诊断',
      result = '查看诊断',
      school = '课堂同步',
      sync = '复习本章，预习下一章',
      finalChapter = '复习必修最后一章',
      change = '调整时间',
      done = '完成',
      empty = '今天的任务已完成',
      clear = '今天没有待办，看看接下来的安排吧。',
      skip = '今天跳过',
      restore = '撤销跳过',
      free = '暂无任务',
      forecast = '按每天完成计划预估，只列本次任务。全部完成后，次日重新安排。新的诊断会更新计划。',
      dayScope = '两个学习方向共用每日预算。用时和跳过记录按本机日期重置。',
      roundDone = '本次任务已排完',
      budgetLimit = '今天剩余时间不够',
      afterRepair = '先完成专项修复，再复测',
      priority = '先修复错题，再做五题复测，最后预习。',
      restart = '新同学？从诊断测验开始',
      reset = '清除本次纸面记录',
      before = '计划调整',
      noChange = '计划不变，现有任务已覆盖本次内容。',
      added = '新增',
      less = '缩短',
      longer = '延长',
      save = '保存',
      adjust = '每天留多少时间学数学？',
      all = '全部',
      next = '下一步',
      estimated = '预计',
      noReview = '今天的复习已完成',
      repeat = '再看一次',
      week = '本周安排',
      day = '今天',
      future = '未来 7 天 · 按当前计划预估',
      info =
          '手动录入时照片留在本机。使用 BYOK 或学校服务时，照片会发送到对应服务。清除本机记录不会撤回已发送的照片。测验成绩在成长记录中单独管理。',
      newPaper = '上次诊断',
      record = '本次记录',
      confirm = '确认',
      noHistory = '做完五题，看看今天学什么。',
      settings = '学习设置',
      minutes = '分钟';
  static const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  static const tasks = ['平面向量基础', '角平分线专项修复', '五题复测'];
  static String task(StudyTask task, Chapter school) {
    if (task != StudyTask.preview) return tasks[task.index];
    return school.next == null
        ? '复习 · ${chapters[school.index]}'
        : '预习 · ${chapters[school.next!.index]}';
  }

  static String name(Allocation a) => task(a.task, a.school ?? Chapter.vectors);
  static String reason(Allocation a, StudyDay day) {
    if (a.school != null) return '课堂同步 · ${chapter(a.lesson!)}';
    final reason = reasons[a.task.index];
    final percent = switch (a.task) {
      StudyTask.review => day.evidence?.reviewPercent,
      StudyTask.repair => day.applicableRepairPercent,
      _ => null,
    };
    if (percent != null) {
      final pace = percent < masteryThreshold ? '完整复习' : '缩短复习';
      return '上次复测本项得分率 $percent%，$pace。$reason';
    }
    if (a.task == StudyTask.repair &&
        !day.paperNeedsRepair &&
        day.evidence != null) {
      return '上次复测没有本项分数，按总得分率 ${day.percent}% 安排检查。$reason';
    }
    return reason;
  }

  static String used(int n) => '已完成约 ${duration(n)}';
  static String skipTask(String task) => '今天跳过：$task';
  static String deferred(String name, int days, String reason) =>
      '$name · $reason，预计${days == 1 ? '明天' : '$days 天后'}安排';
  static const reasons = [
    '先回顾单位向量，为角平分线作准备',
    '辨别中线与角平分线，重新画出辅助线',
    '检验向量运算和辅助线的选择',
  ];
  static const chapters = [
    '集合与常用逻辑用语',
    '一元二次函数、方程和不等式',
    '函数的概念与性质',
    '指数函数与对数函数',
    '三角函数',
    '平面向量及其应用',
    '复数',
    '立体几何初步',
    '统计',
    '概率',
  ];
  static String notices(String version) => 'Duvi $version · 开源许可';
  static String date(DateTime d) =>
      '${d.month}月${d.day}日   星期${weekdays[d.weekday - 1]}';
  static String duration(int n) => '$n 分钟';
  static String summary(int n, int count) => '$count 项任务 · 预计 $n 分钟';
  static String remaining(StudyDay d) => '待完成 ${duration(total(d.plan))}';
  static String dailyBudget(int minutes) => '每天 ${duration(minutes)}';
  static String chapter(Chapter c) =>
      '第 ${c.index + 1} 章 · ${chapters[c.index]}';
  static String changeLine(Allocation a, int? old) =>
      '${old == null
          ? added
          : old > a.minutes
          ? less
          : longer}  ·  ${name(a)}  ${old == null ? '' : '$old → '}${duration(a.minutes)}';
}
