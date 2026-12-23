import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/learning_progress.dart';
import '../byok/byok_client.dart';
import '../byok/byok_controller.dart';
import '../planner/planner_controller.dart';
import 'l10n/video_zh.dart';
import 'video_catalog.dart';
import 'video_models.dart';

final class VideoStudioState {
  const VideoStudioState({
    required this.lessons,
    required this.activeLessonId,
    this.activeSceneIndex = 0,
    this.adaptation = const VideoWatching(),
    this.selectedChoices = const {},
    this.submittedExercises = const {},
    this.retrying = const {},
  });

  factory VideoStudioState.initial() {
    final catalog = initialVideoCatalog();
    return VideoStudioState(lessons: catalog, activeLessonId: catalog.first.id);
  }

  final List<VideoLesson> lessons;
  final String activeLessonId;
  final int activeSceneIndex;
  final VideoAdaptationState adaptation;
  final Map<String, int> selectedChoices;
  final Set<String> submittedExercises;
  final Set<String> retrying;

  bool needsReview(ChapterExercise exercise) =>
      retrying.contains(exercise.id) ||
      (submittedExercises.contains(exercise.id) &&
          selectedChoices[exercise.id] != exercise.correctIndex);

  Iterable<VideoLesson> get reviewLessons =>
      lessons.where((lesson) => lesson.exercises.any(needsReview));

  VideoLesson get activeLesson => lessons.firstWhere(
    (l) => l.id == activeLessonId,
    orElse: () => lessons.first,
  );

  VideoStudioState copyWith({
    List<VideoLesson>? lessons,
    String? activeLessonId,
    int? activeSceneIndex,
    VideoAdaptationState? adaptation,
    Map<String, int>? selectedChoices,
    Set<String>? submittedExercises,
    Set<String>? retrying,
  }) => VideoStudioState(
    lessons: lessons ?? this.lessons,
    activeLessonId: activeLessonId ?? this.activeLessonId,
    activeSceneIndex: activeSceneIndex ?? this.activeSceneIndex,
    adaptation: adaptation ?? this.adaptation,
    selectedChoices: selectedChoices ?? this.selectedChoices,
    submittedExercises: submittedExercises ?? this.submittedExercises,
    retrying: retrying ?? this.retrying,
  );
}

final videoStudioProvider =
    NotifierProvider<VideoStudioController, VideoStudioState>(
      VideoStudioController.new,
    );

class VideoStudioController extends Notifier<VideoStudioState> {
  @override
  VideoStudioState build() {
    final store = ref.read(progressProvider);
    final saved = store.read('video');
    final initial = VideoStudioState.initial();
    final lesson =
        initial.lessons.where((l) => l.id == saved['lesson']).firstOrNull ??
        initial.activeLesson;
    final scene = saved['scene'];
    final answers = <String, int>{};
    for (final exercise in initial.lessons.expand((l) => l.exercises)) {
      final answer = saved[exercise.id];
      if (answer is int && answer >= 0 && answer < exercise.choices.length) {
        answers[exercise.id] = answer;
      }
    }
    listenSelf((_, next) {
      store.save('video', {
        for (final id in next.retrying) id: store.read('video')[id],
        'lesson': next.activeLessonId,
        'scene': next.activeLesson.version == initial.activeLesson.version
            ? next.activeSceneIndex
            : 0,
        for (final id in next.submittedExercises) id: next.selectedChoices[id],
      });
    });
    return initial.copyWith(
      activeLessonId: lesson.id,
      activeSceneIndex: scene is int
          ? scene.clamp(0, lesson.scenes.length - 1)
          : 0,
      selectedChoices: answers,
      submittedExercises: answers.keys.toSet(),
    );
  }

  void selectLesson(String lessonId) {
    if (!state.lessons.any((l) => l.id == lessonId)) return;
    state = state.copyWith(
      activeLessonId: lessonId,
      activeSceneIndex: 0,
      adaptation: const VideoWatching(),
    );
  }

  void selectScene(int index) {
    final maxIndex = state.activeLesson.scenes.length - 1;
    state = state.copyWith(activeSceneIndex: index.clamp(0, maxIndex));
  }

  void startFeedback(VideoFeedbackKind feedback) {
    final lesson = state.activeLesson;
    state = state.copyWith(
      adaptation: VideoProbing(
        feedback: feedback,
        probePrompt: lesson.probeQuestion,
        quickAnswers: lesson.probeChoices,
      ),
    );
  }

  void cancelProbe() {
    state = state.copyWith(adaptation: const VideoWatching());
  }

  Future<void> submitProbeAnswer({
    required VideoFeedbackKind feedback,
    required String studentAnswer,
  }) async {
    final current = state.activeLesson;
    final cleanAnswer = studentAnswer.trim().isEmpty
        ? VideoZh.feedbackLabel(feedback)
        : studentAnswer.trim();
    final activeProfile = ref.read(byokProvider).config.activeProfile;
    if (activeProfile == null) {
      final upgraded = adaptLessonDeterministically(
        current: current,
        feedback: feedback,
        studentAnswer: cleanAnswer,
      );
      _applyUpgradedLesson(
        upgraded,
        summary: upgraded.adaptationLog ?? VideoZh.adaptedBannerTitle,
        usedByok: false,
      );
      return;
    }

    final request = VideoRegenerating(feedback: feedback);
    state = state.copyWith(adaptation: request);
    try {
      final response = await ref
          .read(byokGatewayProvider)
          .adaptVideoLesson(
            profile: activeProfile,
            request: VideoAdaptationRequest(
              lessonTitle: current.title,
              sourceStyle: current.sourceStyle,
              currentDepth: current.depth.name,
              feedbackLabel: VideoZh.feedbackLabel(feedback),
              probeQuestion: current.probeQuestion,
              studentAnswer: cleanAnswer,
            ),
          );
      if (!ref.mounted || !identical(state.adaptation, request)) return;
      final base = adaptLessonDeterministically(
        current: current,
        feedback: feedback,
        studentAnswer: cleanAnswer,
      );
      final customScenes = <VideoScene>[];
      final count =
          response.sceneTitles.length < response.sceneNarrations.length
          ? response.sceneTitles.length
          : response.sceneNarrations.length;
      for (var i = 0; i < count; i++) {
        final fallbackScene = base.scenes[i % base.scenes.length];
        customScenes.add(
          VideoScene(
            title: response.sceneTitles[i],
            narration: response.sceneNarrations[i],
            formula: fallbackScene.formula,
            durationSeconds: fallbackScene.durationSeconds,
            animationStep: (i + 1).clamp(0, 3),
          ),
        );
      }
      final upgraded = base.copyWith(
        depth: parseVideoDepth(response.recommendedDepth, base.depth),
        sourceStyle: 'BYOK (${activeProfile.model}) · v${base.version} 实时定制',
        scenes: customScenes.isEmpty
            ? base.scenes
            : List.unmodifiable(customScenes),
        techniques: response.techniques.isEmpty
            ? base.techniques
            : List.unmodifiable(response.techniques),
        adaptationLog: response.changeSummary,
      );
      _applyUpgradedLesson(
        upgraded,
        summary: response.changeSummary,
        usedByok: true,
      );
    } on ByokGatewayException catch (error) {
      if (!ref.mounted || !identical(state.adaptation, request)) return;
      state = state.copyWith(adaptation: VideoAdaptationError(error.message));
    } on Object {
      if (!ref.mounted || !identical(state.adaptation, request)) return;
      final fallback = adaptLessonDeterministically(
        current: current,
        feedback: feedback,
        studentAnswer: cleanAnswer,
      );
      _applyUpgradedLesson(
        fallback,
        summary: fallback.adaptationLog ?? VideoZh.adaptedBannerTitle,
        usedByok: false,
      );
    }
  }

  void _applyUpgradedLesson(
    VideoLesson upgraded, {
    required String summary,
    required bool usedByok,
  }) {
    final updatedLessons = [
      for (final item in state.lessons)
        item.id == upgraded.id ? upgraded : item,
    ];
    state = state.copyWith(
      lessons: List.unmodifiable(updatedLessons),
      activeSceneIndex: 0,
      adaptation: VideoAdapted(
        version: upgraded.version,
        depth: upgraded.depth,
        summary: summary,
        usedByok: usedByok,
      ),
    );
    ref.read(plannerProvider.notifier).awardOnce('lesson/${upgraded.id}', 30);
  }

  void selectExerciseChoice(String exerciseId, int choiceIndex) {
    if (state.submittedExercises.contains(exerciseId)) return;
    state = state.copyWith(
      selectedChoices: {...state.selectedChoices, exerciseId: choiceIndex},
    );
  }

  void retryExercise(ChapterExercise exercise) {
    if (!state.submittedExercises.contains(exercise.id) ||
        state.selectedChoices[exercise.id] == exercise.correctIndex) {
      return;
    }
    state = state.copyWith(
      retrying: {...state.retrying, exercise.id},
      selectedChoices: {...state.selectedChoices}..remove(exercise.id),
      submittedExercises: {...state.submittedExercises}..remove(exercise.id),
    );
  }

  void submitExercise(ChapterExercise exercise) {
    final chosen = state.selectedChoices[exercise.id];
    if (chosen == null || state.submittedExercises.contains(exercise.id)) {
      return;
    }
    state = state.copyWith(
      retrying: {...state.retrying}..remove(exercise.id),
      submittedExercises: {...state.submittedExercises, exercise.id},
    );
    if (chosen == exercise.correctIndex) {
      ref
          .read(plannerProvider.notifier)
          .awardOnce('exercise/${exercise.id}', exercise.xpReward);
    }
  }
}
