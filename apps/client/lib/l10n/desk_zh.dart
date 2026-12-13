import '../core/domain/study_plan.dart';

abstract final class Zh {
  static const desk = '我的书桌',
      plan = '学习计划',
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
      sync = '复习本章，预习下一节',
      change = '调整时间',
      done = '完成',
      empty = '今天的任务已完成',
      restart = '新同学？从诊断测验开始',
      reset = '清除本次纸面记录',
      before = '计划调整',
      noChange = '计划不变，现有任务已覆盖本次内容。',
      removed = '移出',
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
      info = '个人照片仅用于本次核对，不上传。刷新后会清除纸面记录；测验成绩在成长记录中单独管理。',
      newPaper = '上次诊断',
      record = '本次记录',
      confirm = '确认',
      noHistory = '先完成五题诊断，再决定今天学什么。',
      settings = '学习设置',
      notices = 'Duvi 0.1.0 · 开源许可',
      minutes = '分钟';
  static const weekdays = ['一', '二', '三', '四', '五', '六', '日'];
  static const tasks = ['平面向量基础', '角平分线专项修复', '五题巩固测验', '空间几何体初探'];
  static const reasons = [
    '先回顾单位向量，为角平分线作准备',
    '辨别中线与角平分线，重新画出辅助线',
    '检验向量运算和辅助线的选择',
    '跟上人教 A 版进度，认识棱柱与棱锥',
  ];
  static const chapters = [
    '集合与常用逻辑用语',
    '一元二次函数、方程和不等式',
    '函数的概念与性质',
    '指数函数与对数函数',
    '三角函数',
    '平面向量及其应用',
    '立体几何初步',
    '统计',
    '概率',
  ];
  static String date(DateTime d) =>
      '${d.month}月${d.day}日   星期${weekdays[d.weekday - 1]}';
  static String duration(int n) => '$n 分钟';
  static String summary(int n, int count) => '$count 项任务 · 预计 $n 分钟';
  static String remaining(StudyDay d) =>
      '已安排 ${total(d.plan)} / ${d.budget} 分钟';
  static String chapter(Chapter c) =>
      '第 ${c.index + 1} 章  ·  ${chapters[c.index]}';
  static String changeLine(Allocation a, int? old) =>
      '${old == null
          ? added
          : old > a.minutes
          ? less
          : longer}  ·  ${tasks[a.task.index]}  ${old == null ? '' : '$old → '}${duration(a.minutes)}';
}
