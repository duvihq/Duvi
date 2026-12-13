import 'package:material_ui/material_ui.dart';

import 'l10n/quiz_zh.dart';
import 'quiz_widgets.dart';

Future<List<String>?> showQuizReflection(
  BuildContext context,
  List<String> draft,
) => showModalBottomSheet<List<String>>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => _ReflectionSheet(draft: draft),
);

class _ReflectionSheet extends StatefulWidget {
  const _ReflectionSheet({required this.draft});
  final List<String> draft;
  @override
  State<_ReflectionSheet> createState() => _ReflectionSheetState();
}

class _ReflectionSheetState extends State<_ReflectionSheet> {
  late final _controllers = List.generate(
    3,
    (i) => TextEditingController(text: widget.draft[i]),
  );
  @override
  void dispose() {
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .9,
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Expanded(child: QuizHeading(QuizZh.reflectionTitle)),
                IconButton(
                  tooltip: QuizZh.close,
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const QuizProse(QuizZh.reflectionIntro, muted: true),
            const SizedBox(height: 24),
            for (var i = 0; i < 3; i++) ...[
              TextField(
                controller: _controllers[i],
                // Drafts must not outlive this quiz in the browser autofill store.
                autofillHints: null,
                minLines: 2,
                maxLines: 4,
                maxLength: 400,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
                decoration: InputDecoration(
                  label: Text(QuizZh.reflectionLabels[i]),
                  hintText: QuizZh.reflectionHints[i],
                  alignLabelWithHint: true,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
            ],
            const QuizProse(QuizZh.reflectionPrivacy, muted: true),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => Navigator.pop(
                context,
                _controllers.map((c) => c.text).toList(),
              ),
              child: const Text(QuizZh.keepReflection),
            ),
          ],
        ),
      ),
    ),
  );
}
