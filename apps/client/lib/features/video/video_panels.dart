import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import '../../ui/study_text.dart';
import 'l10n/video_zh.dart';
import 'video_controller.dart';
import 'video_models.dart';

class VideoFeedbackAndProbeCard extends StatelessWidget {
  const VideoFeedbackAndProbeCard({
    super.key,
    required this.state,
    required this.byokConfigured,
    required this.selectedQuickAnswer,
    required this.probeNote,
    required this.onPickFeedback,
    required this.onSelectQuickAnswer,
    required this.onCancelProbe,
    required this.onSubmitProbe,
  });

  final VideoStudioState state;
  final bool byokConfigured;
  final String? selectedQuickAnswer;
  final TextEditingController probeNote;
  final ValueChanged<VideoFeedbackKind> onPickFeedback;
  final ValueChanged<String> onSelectQuickAnswer;
  final VoidCallback onCancelProbe;
  final ValueChanged<VideoFeedbackKind> onSubmitProbe;

  @override
  Widget build(BuildContext context) {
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
                      : () => onPickFeedback(kind),
                  child: Text(VideoZh.feedbackLabel(kind)),
                ),
            ],
          ),
          ...switch (adaptation) {
            VideoWatching() => const <Widget>[],
            final VideoProbing probing => [
              gap16,
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xfffff7de),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: sun),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(VideoZh.probeTitle, style: strong),
                      gap8,
                      Text(probing.probePrompt, style: body),
                      gap16,
                      RadioGroup<String>(
                        groupValue: selectedQuickAnswer,
                        onChanged: (v) {
                          if (v != null) onSelectQuickAnswer(v);
                        },
                        child: Column(
                          children: [
                            for (final option in probing.quickAnswers)
                              RadioListTile<String>(
                                contentPadding: EdgeInsets.zero,
                                value: option,
                                title: Text(option, style: body),
                              ),
                          ],
                        ),
                      ),
                      gap8,
                      TextField(
                        controller: probeNote,
                        autofillHints: null,
                        maxLines: 2,
                        decoration: const InputDecoration(
                          labelText: VideoZh.probeInputLabel,
                        ),
                      ),
                      gap16,
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton(
                            onPressed: () => onSubmitProbe(probing.feedback),
                            child: const Text(VideoZh.probeSubmit),
                          ),
                          TextButton(
                            onPressed: onCancelProbe,
                            child: const Text(VideoZh.probeCancel),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
            VideoRegenerating() => const [
              gap16,
              LinearProgressIndicator(semanticsLabel: VideoZh.regenerating),
              gap8,
              Text(VideoZh.regenerating, style: caption),
            ],
            final VideoAdapted adapted => [
              gap16,
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: const Color(0xffe1fbf3),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        const Text(VideoZh.adaptedBannerTitle, style: strong),
                        Label(
                          VideoZh.versionBadge(adapted.version, adapted.depth),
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
            ],
            final VideoAdaptationError error => [
              gap16,
              Semantics(
                liveRegion: true,
                child: Label(
                  error.message,
                  color: const Color(0xfffff0ee),
                  foreground: const Color(0xffb42318),
                ),
              ),
            ],
          },
          if (!byokConfigured) ...[
            gap16,
            const Text(VideoZh.connectByokHint, style: caption),
          ],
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
    required this.exercises,
    required this.state,
    required this.onSelectChoice,
    required this.onSubmit,
    required this.onRetry,
  });

  final List<ChapterExercise> exercises;
  final VideoStudioState state;
  final void Function(String exerciseId, int index) onSelectChoice;
  final ValueChanged<ChapterExercise> onSubmit;
  final ValueChanged<ChapterExercise> onRetry;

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
              exercise: exercise,
              selectedIndex: state.selectedChoices[exercise.id],
              submitted: state.submittedExercises.contains(exercise.id),
              onSelect: (choice) => onSelectChoice(exercise.id, choice),
              onSubmit: () => onSubmit(exercise),
              onRetry: () => onRetry(exercise),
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
    required this.exercise,
    required this.selectedIndex,
    required this.submitted,
    required this.onSelect,
    required this.onSubmit,
    required this.onRetry,
  });

  final ChapterExercise exercise;
  final int? selectedIndex;
  final bool submitted;
  final ValueChanged<int> onSelect;
  final VoidCallback onSubmit;
  final VoidCallback onRetry;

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
          if (!isCorrect)
            OutlinedButton(
              onPressed: onRetry,
              child: const Text(VideoZh.retry),
            ),
        ],
      ],
    );
  }
}
