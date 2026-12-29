import 'package:material_ui/material_ui.dart';

import '../../ui/accordion.dart';
import '../../ui/studio.dart';
import 'l10n/transfer_zh.dart';
import 'transfer_practice.dart';

enum _Return { retry, explain }

class TransferButton extends StatelessWidget {
  const TransferButton({
    super.key,
    required this.practice,
    required this.onRetry,
    required this.onExplain,
  });

  final TransferPractice practice;
  final VoidCallback onRetry;
  final VoidCallback onExplain;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: () async {
      final source = ModalRoute.of(context);
      if (source == null || !source.isCurrent) return;
      final action = await Navigator.of(
        context,
      ).push<_Return>(MaterialPageRoute(builder: (_) => _Practice(practice)));
      // A resize may have rebuilt the source panel under this route.
      if (!source.isActive) return;
      switch (action) {
        case _Return.retry:
          onRetry();
        case _Return.explain:
          onExplain();
        case null:
          return;
      }
    },
    child: const Text(TransferZh.start),
  );
}

sealed class _Round {
  const _Round(this.index);
  final int index;
}

final class _Answering extends _Round {
  const _Answering(super.index);
}

final class _Reviewed extends _Round {
  const _Reviewed(super.index, this.first, this.second);
  final int first;
  final int second;
}

class _Practice extends StatefulWidget {
  const _Practice(this.practice);
  final TransferPractice practice;

  @override
  State<_Practice> createState() => _PracticeState();
}

class _PracticeState extends State<_Practice> {
  final _form = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _second = TextEditingController();
  final _scroll = ScrollController();
  _Round _round = const _Answering(0);

  @override
  void dispose() {
    _first.dispose();
    _second.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _check() {
    if (_round is! _Answering || _form.currentState?.validate() != true) return;
    final a = transferInteger(_first.text);
    final b = transferInteger(_second.text);
    if (a == null || b == null) return;
    FocusScope.of(context).unfocus();
    setState(() => _round = _Reviewed(_round.index, a, b));
    _scroll.jumpTo(0);
  }

  void _next() {
    final index = _round.index + 1;
    if (_round is! _Reviewed || index >= widget.practice.examples.length) {
      return;
    }
    _first.clear();
    _second.clear();
    setState(() => _round = _Answering(index));
    _scroll.jumpTo(0);
  }

  void _leave(_Return result) {
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.pop(context, result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final practice = widget.practice;
    final example = practice.examples[_round.index];
    return Detail(
      TransferZh.title,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    TransferZh.prompt(
                      _round.index + 1,
                      practice.examples.length,
                    ),
                    style: caption,
                  ),
                ),
                gap8,
                SectionHeading(example.prompt, style: strong),
                gap16,
                switch (_round) {
                  _Answering() => Form(
                    key: _form,
                    child: Panel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(TransferZh.note, style: caption),
                          gap16,
                          _field(
                            example.first.label,
                            _first,
                            TextInputAction.next,
                          ),
                          gap16,
                          _field(
                            example.second.label,
                            _second,
                            TextInputAction.done,
                          ),
                          gap16,
                          FilledButton(
                            onPressed: _check,
                            child: const Text(TransferZh.check),
                          ),
                          Accordion(
                            title: const Text(TransferZh.focus),
                            children: [Text(practice.focus, style: body)],
                          ),
                        ],
                      ),
                    ),
                  ),
                  _Reviewed(:final first, :final second) => _review(
                    example,
                    first,
                    second,
                  ),
                },
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller,
    TextInputAction action,
  ) => TextFormField(
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(signed: true),
    textInputAction: action,
    autocorrect: false,
    enableSuggestions: false,
    enableIMEPersonalizedLearning: false,
    autofillHints: null,
    decoration: InputDecoration(
      labelText: label,
      suffixIcon: IconButton(
        onPressed: () {
          final raw = controller.text.trim();
          final signed = raw.startsWith('-') || raw.startsWith('−')
              ? raw.substring(1)
              : '-${raw.startsWith('+') ? raw.substring(1) : raw}';
          controller.value = TextEditingValue(
            text: signed,
            selection: TextSelection.collapsed(offset: signed.length),
          );
        },
        tooltip: TransferZh.sign(label),
        icon: const Icon(Icons.exposure),
      ),
    ),
    validator: (value) =>
        transferInteger(value ?? '') == null ? TransferZh.invalid : null,
    onFieldSubmitted: action == TextInputAction.done ? (_) => _check() : null,
  );

  Widget _review(TransferExample example, int first, int second) {
    final passed =
        (first == example.first.expected ? 1 : 0) +
        (second == example.second.expected ? 1 : 0);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: SectionHeading(TransferZh.result(passed), style: strong),
          ),
          for (final (step, value) in [
            (example.first, first),
            (example.second, second),
          ]) ...[
            gap16,
            Text(
              TransferZh.feedback(step.label, value, step.expected),
              style: strong,
            ),
            gap8,
            Text(step.explanation, style: body),
          ],
          gap16,
          Text(widget.practice.focus, style: body),
          gap8,
          const Text(TransferZh.reminder, style: caption),
          gap16,
          FilledButton(
            onPressed: () => _leave(_Return.retry),
            child: const Text(TransferZh.retry),
          ),
          if (_round.index + 1 < widget.practice.examples.length) ...[
            gap8,
            OutlinedButton(
              onPressed: _next,
              child: const Text(TransferZh.another),
            ),
          ],
          gap8,
          TextButton(
            onPressed: () => _leave(_Return.explain),
            child: const Text(TransferZh.review),
          ),
        ],
      ),
    );
  }
}
