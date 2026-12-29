import '../planner/planner_models.dart';

enum VideoDepth { foundation, standard, advanced, olympiad }

enum VideoFeedbackKind { tooEasy, justRight, tooHard, moreExamples, tooFast }

enum VideoFocus {
  angle,
  coordinates,
  factorPair,
  signs,
  domain,
  roots,
  ratio,
  midpoint,
}

typedef VideoPath = ({VideoFeedbackKind feedback, VideoFocus focus});

final class VideoScene {
  const VideoScene({
    required this.title,
    required this.narration,
    this.formula,
    this.durationSeconds,
    required this.animationStep,
  });

  final String title;
  final String narration;
  final String? formula;
  final int? durationSeconds;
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
    required this.focuses,
    this.path,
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
  final List<VideoFocus> focuses;
  final VideoPath? path;
  final String? adaptationLog;

  bool get canResume => path != null || adaptationLog == null;

  VideoLesson adapt({
    required String sourceStyle,
    required int version,
    required VideoDepth depth,
    required List<VideoScene> scenes,
    required List<String> techniques,
    required String adaptationLog,
    VideoPath? path,
    List<String>? pitfalls,
  }) => VideoLesson(
    id: id,
    chapterLabel: chapterLabel,
    title: title,
    sourceStyle: sourceStyle,
    version: version,
    depth: depth,
    animationKind: animationKind,
    scenes: List.unmodifiable(scenes),
    techniques: List.unmodifiable(techniques),
    pitfalls: List.unmodifiable(pitfalls ?? this.pitfalls),
    exercises: exercises,
    focuses: focuses,
    path: path,
    adaptationLog: adaptationLog,
  );
}

sealed class VideoAdaptationState {
  const VideoAdaptationState();
}

final class VideoWatching extends VideoAdaptationState {
  const VideoWatching();
}

final class VideoProbing extends VideoAdaptationState {
  const VideoProbing(this.path);
  final VideoPath path;
}

final class VideoRegenerating extends VideoAdaptationState {
  const VideoRegenerating(this.path);
  final VideoPath path;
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
  const VideoAdaptationError(this.path, this.message);
  final VideoPath path;
  final String message;
}
