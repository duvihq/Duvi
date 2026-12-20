import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/paper_zh.dart';
import '../../ui/studio.dart';
import '../../ui/study_text.dart';
import '../byok/byok_controller.dart';
import 'instant_paper_controller.dart';
import 'intake.dart';
import 'l10n/instant_paper_zh.dart';

class InstantPaperSection extends ConsumerWidget {
  const InstantPaperSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(instantPaperProvider);
    final byokConfig = ref.watch(byokProvider).config;
    final notifier = ref.read(instantPaperProvider.notifier);

    return switch (state) {
      InstantPaperIdle(:final source, :final pages, :final error) => _ComposerCard(
        source: source,
        pages: pages,
        error: error,
        picking: false,
        hasVisionByok: byokConfig.hasVisionConfigured,
        visionModelName: byokConfig.effectiveVisionProfile?.model,
        onSelectSource: notifier.setSource,
        onPick: notifier.pickPhotos,
        onRemove: notifier.removePhoto,
        onAnalyze: notifier.analyzeCurrentPhotos,
        onSampleInstant: notifier.analyzeSampleInstant,
      ),
      InstantPaperPicking(:final source, :final pages) => _ComposerCard(
        source: source,
        pages: pages,
        error: null,
        picking: true,
        hasVisionByok: byokConfig.hasVisionConfigured,
        visionModelName: byokConfig.effectiveVisionProfile?.model,
        onSelectSource: notifier.setSource,
        onPick: notifier.pickPhotos,
        onRemove: notifier.removePhoto,
        onAnalyze: notifier.analyzeCurrentPhotos,
        onSampleInstant: notifier.analyzeSampleInstant,
      ),
      InstantPaperAnalyzing() => const Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SectionHeading(InstantPaperZh.title),
            gap16,
            LinearProgressIndicator(semanticsLabel: InstantPaperZh.analyzing),
            gap8,
            Text(InstantPaperZh.analyzing, style: body),
          ],
        ),
      ),
      InstantPaperAnalyzed(:final report, :final usedByok) => _ReportCard(
        report: report,
        usedByok: usedByok,
        onReset: notifier.reset,
      ),
      InstantPaperError(:final message, :final source, :final pages) =>
        _ComposerCard(
          source: source,
          pages: pages,
          error: message,
          picking: false,
          hasVisionByok: byokConfig.hasVisionConfigured,
          visionModelName: byokConfig.effectiveVisionProfile?.model,
          onSelectSource: notifier.setSource,
          onPick: notifier.pickPhotos,
          onRemove: notifier.removePhoto,
          onAnalyze: notifier.analyzeCurrentPhotos,
          onSampleInstant: notifier.analyzeSampleInstant,
        ),
    };
  }
}

class _ComposerCard extends StatelessWidget {
  const _ComposerCard({
    required this.source,
    required this.pages,
    required this.error,
    required this.picking,
    required this.hasVisionByok,
    required this.visionModelName,
    required this.onSelectSource,
    required this.onPick,
    required this.onRemove,
    required this.onAnalyze,
    required this.onSampleInstant,
  });

  final PaperSource source;
  final List<Photo> pages;
  final String? error;
  final bool picking;
  final bool hasVisionByok;
  final String? visionModelName;
  final ValueChanged<PaperSource> onSelectSource;
  final ValueChanged<ImageSource> onPick;
  final ValueChanged<int> onRemove;
  final VoidCallback onAnalyze;
  final VoidCallback onSampleInstant;

  @override
  Widget build(BuildContext context) {
    final canTake =
        kIsWeb ||
        const [
          TargetPlatform.android,
          TargetPlatform.iOS,
        ].contains(defaultTargetPlatform);

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const SectionHeading(InstantPaperZh.title),
              const Label(InstantPaperZh.badge, color: mint),
              if (hasVisionByok && visionModelName != null)
                Label(visionModelName!, color: const Color(0xffe8e7ff)),
            ],
          ),
          gap8,
          const Text(InstantPaperZh.subtitle, style: body),
          gap8,
          const Text(PaperZh.hint, style: caption),
          if (!hasVisionByok) ...[
            gap16,
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xfffff7de),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: sun),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(InstantPaperZh.needByokTitle, style: strong),
                  const SizedBox(height: 4),
                  const Text(InstantPaperZh.needByokBody, style: caption),
                  gap8,
                  OutlinedButton.icon(
                    onPressed: () => context.push('/byok'),
                    icon: const Icon(Icons.vpn_key_outlined),
                    label: const Text(InstantPaperZh.configureByok),
                  ),
                ],
              ),
            ),
          ],
          gap16,
          const Text(PaperZh.source, style: strong),
          gap8,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final s in PaperSource.values)
                ChoiceChip(
                  label: Text(PaperZh.sources[s.index]),
                  selected: source == s,
                  selectedColor: mint,
                  onSelected: (_) => onSelectSource(s),
                ),
            ],
          ),
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (canTake)
                OutlinedButton.icon(
                  onPressed: picking ? null : () => onPick(ImageSource.camera),
                  icon: const Glyph('camera'),
                  label: const Text(PaperZh.camera),
                ),
              OutlinedButton.icon(
                onPressed: picking ? null : () => onPick(ImageSource.gallery),
                icon: const Glyph('images'),
                label: const Text(PaperZh.album),
              ),
            ],
          ),
          if (pages.isNotEmpty) ...[
            gap16,
            Photos(pages, onRemove: onRemove),
          ],
          if (error case final message?) ...[
            gap8,
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: caption.copyWith(color: const Color(0xffb42318)),
              ),
            ),
          ],
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: pages.isEmpty || picking ? null : onAnalyze,
                icon: const Icon(Icons.auto_awesome_rounded),
                label: const Text(InstantPaperZh.analyzeAction),
              ),
              OutlinedButton.icon(
                onPressed: picking ? null : onSampleInstant,
                icon: const Glyph('scan-text', size: 18),
                label: const Text(InstantPaperZh.sampleInstantAction),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({
    required this.report,
    required this.usedByok,
    required this.onReset,
  });

  final InstantPaperReport report;
  final bool usedByok;
  final VoidCallback onReset;

  @override
  Widget build(BuildContext context) {
    final firstVideoId =
        report.findings.where((f) => f.isWrong).firstOrNull?.recommendedVideoId ??
        report.findings.firstOrNull?.recommendedVideoId ??
        'bisector';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Panel(
          color: const Color(0xffe7f6f4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const SectionHeading(InstantPaperZh.reportTitle),
                  Label(
                    usedByok
                        ? InstantPaperZh.byokReportBadge
                        : InstantPaperZh.sampleReportBadge,
                    color: usedByok ? mint : sun,
                  ),
                ],
              ),
              gap8,
              Text(report.summary, style: body),
              if (report.weakNodes.isNotEmpty) ...[
                gap16,
                const Text(InstantPaperZh.weakNodesTitle, style: caption),
                gap8,
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final node in report.weakNodes)
                      Label(node, color: Colors.white, foreground: ink),
                  ],
                ),
              ],
              gap16,
              const Text(InstantPaperZh.planAdviceTitle, style: strong),
              const SizedBox(height: 4),
              Text(report.planAdvice, style: body),
              gap16,
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton(
                    onPressed: () => context.go('/'),
                    child: const Text(InstantPaperZh.openPlan),
                  ),
                  OutlinedButton(
                    onPressed: () => context.go('/videos?lesson=$firstVideoId'),
                    child: const Text(InstantPaperZh.openVideo),
                  ),
                  TextButton(
                    onPressed: onReset,
                    child: const Text(InstantPaperZh.reanalyzeNew),
                  ),
                ],
              ),
            ],
          ),
        ),
        gap16,
        const SectionHeading(InstantPaperZh.findingsTitle, style: strong),
        gap8,
        for (final finding in report.findings) ...[
          Panel(
            padding: 16,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(finding.questionNumber, style: strong),
                    Label(
                      finding.isWrong
                          ? InstantPaperZh.wrongBadge
                          : InstantPaperZh.correctBadge,
                      color: finding.isWrong ? sun : mint,
                    ),
                    Label(finding.knowledgeNode, color: paper),
                  ],
                ),
                gap8,
                StudyText(finding.prompt, style: body),
                gap8,
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: paper,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(InstantPaperZh.studentStepLabel, style: caption),
                      const SizedBox(height: 4),
                      StudyText(finding.studentStep, style: strong),
                    ],
                  ),
                ),
                gap8,
                Text(
                  '${InstantPaperZh.rootCauseLabel}：${finding.rootCause}',
                  style: body,
                ),
                const SizedBox(height: 4),
                Text(
                  '${InstantPaperZh.approachLabel}：${finding.correctApproach}',
                  style: caption.copyWith(color: teal),
                ),
              ],
            ),
          ),
          gap8,
        ],
      ],
    );
  }
}
