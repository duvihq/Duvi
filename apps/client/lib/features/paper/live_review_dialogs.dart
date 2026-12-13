import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/desk_zh.dart';
import '../../l10n/live_paper_zh.dart';
import '../../l10n/paper_zh.dart';
import '../../ui/motion.dart';
import '../../ui/studio.dart';
import 'live_paper_controller.dart';
import 'live_paper_models.dart';

typedef ManualCandidateDraft = ({
  String questionNumber,
  int pageNumber,
  String printedText,
  String formulaLatex,
  String handwritingLatex,
  Mark teacherMark,
});

class RecognizedFigureBox extends ConsumerStatefulWidget {
  const RecognizedFigureBox({
    super.key,
    required this.paperId,
    required this.figure,
  });

  final String paperId;
  final RecognizedFigure figure;

  @override
  ConsumerState<RecognizedFigureBox> createState() =>
      _RecognizedFigureBoxState();
}

class _RecognizedFigureBoxState extends ConsumerState<RecognizedFigureBox> {
  Future<SignedPaperAsset?>? _signed;

  @override
  void initState() {
    super.initState();
    final asset = widget.figure.asset;
    if (widget.figure.status == FigureStatus.ok && asset != null) {
      _signed = ref
          .read(livePaperProvider.notifier)
          .signFigureAsset(widget.paperId, asset);
    }
  }

  @override
  Widget build(BuildContext context) {
    final fig = widget.figure;
    if (fig.status == FigureStatus.corrupted) {
      return MotionStateBox(
        color: const Color(0xfffff7de),
        borderColor: sun,
        child: Text(
          '${LivePaperZh.figureCorrupted} ${fig.description}',
          style: caption.copyWith(color: ink),
        ),
      );
    }
    if (fig.status == FigureStatus.missingCrop || fig.asset == null) {
      return MotionStateBox(
        color: const Color(0xfffff7de),
        borderColor: sun,
        child: Text(
          '${LivePaperZh.figureMissingCrop} ${fig.description}',
          style: caption.copyWith(color: ink),
        ),
      );
    }
    return FutureBuilder<SignedPaperAsset?>(
      future: _signed,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const DelayedProgressIndicator(
            statusLabel: LivePaperZh.figureLoading,
          );
        }
        final signed = snapshot.data;
        if (signed == null) {
          return const Text(LivePaperZh.figureLoadFailed, style: caption);
        }
        return MotionStateBox(
          color: paper,
          borderColor: edge,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (fig.description.isNotEmpty) ...[
                Text(fig.description, style: caption),
                gap8,
              ],
              SizedBox(
                height: 140,
                width: double.infinity,
                child: Image.network(
                  signed.readUrl.toString(),
                  fit: BoxFit.contain,
                  semanticLabel: fig.description,
                  errorBuilder: (_, _, _) =>
                      const Text(LivePaperZh.figureLoadFailed, style: caption),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class AddCandidateDialog extends StatefulWidget {
  const AddCandidateDialog({
    super.key,
    required this.defaultQuestionNumber,
    required this.maxPageNumber,
  });

  final String defaultQuestionNumber;
  final int maxPageNumber;

  @override
  State<AddCandidateDialog> createState() => _AddCandidateDialogState();
}

class _AddCandidateDialogState extends State<AddCandidateDialog> {
  late final _number = TextEditingController(
    text: widget.defaultQuestionNumber,
  );
  final _printed = TextEditingController();
  final _formula = TextEditingController();
  final _step = TextEditingController();
  int _pageNumber = 1;
  Mark _mark = Mark.wrong;

  @override
  void dispose() {
    _number.dispose();
    _printed.dispose();
    _formula.dispose();
    _step.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid =
        _number.text.trim().isNotEmpty &&
        (_printed.text.trim().isNotEmpty || _formula.text.trim().isNotEmpty);
    return AlertDialog(
      scrollable: true,
      title: const Text(LivePaperZh.addManualCandidate),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _number,
            autofillHints: null,
            decoration: const InputDecoration(
              labelText: LivePaperZh.questionNumberLabel,
            ),
            onChanged: (_) => setState(() {}),
          ),
          gap8,
          if (widget.maxPageNumber > 1) ...[
            const Text(LivePaperZh.pageNumberLabel, style: caption),
            gap8,
            Wrap(
              spacing: 8,
              children: [
                for (var p = 1; p <= widget.maxPageNumber; p++)
                  ChoiceChip(
                    label: Text(PaperZh.page(p)),
                    selected: _pageNumber == p,
                    selectedColor: mint,
                    onSelected: (_) => setState(() => _pageNumber = p),
                  ),
              ],
            ),
            gap8,
          ],
          TextField(
            controller: _printed,
            autofillHints: null,
            maxLines: null,
            decoration: const InputDecoration(
              labelText: LivePaperZh.printedTextLabel,
            ),
            onChanged: (_) => setState(() {}),
          ),
          gap8,
          TextField(
            controller: _formula,
            autofillHints: null,
            maxLines: null,
            decoration: const InputDecoration(
              labelText: LivePaperZh.formulaLatexLabel,
            ),
            onChanged: (_) => setState(() {}),
          ),
          gap8,
          TextField(
            controller: _step,
            autofillHints: null,
            maxLines: null,
            decoration: const InputDecoration(
              labelText: LivePaperZh.handwritingLabel,
            ),
          ),
          gap8,
          Wrap(
            spacing: 8,
            children: [
              for (final m in Mark.values)
                ChoiceChip(
                  label: Text(PaperZh.markLabel(m)),
                  selected: _mark == m,
                  selectedColor: m == Mark.wrong ? sun : mint,
                  onSelected: (_) => setState(() => _mark = m),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(Zh.close),
        ),
        FilledButton(
          onPressed: valid
              ? () => Navigator.pop<ManualCandidateDraft>(context, (
                  questionNumber: _number.text.trim(),
                  pageNumber: _pageNumber,
                  printedText: _printed.text.trim(),
                  formulaLatex: _formula.text.trim(),
                  handwritingLatex: _step.text.trim(),
                  teacherMark: _mark,
                ))
              : null,
          child: const Text(LivePaperZh.saveCandidate),
        ),
      ],
    );
  }
}
