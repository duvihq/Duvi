import '../video_models.dart';

abstract final class VideoZh {
  static const title = 'AI 教学视频',
      subtitle = '四节原创动画课可离线学习。调整讲解方式，或从错题回到分步例解。',
      catalogTitle = '选择章节',
      original = 'Duvi 原创 · 本机基础讲稿',
      storyboardTitle = '分镜讲稿与公式',
      diagram = '章节概念动画 · 示意数据与例题独立',
      feedbackTitle = '调整这节课',
      feedbackHint = '太快可以逐步展开。选择难度或例题后，再指定想看的内容。',
      probeTitle = '想重点看哪一步？',
      probeInputLabel = '给模型的补充说明（可选）',
      probeSubmit = '使用本机讲解',
      probeCancel = '先继续看当前版本',
      modelSubmit = '发送给已配置的模型',
      modelNotice = '仅发送到模型时，会传出本课信息、所选内容与补充说明。请勿填写个人信息。模型讲稿仅在当前会话使用。',
      regenerating = '正在请求模型讲稿…',
      stopWaiting = '停止等待',
      stopNotice = '停止后将忽略返回内容，已发出的请求仍可能计费。',
      offlineError = '暂时无法获取讲稿。可直接使用本机讲解，或检查模型设置后重试。',
      invalidResponse = '模型讲稿不完整或格式有误。当前课程已保留。',
      retryModel = '重新选择并确认发送',
      adaptedBannerTitle = '已调整本节讲解',
      byokBadge = 'BYOK 模型讲稿',
      modelSource = '模型讲稿 · 仅本次会话，请核对关键步骤',
      localBadge = '本机原创例解',
      techniquesTitle = '本章节学习技巧总结',
      coreMethodsLabel = '核心通法与技巧',
      pitfallsLabel = '高频易错避坑',
      exercisesTitle = '章节习题练习',
      exercisesHint = '提交后查看解析。答错可看同类例题，再回到原题作答。',
      retry = '重新作答',
      checkAnswer = '提交本题',
      correct = '回答正确 · +20 积分',
      incorrect = '再想想，看看下方解析',
      explanationLabel = '解题思路',
      fullQuizCta = '进入完整五题测验',
      originalLesson = '恢复原课',
      practice = '去做章节题',
      returnToMiss = '回到错题',
      review = '看同类题分步讲解',
      nextScene = '下一段',
      previousScene = '上一段',
      guided = '逐步展开 · 按自己的节奏看讲解',
      showReasoning = '看讲解',
      showFormula = '看算式',
      normalPace = '直接看完整步骤',
      retained = '已保留当前讲稿和进度';

  static String versionBadge(int version, VideoDepth depth) =>
      'v$version · ${depthLabel(depth)}';

  static String depthLabel(VideoDepth depth) => switch (depth) {
    VideoDepth.foundation => '基础入门版',
    VideoDepth.standard => '同步巩固版',
    VideoDepth.advanced => '进阶拔高版',
    VideoDepth.olympiad => '压轴竞赛版',
  };

  static String feedbackLabel(VideoFeedbackKind kind) => switch (kind) {
    VideoFeedbackKind.tooEasy => '太基础了，想加深',
    VideoFeedbackKind.justRight => '节奏刚好合适',
    VideoFeedbackKind.tooHard => '有点听不懂，讲细点',
    VideoFeedbackKind.moreExamples => '再看同类例题',
    VideoFeedbackKind.tooFast => '太快了，逐步讲',
  };

  static String focusLabel(VideoFocus focus) => switch (focus) {
    VideoFocus.angle => '夹角与数量积',
    VideoFocus.coordinates => '坐标与垂直条件',
    VideoFocus.factorPair => '找出合适的因数对',
    VideoFocus.signs => '判断括号里的正负号',
    VideoFocus.domain => '先看原分母的限制',
    VideoFocus.roots => '去分母与检验增根',
    VideoFocus.ratio => '配对邻边与分配总长',
    VideoFocus.midpoint => '区分角平分线和中线',
  };

  static String localSource(VideoPath path) =>
      'Duvi 原创 · ${focusLabel(path.focus)}';

  static String localSummary(VideoPath path) {
    final detail = switch (path.feedback) {
      VideoFeedbackKind.tooHard => '从概念讲起，分步代入，再检查易错点。',
      VideoFeedbackKind.moreExamples => '先看一题的完整过程，再对比条件变化后的做法。',
      VideoFeedbackKind.tooEasy => '从进阶问题入手，把已有方法用在新的条件下。',
      VideoFeedbackKind.tooFast => guided,
      VideoFeedbackKind.justRight => retained,
    };
    return '${focusLabel(path.focus)} · $detail';
  }
}
