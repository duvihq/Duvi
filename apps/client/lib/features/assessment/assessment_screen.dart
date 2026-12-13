import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/assessment_session.dart';
import 'assessment_controller.dart';

const double _wideBreakpoint = 840;
const String _defaultLearnerId = 'demo-learner';

class AssessmentScreen extends ConsumerWidget {
  const AssessmentScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(assessmentControllerProvider);
    final controller = ref.read(assessmentControllerProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Duvi Adaptive Practice')),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= _wideBreakpoint;
          final mainPane = _buildMainPane(context, state, controller);
          if (!isWide) {
            return Padding(padding: const EdgeInsets.all(20), child: mainPane);
          }
          return Row(
            children: [
              Expanded(
                flex: 3,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: mainPane,
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                flex: 2,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: _buildSidePanel(context, state),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMainPane(
    BuildContext context,
    AssessmentState state,
    AssessmentController controller,
  ) {
    return switch (state) {
      AssessmentIdle() => Center(
          child: FilledButton(
            onPressed: () =>
                controller.loadNextQuestion(learnerId: _defaultLearnerId),
            child: const Text('Start Adaptive Session'),
          ),
        ),
      AssessmentLoadingQuestion() => const Center(
          child: CircularProgressIndicator(),
        ),
      AssessmentPresenting(:final question, :final selectedChoiceIndex) =>
        _QuestionView(
          question: question,
          selectedChoiceIndex: selectedChoiceIndex,
          isSubmitting: false,
          onSelect: controller.selectChoice,
          onSubmit: selectedChoiceIndex == null
              ? null
              : () => controller.submitAnswer(learnerId: _defaultLearnerId),
        ),
      AssessmentSubmitting(:final question, :final selectedChoiceIndex) =>
        _QuestionView(
          question: question,
          selectedChoiceIndex: selectedChoiceIndex,
          isSubmitting: true,
          onSelect: null,
          onSubmit: null,
        ),
      AssessmentReviewingFeedback(:final question, :final feedback) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              question.prompt,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 16),
            Text(
              feedback.isCorrect ? 'Correct' : 'Needs Review',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(feedback.feedback),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () =>
                  controller.loadNextQuestion(learnerId: _defaultLearnerId),
              child: const Text('Next Adaptive Question'),
            ),
          ],
        ),
      AssessmentRecoverableError(:final message) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () =>
                    controller.loadNextQuestion(learnerId: _defaultLearnerId),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
    };
  }

  Widget _buildSidePanel(BuildContext context, AssessmentState state) {
    return switch (state) {
      AssessmentReviewingFeedback(:final feedback)
          when feedback.recommendations.isNotEmpty =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Recommended Lessons',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            for (final rec in feedback.recommendations)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(rec.title),
                subtitle: Text(rec.reason),
              ),
          ],
        ),
      _ => const Center(
          child: Text('LM Wiki notes and recommended lessons appear here.'),
        ),
    };
  }
}

class _QuestionView extends StatelessWidget {
  const _QuestionView({
    required this.question,
    required this.selectedChoiceIndex,
    required this.isSubmitting,
    required this.onSelect,
    required this.onSubmit,
  });

  final AssessmentQuestion question;
  final int? selectedChoiceIndex;
  final bool isSubmitting;
  final ValueChanged<int>? onSelect;
  final VoidCallback? onSubmit;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(question.prompt, style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 16),
        RadioGroup<int>(
          groupValue: selectedChoiceIndex,
          onChanged: (value) {
            if (onSelect != null && value != null) {
              onSelect!(value);
            }
          },
          child: Column(
            children: [
              for (var i = 0; i < question.choices.length; i++)
                RadioListTile<int>(
                  value: i,
                  enabled: onSelect != null,
                  title: Text(question.choices[i]),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: onSubmit,
          child: Text(isSubmitting ? 'Grading…' : 'Submit Answer'),
        ),
      ],
    );
  }
}
