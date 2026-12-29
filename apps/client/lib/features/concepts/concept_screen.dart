import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import '../../ui/study_text.dart';
import 'concept_notes.dart';
import 'concept_search.dart';
import 'l10n/concept_zh.dart';

class ConceptLibrary extends StatefulWidget {
  const ConceptLibrary({super.key});

  @override
  State<ConceptLibrary> createState() => _ConceptLibraryState();
}

class _ConceptLibraryState extends State<ConceptLibrary> {
  final search = TextEditingController();

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final results = searchConcepts(search.text);
    return Detail(
      ConceptZh.title,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: ListView(
            padding: const EdgeInsets.all(20),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            children: [
              const Text(ConceptZh.privacy, style: caption),
              gap16,
              TextField(
                controller: search,
                maxLength: maxQueryLength,
                autofillHints: null,
                enableIMEPersonalizedLearning: false,
                autocorrect: false,
                enableSuggestions: false,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: ConceptZh.hint,
                  suffixIcon: search.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: ConceptZh.clear,
                          icon: const Icon(Icons.clear),
                          onPressed: () => setState(search.clear),
                        ),
                ),
                onChanged: (_) => setState(() {}),
              ),
              gap8,
              Semantics(
                liveRegion: true,
                child: Text(ConceptZh.count(results.length), style: strong),
              ),
              gap16,
              if (results.isEmpty)
                Panel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(ConceptZh.none, style: body),
                      gap8,
                      TextButton(
                        onPressed: () => setState(search.clear),
                        child: const Text(ConceptZh.browse),
                      ),
                    ],
                  ),
                )
              else
                for (final hit in results) ...[
                  Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        FocusScope.of(context).unfocus();
                        context.push(hit.note.path);
                      },
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(hit.note.title, style: strong),
                                  gap8,
                                  Text(ConceptZh.reason(hit), style: caption),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right_rounded),
                          ],
                        ),
                      ),
                    ),
                  ),
                  gap8,
                ],
            ],
          ),
        ),
      ),
    );
  }
}

class ConceptScreen extends StatelessWidget {
  const ConceptScreen(this.slug, {super.key});

  final String slug;

  @override
  Widget build(BuildContext context) {
    final note = noteForSlug(slug);
    if (note == null) {
      return Detail(
        ConceptZh.title,
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            const Text(ConceptZh.unavailable, style: body),
            gap16,
            FilledButton(
              onPressed: () => context.go('/concepts'),
              child: const Text(ConceptZh.back),
            ),
          ],
        ),
      );
    }
    final prerequisites = note.prerequisites
        .map(noteForNode)
        .whereType<ConceptNote>();
    return Detail(
      note.title,
      child: Pair(
        main: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeading(ConceptZh.concept),
                  gap8,
                  StudyText(note.principle, style: body),
                  gap24,
                  const SectionHeading(ConceptZh.example),
                  gap8,
                  StudyText(note.example, style: body),
                  gap16,
                  Text(
                    ConceptZh.source(note.nodeId, note.version),
                    style: caption,
                  ),
                ],
              ),
            ),
            if (prerequisites.isNotEmpty) ...[
              gap16,
              const SectionHeading(ConceptZh.prerequisite, style: strong),
              for (final prerequisite in prerequisites) ...[
                gap8,
                OutlinedButton(
                  onPressed: () => context.push(prerequisite.path),
                  child: Text(prerequisite.title),
                ),
              ],
            ],
          ],
        ),
        side: _SelfCheck(note, key: ValueKey(note.slug)),
      ),
    );
  }
}

class _SelfCheck extends StatefulWidget {
  const _SelfCheck(this.note, {super.key});
  final ConceptNote note;

  @override
  State<_SelfCheck> createState() => _SelfCheckState();
}

class _SelfCheckState extends State<_SelfCheck> {
  int? selected;

  @override
  Widget build(BuildContext context) {
    final note = widget.note;
    final correct = selected == note.correct;
    return Panel(
      color: const Color(0xffedf9f5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeading(ConceptZh.check),
          gap8,
          const Text(ConceptZh.ungraded, style: caption),
          gap16,
          StudyText(note.question, style: body),
          gap16,
          if (selected case final int index) ...[
            Semantics(
              liveRegion: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ConceptZh.checkChoice(
                      correct ? ConceptZh.correct : ConceptZh.incorrect,
                      note.choices[index].label,
                    ),
                    style: strong,
                  ),
                  gap8,
                  StudyText(note.choices[index].feedback, style: body),
                ],
              ),
            ),
            gap16,
            OutlinedButton(
              onPressed: () => setState(() => selected = null),
              child: Text(correct ? ConceptZh.again : ConceptZh.retry),
            ),
          ] else
            for (final (i, option) in note.choices.indexed) ...[
              OutlinedButton(
                onPressed: () => setState(() => selected = i),
                child: Text(option.label),
              ),
              gap8,
            ],
        ],
      ),
    );
  }
}
