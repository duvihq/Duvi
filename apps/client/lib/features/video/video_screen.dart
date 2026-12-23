import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import '../../ui/study_navigation.dart';
import '../../ui/study_text.dart';
import '../byok/byok_controller.dart';
import '../planner/concept_animation.dart';
import 'l10n/video_zh.dart';
import 'video_controller.dart';
import 'video_models.dart';
import 'video_panels.dart';

class VideoStudioScreen extends ConsumerStatefulWidget {
  const VideoStudioScreen({
    super.key,
    this.initialLessonId,
    this.review = false,
  });

  final String? initialLessonId;
  final bool review;

  @override
  ConsumerState<VideoStudioScreen> createState() => _VideoStudioScreenState();
}

class _VideoStudioScreenState extends ConsumerState<VideoStudioScreen> {
  late final Set<String> _missed;
  final TextEditingController _probeNote = TextEditingController();
  String? _selectedQuickAnswer;

  @override
  void initState() {
    super.initState();
    final progress = ref.read(videoStudioProvider);
    _missed = {
      for (final lesson in progress.lessons)
        for (final exercise in lesson.exercises)
          if (progress.needsReview(exercise)) exercise.id,
    };
    final initial = widget.initialLessonId;
    if (initial != null && initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(videoStudioProvider.notifier).selectLesson(initial);
        }
      });
    }
  }

  @override
  void dispose() {
    _probeNote.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(videoStudioProvider);
    final byokConfigured = ref.watch(byokProvider).config.isConfigured;
    final notifier = ref.read(videoStudioProvider.notifier);
    final lesson = state.activeLesson;
    final scene = lesson
        .scenes[state.activeSceneIndex.clamp(0, lesson.scenes.length - 1)];
    final compact = usesBottomBar(context);
    final review = widget.review && widget.initialLessonId == lesson.id;
    final practice = ChapterExercisesCard(
      exercises: review
          ? [
              ...lesson.exercises.where((e) => _missed.contains(e.id)),
              ...lesson.exercises.where((e) => !_missed.contains(e.id)),
            ]
          : lesson.exercises,
      state: state,
      onSelectChoice: notifier.selectExerciseChoice,
      onSubmit: notifier.submitExercise,
      onRetry: notifier.retryExercise,
    );

    return Scaffold(
      appBar: const DuviShellAppBar(activeIndex: 1),
      bottomNavigationBar: compact ? const StudyNavigation(1) : null,
      body: SafeArea(
        child: Pair(
          main: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (review) ...[practice, gap24],
              const SectionHeading(VideoZh.title, level: 1, style: title),
              gap8,
              const Text(VideoZh.subtitle, style: body),
              gap16,
              _LessonCatalogBar(
                lessons: state.lessons,
                activeId: lesson.id,
                onSelect: (id) {
                  _selectedQuickAnswer = null;
                  _probeNote.clear();
                  notifier.selectLesson(id);
                },
              ),
              gap16,
              _VideoPlayerCard(
                lesson: lesson,
                scene: scene,
                activeSceneIndex: state.activeSceneIndex,
                onSelectScene: notifier.selectScene,
              ),
              gap16,
              VideoFeedbackAndProbeCard(
                state: state,
                byokConfigured: byokConfigured,
                selectedQuickAnswer: _selectedQuickAnswer,
                probeNote: _probeNote,
                onPickFeedback: (kind) {
                  setState(() {
                    _selectedQuickAnswer = lesson.probeChoices.firstOrNull;
                    _probeNote.clear();
                  });
                  notifier.startFeedback(kind);
                },
                onSelectQuickAnswer: (value) =>
                    setState(() => _selectedQuickAnswer = value),
                onCancelProbe: notifier.cancelProbe,
                onSubmitProbe: (feedback) {
                  final parts = <String>[
                    ?_selectedQuickAnswer,
                    if (_probeNote.text.trim().isNotEmpty)
                      _probeNote.text.trim(),
                  ];
                  notifier.submitProbeAnswer(
                    feedback: feedback,
                    studentAnswer: parts.join('；'),
                  );
                },
              ),
            ],
          ),
          side: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ChapterTechniquesCard(lesson: lesson),
              if (!review) ...[gap24, practice],
            ],
          ),
        ),
      ),
    );
  }
}

class _LessonCatalogBar extends StatelessWidget {
  const _LessonCatalogBar({
    required this.lessons,
    required this.activeId,
    required this.onSelect,
  });

  final List<VideoLesson> lessons;
  final String activeId;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return Panel(
      padding: 16,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(VideoZh.catalogTitle, style: strong),
          gap8,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final lesson in lessons)
                ChoiceChip(
                  selectedColor: mint,
                  selected: lesson.id == activeId,
                  label: Text('${lesson.title} · v${lesson.version}'),
                  onSelected: (_) => onSelect(lesson.id),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _VideoPlayerCard extends StatelessWidget {
  const _VideoPlayerCard({
    required this.lesson,
    required this.scene,
    required this.activeSceneIndex,
    required this.onSelectScene,
  });

  final VideoLesson lesson;
  final VideoScene scene;
  final int activeSceneIndex;
  final ValueChanged<int> onSelectScene;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Label(
                VideoZh.versionBadge(lesson.version, lesson.depth),
                color: lesson.version > 1 ? mint : sun,
              ),
              Text(lesson.chapterLabel, style: caption),
            ],
          ),
          gap8,
          SectionHeading(lesson.title),
          const SizedBox(height: 4),
          Text(lesson.sourceStyle, style: caption.copyWith(color: teal)),
          gap16,
          ConceptAnimationPlayer(
            kind: lesson.animationKind,
            initialStep: scene.animationStep,
          ),
          gap16,
          const SectionHeading(
            VideoZh.storyboardTitle,
            style: strong,
            level: 3,
          ),
          gap8,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (i, item) in lesson.scenes.indexed)
                ChoiceChip(
                  label: Text(item.title),
                  selected: i == activeSceneIndex,
                  selectedColor: const Color(0xffe8e7ff),
                  onSelected: (_) => onSelectScene(i),
                ),
            ],
          ),
          gap16,
          StudyText(scene.narration, style: body),
          gap16,
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xffe5faf4),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Equation(scene.formula, style: strong),
          ),
        ],
      ),
    );
  }
}
