import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import '../../ui/study_navigation.dart';
import '../../ui/study_text.dart';
import '../planner/concept_animation.dart';
import 'l10n/video_zh.dart';
import 'video_catalog.dart';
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
  var _player = GlobalKey();
  var _feedback = GlobalKey();
  final _exercises = <String, GlobalKey>{};
  bool? _compact;
  late final VideoStudioController _controller;
  late final Set<String> _missed;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(videoStudioProvider.notifier);
    final progress = ref.read(videoStudioProvider);
    _missed = {
      for (final lesson in progress.lessons)
        for (final exercise in lesson.exercises)
          if (progress.needsReview(exercise)) exercise.id,
    };
    final initial = widget.initialLessonId;
    if (initial != null && initial.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.selectLesson(initial);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final compact = usesBottomBar(context);
    if (_compact != null && compact != _compact) {
      // A covered desktop pane cannot carry its semantics into a phone list.
      _player = GlobalKey();
      _feedback = GlobalKey();
      _exercises.clear();
    }
    _compact = compact;
  }

  @override
  void dispose() {
    _controller.leaveStudio();
    super.dispose();
  }

  void _reveal(GlobalKey target) {
    void reveal() {
      final anchor = target.currentContext;
      if (mounted && anchor != null) Scrollable.ensureVisible(anchor);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (target.currentContext != null) return reveal();
      // Pair builds its second pane lazily below the lesson on phones.
      final source = [
        _player,
        ..._exercises.values,
      ].map((key) => key.currentContext).nonNulls.firstOrNull;
      if (source == null) return;
      final position = Scrollable.of(source).position;
      position.jumpTo(
        target == _player || target == _feedback ? 0 : position.maxScrollExtent,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) => reveal());
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(videoStudioProvider);
    ref.listen(videoStudioProvider, (before, after) {
      if (before == null ||
          before.activeLessonId != after.activeLessonId ||
          identical(before.adaptation, after.adaptation)) {
        return;
      }
      final previous = before.adaptation;
      final next = after.adaptation;
      if (next is VideoAdapted) {
        _reveal(_player);
      } else if (next is VideoRegenerating ||
          next is VideoAdaptationError ||
          (next is VideoProbing && previous is! VideoProbing) ||
          (next is VideoWatching && previous is! VideoAdapted)) {
        _reveal(_feedback);
      }
    });
    final lesson = state.activeLesson;
    final scene = lesson.scenes[state.activeSceneIndex];
    final compact = usesBottomBar(context);
    final review = widget.review && widget.initialLessonId == lesson.id;
    final missed = lesson.exercises.where(state.needsReview);
    final target =
        missed.where((exercise) {
          final choice = state.selectedChoices[exercise.id];
          return choice != null &&
              reviewFocus(exercise.id, choice) == lesson.path?.focus;
        }).firstOrNull ??
        missed.firstOrNull ??
        lesson.exercises
            .where((e) => !state.submittedExercises.contains(e.id))
            .firstOrNull ??
        lesson.exercises.first;
    GlobalKey anchor(String id) => _exercises.putIfAbsent(id, GlobalKey.new);
    final practice = ChapterExercisesCard(
      exerciseKey: anchor,
      exercises: review
          ? [
              ...lesson.exercises.where((e) => _missed.contains(e.id)),
              ...lesson.exercises.where((e) => !_missed.contains(e.id)),
            ]
          : lesson.exercises,
      state: state,
      onSelectChoice: _controller.selectExerciseChoice,
      onSubmit: _controller.submitExercise,
      onRetry: (exercise) {
        if (!mounted) return;
        _controller.retryExercise(exercise);
        _reveal(anchor(exercise.id));
      },
      onExplain: _controller.explainMiss,
    );

    return Scaffold(
      key: ValueKey(compact),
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
                onSelect: _controller.selectLesson,
              ),
              gap16,
              _VideoPlayerCard(
                key: _player,
                lesson: lesson,
                scene: scene,
                activeSceneIndex: state.activeSceneIndex,
                onSelectScene: _controller.selectScene,
                guided: state.guidedLessons.contains(lesson.id),
                onResume: () =>
                    _controller.startFeedback(VideoFeedbackKind.justRight),
                onRestore: _controller.useOriginalLesson,
                practiceLabel: missed.isEmpty
                    ? VideoZh.practice
                    : VideoZh.returnToMiss,
                onPractice: () => _reveal(anchor(target.id)),
              ),
              gap16,
              VideoFeedbackAndProbeCard(
                key: _feedback,
                onPaceChanged: () => _reveal(_player),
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
    super.key,
    required this.lesson,
    required this.scene,
    required this.activeSceneIndex,
    required this.onSelectScene,
    required this.guided,
    required this.onResume,
    required this.onRestore,
    required this.practiceLabel,
    required this.onPractice,
  });

  final VideoLesson lesson;
  final VideoScene scene;
  final int activeSceneIndex;
  final ValueChanged<int> onSelectScene;
  final bool guided;
  final VoidCallback onResume, onRestore, onPractice;
  final String practiceLabel;

  @override
  Widget build(BuildContext context) {
    final diagram = ConceptAnimationPlayer(
      key: ValueKey((lesson.id, lesson.version)),
      kind: lesson.animationKind,
      initialStep: scene.animationStep,
    );
    final adapted = lesson.version > 1;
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
                color: adapted ? mint : sun,
              ),
              Text(lesson.chapterLabel, style: caption),
            ],
          ),
          gap8,
          SectionHeading(lesson.title),
          const SizedBox(height: 4),
          Text(lesson.sourceStyle, style: caption.copyWith(color: teal)),
          if (lesson.path != null) ...[
            gap8,
            Text(lesson.adaptationLog!, style: caption),
          ],
          gap16,
          if (!adapted && !guided) ...[diagram, gap16],
          SectionHeading(
            guided ? VideoZh.guided : VideoZh.storyboardTitle,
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
          _ScriptStep(
            key: ValueKey((
              lesson.id,
              lesson.version,
              guided,
              activeSceneIndex,
            )),
            scene: scene,
            guided: guided,
            previous: activeSceneIndex == 0
                ? null
                : () => onSelectScene(activeSceneIndex - 1),
            next: activeSceneIndex + 1 == lesson.scenes.length
                ? null
                : () => onSelectScene(activeSceneIndex + 1),
            practiceLabel: practiceLabel,
            onPractice: onPractice,
          ),
          if (guided || adapted) ...[
            gap8,
            Wrap(
              spacing: 8,
              children: [
                if (guided)
                  TextButton(
                    onPressed: onResume,
                    child: const Text(VideoZh.normalPace),
                  ),
                if (adapted)
                  TextButton(
                    onPressed: onRestore,
                    child: const Text(VideoZh.originalLesson),
                  ),
              ],
            ),
            ExpansionTile(
              key: ValueKey((lesson.id, lesson.version, guided)),
              tilePadding: EdgeInsets.zero,
              title: const Text(VideoZh.diagram, style: caption),
              children: [diagram],
            ),
          ],
        ],
      ),
    );
  }
}

enum _Reveal { prompt, reasoning, calculation }

class _ScriptStep extends StatefulWidget {
  const _ScriptStep({
    super.key,
    required this.scene,
    required this.guided,
    required this.previous,
    required this.next,
    required this.practiceLabel,
    required this.onPractice,
  });

  final VideoScene scene;
  final bool guided;
  final VoidCallback? previous, next;
  final String practiceLabel;
  final VoidCallback onPractice;

  @override
  State<_ScriptStep> createState() => _ScriptStepState();
}

class _ScriptStepState extends State<_ScriptStep> {
  late _Reveal _stage = widget.guided ? _Reveal.prompt : _Reveal.calculation;

  @override
  Widget build(BuildContext context) {
    final formula = widget.scene.formula;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_stage != _Reveal.prompt) ...[
          Semantics(
            liveRegion: true,
            child: Text(widget.scene.narration, style: body),
          ),
          gap16,
        ],
        if (formula != null && _stage == _Reveal.calculation) ...[
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xffe5faf4),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Equation(formula, style: strong),
          ),
          gap16,
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (_stage == _Reveal.prompt)
              FilledButton(
                onPressed: () => setState(() => _stage = _Reveal.reasoning),
                child: const Text(VideoZh.showReasoning),
              )
            else if (_stage == _Reveal.reasoning && formula != null)
              FilledButton(
                onPressed: () => setState(() => _stage = _Reveal.calculation),
                child: const Text(VideoZh.showFormula),
              )
            else if (widget.next != null)
              FilledButton(
                onPressed: widget.next,
                child: const Text(VideoZh.nextScene),
              )
            else
              FilledButton(
                onPressed: widget.onPractice,
                child: Text(widget.practiceLabel),
              ),
            if (widget.previous != null)
              OutlinedButton(
                onPressed: widget.previous,
                child: const Text(VideoZh.previousScene),
              ),
            if (widget.next != null)
              TextButton(
                onPressed: widget.onPractice,
                child: Text(widget.practiceLabel),
              ),
          ],
        ),
      ],
    );
  }
}
