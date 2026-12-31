import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import '../../ui/study_text.dart';
import '../byok/byok_controller.dart';
import 'l10n/video_zh.dart';
import 'transfer_practice.dart';
import 'transfer_view.dart';
import 'video_controller.dart';
import 'video_models.dart';

class VideoFeedbackAndProbeCard extends ConsumerWidget {
  const VideoFeedbackAndProbeCard({super.key, required this.onPaceChanged});

  final VoidCallback onPaceChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(videoStudioProvider);
    final controller = ref.read(videoStudioProvider.notifier);
    final adaptation = state.adaptation;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(VideoZh.feedbackTitle, style: strong),
          gap8,
          const Text(VideoZh.feedbackHint, style: caption),
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kind in VideoFeedbackKind.values)
                OutlinedButton(
                  onPressed: adaptation is VideoRegenerating
                      ? null
                      : () {
                          controller.startFeedback(kind);
                          if (kind == VideoFeedbackKind.tooFast) {
                            onPaceChanged();
                          } else if (kind == VideoFeedbackKind.justRight) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text(VideoZh.retained)),
                            );
                          }
                        },
                  child: Text(VideoZh.feedbackLabel(kind)),
                ),
            ],
          ),
          ...switch (adaptation) {
            VideoWatching() => const <Widget>[],
            VideoProbing(:final path) => [
              gap16,
              _Probe(
                key: ValueKey((state.activeLessonId, path.feedback)),
                path: path,
                focuses: state.activeLesson.focuses,
              ),
            ],
            VideoRegenerating() => [
              gap16,
              const LinearProgressIndicator(
                semanticsLabel: VideoZh.regenerating,
              ),
              gap8,
              const Text(VideoZh.regenerating, style: caption),
              const Text(VideoZh.stopNotice, style: caption),
              TextButton(
                onPressed: controller.cancelProbe,
                child: const Text(VideoZh.stopWaiting),
              ),
            ],
            final VideoAdapted adapted => [
              gap16,
              Semantics(
                liveRegion: true,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xffe1fbf3),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(VideoZh.adaptedBannerTitle, style: strong),
                      gap8,
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          Label(
                            VideoZh.versionBadge(
                              adapted.version,
                              adapted.depth,
                            ),
                            color: Colors.white,
                            foreground: teal,
                          ),
                          Label(
                            adapted.usedByok
                                ? VideoZh.byokBadge
                                : VideoZh.localBadge,
                            color: mint,
                          ),
                        ],
                      ),
                      gap8,
                      Text(adapted.summary, style: body),
                    ],
                  ),
                ),
              ),
            ],
            VideoAdaptationError(:final message) => [
              gap16,
              Semantics(
                liveRegion: true,
                child: Label(
                  message,
                  color: const Color(0xfffff0ee),
                  foreground: const Color(0xffb42318),
                ),
              ),
              gap8,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: controller.useLocalLesson,
                    child: const Text(VideoZh.probeSubmit),
                  ),
                  OutlinedButton(
                    onPressed: controller.retryProbe,
                    child: const Text(VideoZh.retryModel),
                  ),
                  TextButton(
                    onPressed: controller.cancelProbe,
                    child: const Text(VideoZh.probeCancel),
                  ),
                ],
              ),
            ],
          },
        ],
      ),
    );
  }
}

class _Probe extends ConsumerStatefulWidget {
  const _Probe({super.key, required this.path, required this.focuses});
  final VideoPath path;
  final List<VideoFocus> focuses;
  @override
  ConsumerState<_Probe> createState() => _ProbeState();
}

class _ProbeState extends ConsumerState<_Probe> {
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = ref.read(videoStudioProvider.notifier);
    final profile = ref.watch(
      byokProvider.select((s) => s.config.activeProfile),
    );
    return Ink(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xfffff7de),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: sun),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(VideoZh.feedbackLabel(widget.path.feedback), style: caption),
          gap8,
          const Text(VideoZh.probeTitle, style: strong),
          gap8,
          RadioGroup<VideoFocus>(
            groupValue: widget.path.focus,
            onChanged: (value) {
              if (value != null) controller.selectFocus(value);
            },
            child: Column(
              children: [
                for (final option in widget.focuses)
                  RadioListTile<VideoFocus>(
                    contentPadding: EdgeInsets.zero,
                    value: option,
                    title: Text(VideoZh.focusLabel(option), style: body),
                  ),
              ],
            ),
          ),
          gap8,
          FilledButton(
            onPressed: controller.useLocalLesson,
            child: const Text(VideoZh.probeSubmit),
          ),
          if (profile != null) ...[
            gap16,
            const Text(VideoZh.modelNotice, style: caption),
            gap8,
            TextField(
              controller: _note,
              autofillHints: null,
              maxLines: 2,
              maxLength: 240,
              decoration: const InputDecoration(
                labelText: VideoZh.probeInputLabel,
              ),
            ),
            gap8,
            OutlinedButton(
              onPressed: () => controller.requestModelLesson(_note.text),
              child: const Text(VideoZh.modelSubmit),
            ),
          ],
          TextButton(
            onPressed: controller.cancelProbe,
            child: const Text(VideoZh.probeCancel),
          ),
        ],
      ),
    );
  }
}

class ChapterTechniquesCard extends StatelessWidget {
  const ChapterTechniquesCard({super.key, required this.lesson});

  final VideoLesson lesson;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(VideoZh.techniquesTitle),
          gap16,
          const Text(VideoZh.coreMethodsLabel, style: strong),
          gap8,
          for (final item in lesson.techniques)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('• $item', style: body),
            ),
          gap16,
          const Text(VideoZh.pitfallsLabel, style: strong),
          gap8,
          for (final pitfall in lesson.pitfalls)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('⚠ $pitfall', style: caption.copyWith(color: ink)),
            ),
        ],
      ),
    );
  }
}

class ChapterExercisesCard extends StatelessWidget {
  const ChapterExercisesCard({
    super.key,
    required this.exerciseKey,
    required this.exercises,
    required this.state,
    required this.onSelectChoice,
    required this.onSubmit,
    required this.onRetry,
    required this.onExplain,
  });

  final List<ChapterExercise> exercises;
  final VideoStudioState state;
  final void Function(String exerciseId, int index) onSelectChoice;
  final ValueChanged<ChapterExercise> onSubmit;
  final ValueChanged<ChapterExercise> onRetry;
  final ValueChanged<ChapterExercise> onExplain;
  final Key Function(String) exerciseKey;

  @override
  Widget build(BuildContext context) {
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(VideoZh.exercisesTitle),
          gap8,
          const Text(VideoZh.exercisesHint, style: caption),
          gap16,
          for (final (i, exercise) in exercises.indexed) ...[
            if (i > 0) const Divider(height: 28),
            _ExerciseItem(
              key: exerciseKey(exercise.id),
              exercise: exercise,
              selectedIndex: state.selectedChoices[exercise.id],
              submitted: state.submittedExercises.contains(exercise.id),
              onSelect: (choice) => onSelectChoice(exercise.id, choice),
              onSubmit: () => onSubmit(exercise),
              onRetry: () => onRetry(exercise),
              onExplain: () => onExplain(exercise),
            ),
          ],
          gap16,
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () => context.push('/quiz'),
              child: const Text(VideoZh.fullQuizCta),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExerciseItem extends StatelessWidget {
  const _ExerciseItem({
    super.key,
    required this.exercise,
    required this.selectedIndex,
    required this.submitted,
    required this.onSelect,
    required this.onSubmit,
    required this.onRetry,
    required this.onExplain,
  });

  final ChapterExercise exercise;
  final int? selectedIndex;
  final bool submitted;
  final ValueChanged<int> onSelect;
  final VoidCallback onSubmit;
  final VoidCallback onRetry;
  final VoidCallback onExplain;

  @override
  Widget build(BuildContext context) {
    final isCorrect = submitted && selectedIndex == exercise.correctIndex;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StudyText(exercise.prompt, style: strong),
        gap8,
        RadioGroup<int>(
          groupValue: selectedIndex,
          onChanged: submitted
              ? (_) {}
              : (v) {
                  if (v != null) onSelect(v);
                },
          child: Column(
            children: [
              for (final (idx, choice) in exercise.choices.indexed)
                RadioListTile<int>(
                  enabled: !submitted,
                  contentPadding: EdgeInsets.zero,
                  value: idx,
                  title: Text(choice, style: body),
                ),
            ],
          ),
        ),
        if (!submitted)
          FilledButton(
            onPressed: selectedIndex == null ? null : onSubmit,
            child: const Text(VideoZh.checkAnswer),
          )
        else ...[
          Label(
            isCorrect ? VideoZh.correct : VideoZh.incorrect,
            color: isCorrect ? mint : sun,
          ),
          gap8,
          const Text(VideoZh.explanationLabel, style: caption),
          StudyText(exercise.explanation, style: body),
          if (!isCorrect) ...[
            gap8,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (transferPractice(exercise, selectedIndex)
                    case final practice?)
                  TransferButton(
                    practice: practice,
                    onRetry: onRetry,
                    onExplain: onExplain,
                  ),
                OutlinedButton(
                  onPressed: onRetry,
                  child: const Text(VideoZh.retry),
                ),
                TextButton(
                  onPressed: onExplain,
                  child: const Text(VideoZh.review),
                ),
              ],
            ),
          ],
        ],
      ],
    );
  }
}
