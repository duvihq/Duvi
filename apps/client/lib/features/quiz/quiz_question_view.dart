import 'package:material_ui/material_ui.dart';

import '../../ui/study_text.dart';

import 'l10n/quiz_zh.dart';
import 'quiz_models.dart';
import 'quiz_widgets.dart';

class QuizQuestionView extends StatelessWidget {
  const QuizQuestionView({
    super.key,
    required this.question,
    required this.index,
    required this.answers,
    required this.onAnswer,
    required this.onSubmit,
    required this.onNext,
    this.score,
    this.practice,
  });
  final QuizQuestion question;
  final int index;
  final Map<String, String> answers;
  final void Function(String id, String value)? onAnswer;
  final VoidCallback? onSubmit;
  final VoidCallback? onNext;
  final ({int size, String title})? practice;
  final QuestionScore? score;

  int get _count => practice?.size ?? 5;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        liveRegion: true,
        child: Text(
          QuizZh.progress(index + 1, total: _count),
          style: const TextStyle(color: quizMuted, fontWeight: FontWeight.w600),
        ),
      ),
      const SizedBox(height: 12),
      LinearProgressIndicator(
        value: (index + (score == null ? 0 : 1)) / _count,
        color: quizInk,
        backgroundColor: Colors.white,
        minHeight: 4,
        semanticsLabel: practice?.title ?? QuizZh.quiz,
      ),
      const SizedBox(height: 24),
      QuizSurface(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              runSpacing: 8,
              children: [
                Text(
                  '${QuizZh.questionNumber(index + 1)} · ${question.topic}',
                  style: const TextStyle(
                    color: quizMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(QuizZh.maximum(question.maximum)),
              ],
            ),
            const SizedBox(height: 24),
            QuizHeading(question.prompt),
            const SizedBox(height: 24),
            for (final criterion in question.criteria) ...[
              StudyText(
                '${criterion.label} · ${QuizZh.maximum(criterion.points)}',
                style: const TextStyle(
                  fontSize: 16,
                  height: 1.6,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              if (criterion.choices.isNotEmpty)
                RadioGroup<int>(
                  groupValue: int.tryParse(answers[criterion.id] ?? ''),
                  onChanged: (value) {
                    if (value != null) onAnswer?.call(criterion.id, '$value');
                  },
                  child: Column(
                    children: [
                      for (var i = 0; i < criterion.choices.length; i++)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          decoration: BoxDecoration(
                            color: answers[criterion.id] == '$i'
                                ? quizPaper
                                : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: answers[criterion.id] == '$i'
                                  ? quizInk
                                  : const Color(0xFF9DA7BF),
                              width: answers[criterion.id] == '$i' ? 2 : 1,
                            ),
                          ),
                          child: ExcludeFocus(
                            key: ValueKey(onAnswer != null),
                            excluding: onAnswer == null,
                            child: Material(
                              type: MaterialType.transparency,
                              child: RadioListTile<int>(
                                value: i,
                                enabled: onAnswer != null,
                                title: StudyText(
                                  criterion.choices[i],
                                  style: const TextStyle(
                                    fontSize: 16,
                                    color: quizInk,
                                  ),
                                ),
                                contentPadding:
                                    const EdgeInsetsDirectional.only(
                                      start: 8,
                                      end: 16,
                                    ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                )
              else
                TextFormField(
                  autofillHints: null,
                  key: ValueKey('${question.id}/${criterion.id}'),
                  initialValue: answers[criterion.id],
                  readOnly: onAnswer == null,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                    signed: true,
                  ),
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    label: StudyText(criterion.label),
                    helperText: QuizZh.inputHelp,
                    helperMaxLines: 3,
                    errorMaxLines: 3,
                    errorText:
                        (answers[criterion.id]?.isNotEmpty ?? false) &&
                            parseQuizNumber(answers[criterion.id]!) == null
                        ? QuizZh.invalidNumber
                        : null,
                  ),
                  onChanged: (value) => onAnswer?.call(criterion.id, value),
                ),
              const SizedBox(height: 24),
            ],
            if (score case final QuestionScore result) ...[
              QuizStepFeedback(score: result),
              const SizedBox(height: 24),
            ],
            if (score == null || onNext != null)
              FilledButton(
                onPressed: score == null ? onSubmit : onNext,
                child: Text(
                  score == null
                      ? QuizZh.submit
                      : index + 1 == _count
                      ? QuizZh.results
                      : QuizZh.next,
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class QuizStepFeedback extends StatelessWidget {
  const QuizStepFeedback({super.key, required this.score});
  final QuestionScore score;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: quizMint,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        QuizHeading(
          '${QuizZh.feedback} · ${QuizZh.points(score.earned, score.question.maximum)}',
          liveRegion: true,
        ),
        for (var i = 0; i < score.steps.length; i++) ...[
          const SizedBox(height: 16),
          Text(
            '${QuizZh.step(i)} · ${switch (score.steps[i].credit) {
              Credit.correct => QuizZh.correct,
              Credit.followThrough => QuizZh.followThrough,
              Credit.missing => QuizZh.missing,
            }} · ${QuizZh.points(score.steps[i].earned, score.steps[i].criterion.points)}',
            style: const TextStyle(
              fontSize: 14,
              height: 1.6,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          QuizProse(score.steps[i].criterion.explanation),
        ],
      ],
    ),
  );
}
