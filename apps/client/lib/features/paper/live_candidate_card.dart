import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/live_paper_zh.dart';
import '../../l10n/paper_zh.dart';
import '../../ui/accordion.dart';
import '../../ui/motion.dart';
import '../../ui/studio.dart';
import '../../ui/study_text.dart';
import 'live_paper_controller.dart';
import 'live_paper_models.dart';
import 'live_review_dialogs.dart';

class LiveCandidateCard extends ConsumerStatefulWidget {
  const LiveCandidateCard({
    super.key,
    required this.paperId,
    required this.candidate,
    required this.initiallyExpanded,
    required this.reviewed,
    required this.busy,
  });

  final String paperId;
  final RemoteCandidate candidate;
  final bool initiallyExpanded;
  final bool reviewed;
  final bool busy;

  @override
  ConsumerState<LiveCandidateCard> createState() => _LiveCandidateCardState();
}

class _LiveCandidateCardState extends ConsumerState<LiveCandidateCard> {
  late final TextEditingController _printedController;
  late final TextEditingController _formulaController;
  late final TextEditingController _stepController;
  late Mark _mark;
  bool _showFormulaEditor = false;
  bool _dirty = false;

  @override
  void initState() {
    super.initState();
    _printedController = TextEditingController(
      text: widget.candidate.printedText,
    );
    _formulaController = TextEditingController(
      text: widget.candidate.formulaLatex,
    );
    _stepController = TextEditingController(
      text: widget.candidate.studentHandwritingLatex,
    );
    _mark = widget.candidate.teacherMark;
  }

  @override
  void didUpdateWidget(covariant LiveCandidateCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.candidate.printedText != widget.candidate.printedText &&
        !_dirty) {
      _printedController.text = widget.candidate.printedText;
    }
    if (oldWidget.candidate.formulaLatex != widget.candidate.formulaLatex &&
        !_dirty) {
      _formulaController.text = widget.candidate.formulaLatex;
    }
    if (oldWidget.candidate.studentHandwritingLatex !=
            widget.candidate.studentHandwritingLatex &&
        !_dirty) {
      _stepController.text = widget.candidate.studentHandwritingLatex;
    }
    if (oldWidget.candidate.teacherMark != widget.candidate.teacherMark &&
        !_dirty) {
      _mark = widget.candidate.teacherMark;
    }
  }

  @override
  void dispose() {
    _printedController.dispose();
    _formulaController.dispose();
    _stepController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final ok = await ref
        .read(livePaperProvider.notifier)
        .editCandidate(
          candidateId: widget.candidate.candidateId,
          printedText: _printedController.text,
          formulaLatex: _formulaController.text,
          studentHandwritingLatex: _stepController.text,
          teacherMark: _mark,
        );
    if (ok && mounted) {
      setState(() {
        _dirty = false;
        _showFormulaEditor = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.candidate;
    final needsReview = c.reviewState == CandidateReviewState.needsReview;
    final reviewResolved = !needsReview || widget.reviewed;
    final controller = ref.read(livePaperProvider.notifier);

    return Panel(
      padding: 16,
      child: Accordion(
        shape: const Border(),
        initiallyExpanded: widget.initiallyExpanded,
        maintainState: true,
        title: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              '第 ${c.questionNumber} 题 · ${PaperZh.page(c.pageNumber)}',
              style: strong,
            ),
            Label(
              PaperZh.markLabel(_mark),
              color: switch (_mark) {
                Mark.wrong => sun,
                Mark.correct => const Color(0xffe1fbf3),
                Mark.unknown => paper,
              },
            ),
            if (needsReview && !widget.reviewed)
              const Label(LivePaperZh.needsReviewBadge, color: sun)
            else if (c.reviewState == CandidateReviewState.reviewed ||
                widget.reviewed)
              const Label(LivePaperZh.reviewedBadge, color: mint),
            if (c.isEdited) const Label(LivePaperZh.editedBadge),
          ],
        ),
        subtitle: Text(
          LivePaperZh.confidencePercent(c.confidence),
          style: caption,
        ),
        children: [
          gap8,
          if (c.reviewReasons.isNotEmpty) ...[
            MotionStateBox(
              color: reviewResolved
                  ? const Color(0xffe1fbf3)
                  : const Color(0xfffff7de),
              borderColor: reviewResolved ? teal : sun,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    c.reviewReasons
                        .map(LivePaperZh.reviewReasonLabel)
                        .join(' · '),
                    style: caption.copyWith(color: ink),
                  ),
                  if (needsReview) ...[
                    gap8,
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: widget.reviewed,
                      onChanged: widget.busy
                          ? null
                          : (_) => controller.toggleCandidateReviewed(
                              c.candidateId,
                            ),
                      title: const Text(
                        LivePaperZh.confirmCandidateCheckbox,
                        style: body,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            gap16,
          ],
          for (final figure in c.figures) ...[
            RecognizedFigureBox(paperId: widget.paperId, figure: figure),
            gap8,
          ],
          if (c.originalFormulaLatex.isNotEmpty) ...[
            const Text(LivePaperZh.originalFormula, style: caption),
            gap8,
            StudyText(c.originalFormulaLatex, style: body),
            gap8,
          ],
          TextField(
            controller: _printedController,
            autofillHints: null,
            maxLines: null,
            maxLength: 4000,
            decoration: const InputDecoration(
              labelText: LivePaperZh.printedTextLabel,
            ),
            onChanged: (_) => setState(() => _dirty = true),
          ),
          gap8,
          if (_showFormulaEditor)
            TextField(
              controller: _formulaController,
              autofillHints: null,
              maxLines: null,
              maxLength: 4000,
              decoration: const InputDecoration(
                labelText: LivePaperZh.formulaLatexLabel,
              ),
              onChanged: (_) => setState(() => _dirty = true),
            )
          else if (_formulaController.text.isNotEmpty)
            StudyText(_formulaController.text, style: body),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () =>
                  setState(() => _showFormulaEditor = !_showFormulaEditor),
              child: Text(_showFormulaEditor ? PaperZh.preview : PaperZh.edit),
            ),
          ),
          gap8,
          TextField(
            controller: _stepController,
            autofillHints: null,
            maxLines: null,
            maxLength: 4000,
            decoration: const InputDecoration(
              labelText: LivePaperZh.handwritingLabel,
            ),
            onChanged: (_) => setState(() => _dirty = true),
          ),
          gap8,
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(PaperZh.mark, style: caption),
          ),
          gap8,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in Mark.values)
                ChoiceChip(
                  label: Text(PaperZh.markLabel(m)),
                  selected: _mark == m,
                  selectedColor: m == Mark.wrong ? sun : mint,
                  onSelected: widget.busy
                      ? null
                      : (_) => setState(() {
                          _mark = m;
                          _dirty = true;
                        }),
                ),
            ],
          ),
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: widget.busy || !_dirty ? null : _save,
                child: const Text(LivePaperZh.saveCandidate),
              ),
              TextButton(
                onPressed: widget.busy
                    ? null
                    : () => controller.removeCandidate(c.candidateId),
                child: const Text(LivePaperZh.removeCandidate),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
