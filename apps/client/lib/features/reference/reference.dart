import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../l10n/reference_zh.dart';
import '../../ui/studio.dart';
import '../../ui/study_text.dart';
import 'handout.dart';

enum _Phase { empty, reading, invalid, solving, summary }

class Reference extends StatefulWidget {
  const Reference({super.key});
  @override
  State<Reference> createState() => _ReferenceState();
}

class _ReferenceState extends State<Reference> {
  _Phase phase = _Phase.empty;
  List<Problem> items = [];
  final inputs = List.filled(19, '');
  final scores = <int, int>{};
  final criteria = <int, Set<int>>{};
  int i = 0;
  int get total => scores.values.fold(0, (a, b) => a + b);
  Future<void> load() async {
    setState(() => phase = _Phase.reading);
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'Word',
            extensions: ['docx'],
            uniformTypeIdentifiers: [
              'org.openxmlformats.wordprocessingml.document',
            ],
            mimeTypes: [
              'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
            ],
          ),
        ],
      );
      if (file == null) {
        if (mounted) setState(() => phase = _Phase.empty);
        return;
      }
      if (await file.length() > byteLimit) throw const FormatException();
      final parsed = await compute(decodeGuide, await file.readAsBytes());
      if (mounted) {
        setState(() {
          items = parsed;
          phase = _Phase.solving;
        });
      }
    } on Object {
      if (mounted) setState(() => phase = _Phase.invalid);
    }
  }

  @override
  Widget build(BuildContext context) => Detail(
    GuideZh.title,
    child: Pair(
      main: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(GuideZh.subtitle, style: heading),
          gap8,
          const Text(GuideZh.scope, style: caption),
          gap24,
          switch (phase) {
            _Phase.reading => const Text(GuideZh.loading),
            _Phase.empty || _Phase.invalid => Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(GuideZh.info),
                  gap24,
                  FilledButton(
                    onPressed: load,
                    child: const Text(GuideZh.import),
                  ),
                  if (phase == _Phase.invalid) ...[
                    gap16,
                    const Text(GuideZh.failed),
                  ],
                ],
              ),
            ),
            _Phase.solving => question(items[i]),
            _Phase.summary => Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(GuideZh.total, style: strong),
                  Text('$total / 150', style: title),
                  gap16,
                  for (final (n, p) in items.indexed)
                    ListTile(
                      onTap: () => jump(n),
                      title: Text(GuideZh.number(n + 1, p.maximum)),
                      trailing: Text('${scores[n] ?? '—'}'),
                    ),
                ],
              ),
            ),
          },
        ],
      ),
      side: Column(
        children: [
          const Panel(color: Color(0xfffff7de), child: Text(GuideZh.notice)),
          gap16,
          if (items.isNotEmpty)
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(GuideZh.checked(scores.length), style: strong),
                  gap16,
                  LinearProgressIndicator(value: scores.length / 19),
                  gap16,
                  Text('${GuideZh.grade}  $total / 150', style: heading),
                  if (scores.length != 19)
                    const Text(GuideZh.unanswered, style: caption),
                  gap16,
                  Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (var n = 0; n < 19; n++)
                        ChoiceChip(
                          selected: n == i,
                          label: Text('${n + 1}'),
                          avatar: scores.containsKey(n)
                              ? const Icon(Icons.check, size: 16)
                              : null,
                          showCheckmark: false,
                          onSelected: (_) => jump(n),
                          selectedColor: mint,
                        ),
                    ],
                  ),
                  gap16,
                  OutlinedButton(
                    onPressed: () => setState(() => phase = _Phase.summary),
                    child: const Text(GuideZh.finish),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
  void jump(int index) => setState(() {
    i = index;
    phase = _Phase.solving;
  });
  Widget question(Problem p) {
    final graded = scores.containsKey(i);
    final selected = criteria.putIfAbsent(i, () => {});
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Label(GuideZh.number(i + 1, p.maximum), color: mint),
          gap16,
          StudyText.selectable(p.prompt, style: strong),
          gap24,
          TextFormField(
            autofillHints: null,
            key: ValueKey(i),
            initialValue: inputs[i],
            maxLength: 1500,
            maxLines: null,
            decoration: const InputDecoration(labelText: GuideZh.mine),
            onChanged: (s) => setState(() {
              inputs[i] = s;
              scores.remove(i);
              selected.clear();
            }),
          ),
          gap16,
          if (!graded)
            FilledButton(
              onPressed: () =>
                  setState(() => scores[i] = objective(inputs[i], p)),
              child: const Text(GuideZh.reveal),
            )
          else ...[
            const Text(GuideZh.key, style: caption),
            gap8,
            StudyText.selectable(p.key, style: body),
            gap16,
            if (p.rubric.isNotEmpty) ...[
              const Text(GuideZh.check, style: strong),
              for (final (j, c) in p.rubric.indexed)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: StudyText(c.text),
                  subtitle: Text('${c.points} ${GuideZh.points}'),
                  value: selected.contains(j),
                  onChanged: (value) => setState(() {
                    if (value == true) {
                      selected.add(j);
                    } else {
                      selected.remove(j);
                    }
                    scores[i] = selected.fold<int>(
                      0,
                      (s, k) => s + p.rubric[k].points,
                    );
                  }),
                ),
            ] else if (partial(inputs[i], p)) ...[
              const Text(GuideZh.part),
              Wrap(
                spacing: 8,
                children: [
                  for (var j = 0; j < 6; j++)
                    ChoiceChip(
                      label: Text('$j'),
                      selected: scores[i] == j,
                      onSelected: (_) => setState(() => scores[i] = j),
                    ),
                ],
              ),
            ] else if (i >= 11 &&
                inputs[i].trim().isNotEmpty &&
                objective(inputs[i], p) == 0)
              CheckboxListTile(
                title: const Text(GuideZh.equivalent),
                value: scores[i] == 5,
                onChanged: (v) => setState(() => scores[i] = v == true ? 5 : 0),
              ),
            Text(
              '${GuideZh.score}  ${scores[i]} / ${p.maximum}',
              style: strong,
            ),
            gap16,
          ],
          Wrap(
            spacing: 8,
            children: [
              if (i > 0)
                TextButton(
                  onPressed: () => jump(i - 1),
                  child: const Text(GuideZh.prev),
                ),
              if (i < 18)
                TextButton(
                  onPressed: () => jump(i + 1),
                  child: const Text(GuideZh.next),
                )
              else
                TextButton(
                  onPressed: () => setState(() => phase = _Phase.summary),
                  child: const Text(GuideZh.finish),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
