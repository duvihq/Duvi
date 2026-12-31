import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/live_paper_zh.dart';
import '../../l10n/paper_zh.dart';
import '../../ui/accordion.dart';
import '../../ui/studio.dart';
import '../../ui/study_navigation.dart';
import '../../ui/study_text.dart';
import '../desk/study_controller.dart';
import '../lesson/geometry.dart';
import 'diagnosis.dart';
import 'instant_paper_section.dart';
import 'intake.dart';
import 'l10n/instant_paper_zh.dart';
import 'live_capture_section.dart';
import 'live_draft_pages.dart';
import 'live_paper_controller.dart';
import 'live_paper_workflow.dart';

enum _Stage { choose, picking, review }

class Capture extends ConsumerStatefulWidget {
  const Capture({super.key, this.sample = false});
  final bool sample;
  @override
  ConsumerState<Capture> createState() => _CaptureState();
}

class _CaptureState extends ConsumerState<Capture> {
  late _Stage stage = widget.sample ? _Stage.review : _Stage.choose;
  late List<Entry> entries = widget.sample ? examples() : [];
  final pages = <Photo>[];
  PaperSource source = PaperSource.homework;
  String? error;
  int rejectionCount = 0;
  late bool sample = widget.sample;
  Future<void> pick(ImageSource mode) async {
    if (stage != _Stage.choose) return;
    setState(() {
      stage = _Stage.picking;
      error = null;
    });
    try {
      final chosen = await readPhotos(mode, 6 - pages.length);
      if (mounted) pages.addAll(chosen);
    } on FormatException {
      error = PaperZh.limit;
    } on Object {
      error = PaperZh.failed;
    } finally {
      if (mounted) setState(() => stage = _Stage.choose);
    }
  }

  void start(List<Entry> initial, {bool example = false}) {
    setState(() {
      sample = example;
      entries = initial;
      stage = _Stage.review;
      error = null;
    });
  }

  void submit({bool showSnackBar = false}) {
    final paper = Paper(source, entries, isSample: sample);
    final missing = entries.indexWhere(
      (e) =>
          paper.indexed.isEmpty ||
          (!e.untouched && (e.prompt.trim().isEmpty || e.step.trim().isEmpty)),
    );
    if (missing >= 0) {
      setState(() {
        error = '${PaperZh.question(missing + 1)} · ${PaperZh.invalid}';
        rejectionCount++;
      });
      if (showSnackBar) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error!)));
      }
      return;
    }
    ref.read(studyProvider.notifier).record(paper);
    context.replace('/diagnosis');
  }

  @override
  Widget build(BuildContext context) {
    final review = stage == _Stage.review;
    final liveState = widget.sample ? null : ref.watch(livePaperProvider);
    final liveFocused =
        !review &&
        (liveState is LiveReviewing ||
            liveState is LiveUploading ||
            liveState is LiveDiagnosing);
    final split =
        MediaQuery.sizeOf(context).width >= 840 &&
        MediaQuery.textScalerOf(context).scale(16) < 24;
    final canTake =
        kIsWeb ||
        [
          TargetPlatform.android,
          TargetPlatform.iOS,
        ].contains(defaultTargetPlatform);
    final isTabRoot = !widget.sample && !review;
    final compact = usesBottomBar(context);
    final liveConfigured = liveState != null && liveState is! LiveUnconfigured;
    final bodyContent = Pair(
      main: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!review) ...[
            if (liveConfigured) ...[
              LiveCaptureSection(split: split),
              if (!liveFocused) ...[gap16, const InstantPaperSection()],
            ] else ...[
              const InstantPaperSection(),
            ],
            if (!liveFocused) ...[
              gap16,
              Panel(
                padding: 16,
                child: Accordion(
                  shape: const Border(),
                  title: const Text(
                    InstantPaperZh.advancedToolsTitle,
                    style: strong,
                  ),
                  subtitle: const Text(
                    InstantPaperZh.advancedToolsSub,
                    style: caption,
                  ),
                  children: [
                    gap8,
                    const Text(LivePaperZh.manualPrivacyNote, style: caption),
                    gap8,
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (canTake)
                          OutlinedButton.icon(
                            onPressed: stage == _Stage.picking
                                ? null
                                : () => pick(ImageSource.camera),
                            icon: const Glyph('camera'),
                            label: const Text(PaperZh.camera),
                          ),
                        OutlinedButton.icon(
                          onPressed: stage == _Stage.picking
                              ? null
                              : () => pick(ImageSource.gallery),
                          icon: const Glyph('images'),
                          label: const Text(PaperZh.album),
                        ),
                      ],
                    ),
                    gap8,
                    Photos(
                      pages,
                      onRemove: (i) => setState(() => pages.removeAt(i)),
                    ),
                    if (error != null) Text(error!, style: caption),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        TextButton(
                          onPressed: stage == _Stage.picking
                              ? null
                              : () => start([
                                  for (
                                    int i = 0;
                                    i < (pages.isEmpty ? 1 : pages.length);
                                    i++
                                  )
                                    Entry('', '', Mark.unknown, page: i + 1),
                                ]),
                          child: Text(
                            pages.isEmpty ? PaperZh.manual : PaperZh.next,
                          ),
                        ),
                        TextButton(
                          onPressed: stage == _Stage.picking
                              ? null
                              : () => start(examples(), example: true),
                          child: const Text(PaperZh.sample),
                        ),
                        TextButton(
                          onPressed: () => context.push('/reference'),
                          child: const Text(PaperZh.reference),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ] else ...[
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Label(
                      sample
                          ? LivePaperZh.sampleBadge
                          : LivePaperZh.manualBadge,
                      color: sample ? sun : paper,
                    ),
                    gap8,
                    const SectionHeading(PaperZh.source, style: strong),
                    gap8,
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final s in PaperSource.values)
                          ChoiceChip(
                            label: Text(PaperZh.sources[s.index]),
                            selected: source == s,
                            selectedColor: mint,
                            onSelected: (_) => setState(() => source = s),
                          ),
                      ],
                    ),
                    gap8,
                    Text(PaperZh.transcribed(entries.length), style: caption),
                    if (!sample && entries.length > 1)
                      const Text(PaperZh.blank, style: caption),
                    if (split) ...[
                      gap16,
                      const Text(PaperZh.review, style: strong),
                      gap8,
                      FilledButton(
                        onPressed: submit,
                        child: const Text(PaperZh.confirm),
                      ),
                      if (error case final message?) ...[
                        gap8,
                        Semantics(
                          key: ValueKey(rejectionCount),
                          container: true,
                          liveRegion: true,
                          child: Text(message),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              gap16,
              if (!split && sample) ...[
                const Diagram(),
                gap8,
                const Text(PaperZh.sampleNote),
                gap16,
              ],
              if (!sample && pages.isNotEmpty && !split) Photos(pages),
              for (final (i, entry) in entries.indexed) ...[
                _Editor(
                  key: ValueKey(i),
                  entry: entry,
                  index: i,
                  onChanged: (value) => entries[i] = value,
                ),
                gap8,
              ],
              if (entries.length < 30)
                TextButton(
                  onPressed: () => setState(
                    () => entries.add(
                      Entry('', '', Mark.unknown, page: entries.last.page),
                    ),
                  ),
                  child: const Text('+  ${PaperZh.add}'),
                ),
              if (!split && error != null) Text(error!),
            ],
          ],
        ),
        side: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (review && !split)
              const SizedBox.shrink()
            else if (review && sample) ...[
              const Diagram(),
              gap16,
              const Text(PaperZh.sampleNote),
            ] else if (liveState is LiveReviewing &&
                liveState.localPages.isNotEmpty) ...[
              LiveDraftPagesList(pages: liveState.localPages),
            ] else ...[
              const Panel(
                color: Color(0xfffff7de),
                child: Text(PaperZh.privacy),
              ),
              if (review &&
                  pages.isNotEmpty &&
                  MediaQuery.sizeOf(context).width >= 840)
                Photos(pages),
            ],
          ],
        ),
      );
    if (isTabRoot) {
      return Scaffold(
        appBar: const DuviShellAppBar(activeIndex: 2),
        bottomNavigationBar: compact ? const StudyNavigation(2) : null,
        body: SafeArea(child: bodyContent),
      );
    }
    return Detail(
      review || liveState is LiveReviewing ? PaperZh.check : PaperZh.title,
      bottom: review && !split
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                child: FilledButton(
                  onPressed: () => submit(showSnackBar: true),
                  child: const Text(PaperZh.confirm),
                ),
              ),
            )
          : null,
      child: bodyContent,
    );
  }
}

class _Editor extends StatefulWidget {
  const _Editor({
    super.key,
    required this.index,
    required this.entry,
    required this.onChanged,
  });
  final int index;
  final Entry entry;
  final ValueChanged<Entry> onChanged;
  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late Entry entry = widget.entry;
  late bool editing = entry.prompt.isEmpty;
  void save({String? prompt, String? step, Mark? mark}) {
    setState(
      () => entry = Entry(
        prompt ?? entry.prompt,
        step ?? entry.step,
        mark ?? entry.mark,
        page: entry.page,
      ),
    );
    widget.onChanged(entry);
  }

  @override
  Widget build(BuildContext context) => Panel(
    padding: 16,
    child: Accordion(
      shape: const Border(),
      initiallyExpanded: widget.index == 0,
      maintainState: true,
      title: Text(
        '${PaperZh.question(widget.index + 1)}  ·  ${PaperZh.page(entry.page)}',
        style: strong,
      ),
      subtitle: Text(PaperZh.markLabel(entry.mark), style: caption),
      children: [
        gap8,
        if (editing)
          TextFormField(
            autofillHints: null,
            initialValue: entry.prompt,
            maxLines: null,
            maxLength: 1500,
            decoration: const InputDecoration(labelText: PaperZh.prompt),
            onChanged: (s) => save(prompt: s),
          )
        else
          StudyText(entry.prompt, style: body),
        TextButton(
          onPressed: () => setState(() => editing = !editing),
          child: Text(editing ? PaperZh.preview : PaperZh.edit),
        ),
        gap8,
        TextFormField(
          autofillHints: null,
          initialValue: entry.step,
          maxLines: null,
          maxLength: 1000,
          decoration: const InputDecoration(labelText: PaperZh.answer),
          onChanged: (s) => save(step: s),
        ),
        const Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(PaperZh.mark, style: caption),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final m in Mark.values)
              ChoiceChip(
                label: Text(PaperZh.markLabel(m)),
                selected: entry.mark == m,
                onSelected: (_) => save(mark: m),
                selectedColor: m == Mark.wrong ? sun : mint,
              ),
          ],
        ),
      ],
    ),
  );
}
