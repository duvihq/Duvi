import '../video_models.dart';

abstract final class VideoZh {
  static const title = 'AI 教学视频',
      subtitle = '结合教材与优质教学风格生成，根据你的听课反馈和 AI 追问实时调整讲解深度',
      catalogTitle = '点击选择章节视频学习',
      playerTitle = '正在学习',
      storyboardTitle = '分镜讲稿与公式',
      feedbackTitle = '视频内容反馈（AI 动态调优）',
      feedbackHint = '觉得太基础或没听懂？点击下方反馈，AI 会先向你提一个定位问题，再按你的回答重写视频内容。',
      probeTitle = 'AI 追问定位中',
      probeInputLabel = '也可以补充你的思路或想学的题型（可选）',
      probeSubmit = '提交回答并重生成视频',
      probeCancel = '先继续看当前版本',
      regenerating = 'AI 正在根据你的反馈重新生成教学视频…',
      adaptedBannerTitle = '教学视频已升级定制',
      byokBadge = 'BYOK AI 实时生成',
      localBadge = '智能教研模板定制',
      techniquesTitle = '本章节学习技巧总结',
      coreMethodsLabel = '核心通法与技巧',
      pitfallsLabel = '高频易错避坑',
      exercisesTitle = '章节习题练习',
      exercisesHint = '边学边练：选择答案后立即批改并查看分步解析，答对赢取成长积分。',
      retry = '重新作答',
      checkAnswer = '提交本题',
      correct = '回答正确 · +20 积分',
      incorrect = '再想想，看看下方解析',
      explanationLabel = '解题思路',
      fullQuizCta = '进入完整五题测验',
      connectByokHint = '提示：接入 BYOK（WorkBuddy / 自定义模型）后，AI 会按你的真实回答实时编写个性化视频讲稿。';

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
    VideoFeedbackKind.moreExamples => '想要更多压轴例题',
  };
}
