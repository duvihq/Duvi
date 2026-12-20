import '../planner/planner_models.dart';

enum VideoDepth { foundation, standard, advanced, olympiad }

enum VideoFeedbackKind { tooEasy, justRight, tooHard, moreExamples }

final class VideoScene {
  const VideoScene({
    required this.title,
    required this.narration,
    required this.formula,
    required this.durationSeconds,
    required this.animationStep,
  });

  final String title;
  final String narration;
  final String formula;
  final int durationSeconds;
  final int animationStep;
}

final class ChapterExercise {
  const ChapterExercise({
    required this.id,
    required this.prompt,
    required this.choices,
    required this.correctIndex,
    required this.explanation,
    this.xpReward = 20,
  });

  final String id;
  final String prompt;
  final List<String> choices;
  final int correctIndex;
  final String explanation;
  final int xpReward;
}

final class VideoLesson {
  const VideoLesson({
    required this.id,
    required this.chapterLabel,
    required this.title,
    required this.sourceStyle,
    required this.version,
    required this.depth,
    required this.animationKind,
    required this.scenes,
    required this.techniques,
    required this.pitfalls,
    required this.exercises,
    required this.probeQuestion,
    required this.probeChoices,
    this.adaptationLog,
  });

  final String id;
  final String chapterLabel;
  final String title;
  final String sourceStyle;
  final int version;
  final VideoDepth depth;
  final ConceptAnimationKind animationKind;
  final List<VideoScene> scenes;
  final List<String> techniques;
  final List<String> pitfalls;
  final List<ChapterExercise> exercises;
  final String probeQuestion;
  final List<String> probeChoices;
  final String? adaptationLog;

  VideoLesson copyWith({
    String? sourceStyle,
    int? version,
    VideoDepth? depth,
    List<VideoScene>? scenes,
    List<String>? techniques,
    List<String>? pitfalls,
    String? adaptationLog,
  }) => VideoLesson(
    id: id,
    chapterLabel: chapterLabel,
    title: title,
    sourceStyle: sourceStyle ?? this.sourceStyle,
    version: version ?? this.version,
    depth: depth ?? this.depth,
    animationKind: animationKind,
    scenes: scenes ?? this.scenes,
    techniques: techniques ?? this.techniques,
    pitfalls: pitfalls ?? this.pitfalls,
    exercises: exercises,
    probeQuestion: probeQuestion,
    probeChoices: probeChoices,
    adaptationLog: adaptationLog ?? this.adaptationLog,
  );
}

sealed class VideoAdaptationState {
  const VideoAdaptationState();
}

final class VideoWatching extends VideoAdaptationState {
  const VideoWatching();
}

final class VideoProbing extends VideoAdaptationState {
  const VideoProbing({
    required this.feedback,
    required this.probePrompt,
    required this.quickAnswers,
  });

  final VideoFeedbackKind feedback;
  final String probePrompt;
  final List<String> quickAnswers;
}

final class VideoRegenerating extends VideoAdaptationState {
  const VideoRegenerating({required this.feedback});
  final VideoFeedbackKind feedback;
}

final class VideoAdapted extends VideoAdaptationState {
  const VideoAdapted({
    required this.version,
    required this.depth,
    required this.summary,
    required this.usedByok,
  });

  final int version;
  final VideoDepth depth;
  final String summary;
  final bool usedByok;
}

final class VideoAdaptationError extends VideoAdaptationState {
  const VideoAdaptationError(this.message);
  final String message;
}

VideoDepth parseVideoDepth(String raw, VideoDepth fallback) =>
    switch (raw.trim().toLowerCase()) {
      'foundation' => VideoDepth.foundation,
      'standard' => VideoDepth.standard,
      'advanced' => VideoDepth.advanced,
      'olympiad' => VideoDepth.olympiad,
      _ => fallback,
    };
