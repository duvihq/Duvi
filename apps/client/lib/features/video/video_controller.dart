import 'package:flutter_riverpod/flutter_riverpod.dart';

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
  });

  factory VideoStudioState.initial() {
    final catalog = initialVideoCatalog();
    return VideoStudioState(
      lessons: catalog,
      activeLessonId: catalog.first.id,
    );
  }

  final List<VideoLesson> lessons;
  final String activeLessonId;
  final int activeSceneIndex;
  final VideoAdaptationState adaptation;
  final Map<String, int> selectedChoices;
  final Set<String> submittedExercises;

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
  }) => VideoStudioState(
    lessons: lessons ?? this.lessons,
    activeLessonId: activeLessonId ?? this.activeLessonId,
    activeSceneIndex: activeSceneIndex ?? this.activeSceneIndex,
    adaptation: adaptation ?? this.adaptation,
    selectedChoices: selectedChoices ?? this.selectedChoices,
    submittedExercises: submittedExercises ?? this.submittedExercises,
  );
}

final videoStudioProvider =
    NotifierProvider<VideoStudioController, VideoStudioState>(
      VideoStudioController.new,
    );

class VideoStudioController extends Notifier<VideoStudioState> {
  @override
  VideoStudioState build() => VideoStudioState.initial();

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

    state = state.copyWith(adaptation: VideoRegenerating(feedback: feedback));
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
      if (!ref.mounted) return;
      final base = adaptLessonDeterministically(
        current: current,
        feedback: feedback,
        studentAnswer: cleanAnswer,
      );
      final customScenes = <VideoScene>[];
      final count = response.sceneTitles.length < response.sceneNarrations.length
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
        scenes: customScenes.isEmpty ? base.scenes : List.unmodifiable(customScenes),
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
      if (!ref.mounted) return;
      state = state.copyWith(adaptation: VideoAdaptationError(error.message));
    } on Object {
      if (!ref.mounted) return;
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
    ref.read(plannerProvider.notifier).awardXp(30);
  }

  void selectExerciseChoice(String exerciseId, int choiceIndex) {
    if (state.submittedExercises.contains(exerciseId)) return;
    state = state.copyWith(
      selectedChoices: {...state.selectedChoices, exerciseId: choiceIndex},
    );
  }

  void submitExercise(ChapterExercise exercise) {
    final chosen = state.selectedChoices[exercise.id];
    if (chosen == null || state.submittedExercises.contains(exercise.id)) return;
    state = state.copyWith(
      submittedExercises: {...state.submittedExercises, exercise.id},
    );
    if (chosen == exercise.correctIndex) {
      ref.read(plannerProvider.notifier).awardXp(exercise.xpReward);
    }
  }
}
