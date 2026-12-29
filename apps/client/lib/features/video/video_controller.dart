import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/learning_progress.dart';
import '../byok/byok_client.dart';
import '../byok/byok_controller.dart';
import '../planner/planner_controller.dart';
import 'l10n/video_zh.dart';
import 'video_catalog.dart';
import 'video_models.dart';
import 'video_progress.dart';
import 'video_response.dart';

final class VideoStudioState {
  const VideoStudioState({
    required this.lessons,
    required this.activeLessonId,
    this.activeSceneIndex = 0,
    this.adaptation = const VideoWatching(),
    this.selectedChoices = const {},
    this.submittedExercises = const {},
    this.retrying = const {},
    this.guidedLessons = const {},
  });

  final List<VideoLesson> lessons;
  final String activeLessonId;
  final int activeSceneIndex;
  final VideoAdaptationState adaptation;
  final Map<String, int> selectedChoices;
  final Set<String> submittedExercises;
  final Set<String> retrying;
  final Set<String> guidedLessons;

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
    Set<String>? guidedLessons,
  }) => VideoStudioState(
    lessons: lessons ?? this.lessons,
    activeLessonId: activeLessonId ?? this.activeLessonId,
    activeSceneIndex: activeSceneIndex ?? this.activeSceneIndex,
    adaptation: adaptation ?? this.adaptation,
    selectedChoices: selectedChoices ?? this.selectedChoices,
    submittedExercises: submittedExercises ?? this.submittedExercises,
    retrying: retrying ?? this.retrying,
    guidedLessons: guidedLessons ?? this.guidedLessons,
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
    final rawPaths = saved['paths'];
    final paths = rawPaths is Map<String, Object?>
        ? rawPaths
        : const <String, Object?>{};
    final guided = saved['guided'];
    final catalog = initialVideoCatalog();
    final lessons = [
      for (final lesson in catalog) restoreLesson(lesson, paths[lesson.id]),
    ];
    final active = lessons.where((l) => l.id == saved['lesson']).firstOrNull;
    final scene = saved['scene'];
    final answers = <String, int>{};
    for (final exercise in lessons.expand((l) => l.exercises)) {
      final answer = saved[exercise.id];
      if (answer is int && answer >= 0 && answer < exercise.choices.length) {
        answers[exercise.id] = answer;
      }
    }
    ref.listen(byokProvider.select((value) => value.config.activeProfile), (
      _,
      _,
    ) {
      if (state.adaptation is VideoRegenerating ||
          state.adaptation is VideoProbing ||
          state.adaptation is VideoAdaptationError) {
        cancelProbe();
      }
    });
    // A model draft is session-only. Keep the last resumable local lesson
    // and its cursor while the learner browses the temporary draft.
    final local = {for (final lesson in lessons) lesson.id: lesson};
    final positions = <String, int>{};
    listenSelf((_, next) {
      final current = next.activeLesson;
      if (current.canResume) {
        local[current.id] = current;
        positions[current.id] = next.activeSceneIndex;
      }
      store.save('video', {
        for (final id in next.retrying) id: store.read('video')[id],
        'lesson': current.id,
        'scene': positions[current.id] ?? 0,
        'paths': saveLessonPaths(local.values),
        'guided': next.guidedLessons.toList(),
        for (final id in next.submittedExercises) id: next.selectedChoices[id],
      });
    });
    return VideoStudioState(
      lessons: List.unmodifiable(lessons),
      activeLessonId: active?.id ?? lessons.first.id,
      activeSceneIndex:
          active != null &&
              scene is int &&
              (!paths.containsKey(active.id) || active.path != null)
          ? scene.clamp(0, active.scenes.length - 1)
          : 0,
      selectedChoices: answers,
      submittedExercises: answers.keys.toSet(),
      guidedLessons: {
        if (guided is List<Object?>)
          for (final lesson in lessons)
            if (guided.contains(lesson.id)) lesson.id,
      },
    );
  }

  void selectLesson(String lessonId) {
    if (!state.lessons.any((l) => l.id == lessonId)) return;
    state = state.copyWith(
      activeLessonId: lessonId,
      activeSceneIndex: lessonId == state.activeLessonId
          ? state.activeSceneIndex
          : 0,
      adaptation: const VideoWatching(),
    );
  }

  void selectScene(int index) {
    final maxIndex = state.activeLesson.scenes.length - 1;
    state = state.copyWith(activeSceneIndex: index.clamp(0, maxIndex));
  }

  void startFeedback(VideoFeedbackKind feedback) {
    final lesson = state.activeLesson;
    if (feedback == VideoFeedbackKind.tooFast ||
        feedback == VideoFeedbackKind.justRight) {
      state = state.copyWith(
        guidedLessons: feedback == VideoFeedbackKind.tooFast
            ? {...state.guidedLessons, lesson.id}
            : ({...state.guidedLessons}..remove(lesson.id)),
        adaptation: const VideoWatching(),
      );
      return;
    }
    final missed = lesson.exercises.where(state.needsReview).firstOrNull;
    final choice = state.selectedChoices[missed?.id];
    final suggestion = missed == null || choice == null
        ? null
        : reviewFocus(missed.id, choice);
    state = state.copyWith(
      adaptation: VideoProbing((
        feedback: feedback,
        focus: suggestion ?? lesson.path?.focus ?? lesson.focuses.first,
      )),
    );
  }

  void selectFocus(VideoFocus focus) {
    final probe = state.adaptation;
    if (probe is! VideoProbing || !state.activeLesson.focuses.contains(focus)) {
      return;
    }
    state = state.copyWith(
      adaptation: VideoProbing((feedback: probe.path.feedback, focus: focus)),
    );
  }

  void cancelProbe() {
    state = state.copyWith(adaptation: const VideoWatching());
  }

  void leaveStudio() {
    if (!ref.mounted) return;
    final pending = state.adaptation;
    if (pending is VideoWatching || pending is VideoAdapted) return;
    // A route may be disposed while Flutter is still building the next one.
    scheduleMicrotask(() {
      if (ref.mounted && identical(state.adaptation, pending)) cancelProbe();
    });
  }

  void useOriginalLesson() {
    final original = initialVideoCatalog().firstWhere(
      (l) => l.id == state.activeLessonId,
    );
    _replace(original, const VideoWatching());
    startFeedback(VideoFeedbackKind.justRight);
  }

  void explainMiss(ChapterExercise exercise) {
    final choice = state.selectedChoices[exercise.id];
    if (choice == null ||
        !state.activeLesson.exercises.contains(exercise) ||
        !state.submittedExercises.contains(exercise.id) ||
        choice == exercise.correctIndex) {
      return;
    }
    final focus = reviewFocus(exercise.id, choice);
    if (focus == null) return;
    final explanation = adaptLessonDeterministically(
      current: state.activeLesson,
      path: (feedback: VideoFeedbackKind.tooHard, focus: focus),
    );
    _showLesson(explanation);
  }

  void useLocalLesson() {
    final path = switch (state.adaptation) {
      VideoProbing(:final path) || VideoAdaptationError(:final path) => path,
      _ => null,
    };
    if (path == null) return;
    _showLesson(
      adaptLessonDeterministically(current: state.activeLesson, path: path),
    );
    _awardLesson();
  }

  void retryProbe() {
    if (state.adaptation case VideoAdaptationError(:final path)) {
      state = state.copyWith(adaptation: VideoProbing(path));
    }
  }

  Future<void> requestModelLesson(String note) async {
    final probe = state.adaptation;
    final current = state.activeLesson;
    final profile = ref.read(byokProvider).config.activeProfile;
    if (probe is! VideoProbing || profile == null) return;
    final request = VideoRegenerating(probe.path);
    state = state.copyWith(adaptation: request);
    final AiVideoAdaptation response;
    try {
      response = await ref
          .read(byokGatewayProvider)
          .adaptVideoLesson(
            profile: profile,
            request: VideoAdaptationRequest(
              lessonTitle: current.title,
              sourceStyle: VideoZh.original,
              currentDepth: current.depth.name,
              feedbackLabel: VideoZh.feedbackLabel(probe.path.feedback),
              probeQuestion: VideoZh.probeTitle,
              studentAnswer: [
                VideoZh.focusLabel(probe.path.focus),
                if (note.trim().isNotEmpty) note.trim(),
              ].join(' '),
            ),
          );
    } on Object {
      if (!ref.mounted || !identical(state.adaptation, request)) return;
      state = state.copyWith(
        adaptation: VideoAdaptationError(request.path, VideoZh.offlineError),
      );
      return;
    }
    if (!ref.mounted || !identical(state.adaptation, request)) return;
    final lesson = validateVideoResponse(current, response);
    if (lesson == null) {
      state = state.copyWith(
        adaptation: VideoAdaptationError(request.path, VideoZh.invalidResponse),
      );
      return;
    }
    _showLesson(lesson);
    _awardLesson();
  }

  void _awardLesson() {
    ref
        .read(plannerProvider.notifier)
        .awardOnce('lesson/${state.activeLessonId}', 30);
  }

  void _showLesson(VideoLesson lesson) => _replace(
    lesson,
    VideoAdapted(
      version: lesson.version,
      depth: lesson.depth,
      summary: lesson.adaptationLog!,
      usedByok: lesson.path == null,
    ),
  );

  void _replace(VideoLesson lesson, VideoAdaptationState adaptation) {
    state = state.copyWith(
      lessons: List.unmodifiable([
        for (final item in state.lessons) item.id == lesson.id ? lesson : item,
      ]),
      activeSceneIndex: 0,
      adaptation: adaptation,
    );
  }

  void selectExerciseChoice(String exerciseId, int choiceIndex) {
    final exercise = state.activeLesson.exercises
        .where((item) => item.id == exerciseId)
        .firstOrNull;
    if (exercise == null ||
        choiceIndex < 0 ||
        choiceIndex >= exercise.choices.length ||
        state.submittedExercises.contains(exerciseId)) {
      return;
    }
    state = state.copyWith(
      selectedChoices: {...state.selectedChoices, exerciseId: choiceIndex},
    );
  }

  void retryExercise(ChapterExercise exercise) {
    if (!state.activeLesson.exercises.contains(exercise) ||
        !state.submittedExercises.contains(exercise.id) ||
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
    if (chosen == null ||
        !state.activeLesson.exercises.contains(exercise) ||
        state.submittedExercises.contains(exercise.id)) {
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
