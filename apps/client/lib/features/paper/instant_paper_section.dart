import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/paper_zh.dart';
import '../../ui/motion.dart';
import '../../ui/studio.dart';
import '../byok/byok_controller.dart';
import '../byok/byok_models.dart';
import 'instant_paper_controller.dart';
import 'instant_paper_photos.dart';
import 'instant_paper_review.dart';
import 'l10n/instant_paper_zh.dart';

class InstantPaperSection extends ConsumerWidget {
  const InstantPaperSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(instantPaperProvider);
    return switch (state) {
      final InstantPaperDraft draft => _ComposerCard(draft: draft),
      InstantPaperPicking(:final draft) => _ComposerCard(
        draft: draft,
        picking: true,
      ),
      InstantPaperAnalyzing() => Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SectionHeading(InstantPaperZh.title),
            gap16,
            const DelayedProgressIndicator(
              statusLabel: InstantPaperZh.analyzing,
              linear: true,
            ),
            gap8,
            const Text(InstantPaperZh.cancelNote, style: caption),
            gap8,
            OutlinedButton(
              onPressed: ref.read(instantPaperProvider.notifier).cancelAnalysis,
              child: const Text(InstantPaperZh.cancel),
            ),
          ],
        ),
      ),
      final InstantPaperResult result => InstantPaperReview(result),
    };
  }
}

class _ComposerCard extends ConsumerWidget {
  const _ComposerCard({required this.draft, this.picking = false});

  final InstantPaperDraft draft;
  final bool picking;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(instantPaperProvider.notifier);
    final profile = ref.watch(
      byokProvider.select((s) => s.config.effectiveVisionProfile),
    );
    final endpoint =
        profile != null && profile.supportsImages && profile.hasValidCredentials
        ? validateByokEndpoint(profile.endpointUrl)
        : null;
    final canTake =
        kIsWeb ||
        const [
          TargetPlatform.android,
          TargetPlatform.iOS,
        ].contains(defaultTargetPlatform);
    final pages = draft.pages;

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
              if (endpoint != null)
                Label(profile!.model, color: const Color(0xffe8e7ff)),
            ],
          ),
          gap8,
          const Text(InstantPaperZh.subtitle, style: body),
          gap8,
          const Text(PaperZh.hint, style: caption),
          if (endpoint == null) ...[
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
                    onPressed: picking ? null : () => context.push('/byok'),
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
                  selected: draft.source == s,
                  selectedColor: mint,
                  onSelected: picking ? null : (_) => notifier.setSource(s),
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
                  onPressed: picking
                      ? null
                      : () => notifier.pickPhotos(ImageSource.camera),
                  icon: const Glyph('camera'),
                  label: const Text(PaperZh.camera),
                ),
              OutlinedButton.icon(
                onPressed: picking
                    ? null
                    : () => notifier.pickPhotos(ImageSource.gallery),
                icon: const Glyph('images'),
                label: const Text(PaperZh.album),
              ),
            ],
          ),
          if (pages.isNotEmpty) ...[
            gap16,
            InstantPaperPhotos(
              pages,
              onRemove: picking ? null : notifier.removePhoto,
            ),
          ],
          if (draft case InstantPaperError(:final message)) ...[
            gap8,
            Semantics(
              liveRegion: true,
              child: Text(
                message,
                style: caption.copyWith(color: const Color(0xffb42318)),
              ),
            ),
          ],
          if (pages.isNotEmpty && endpoint != null) ...[
            gap8,
            Text(
              isLoopbackHost(endpoint.host)
                  ? InstantPaperZh.localRoute(endpoint.origin, pages.length)
                  : InstantPaperZh.route(endpoint.origin, pages.length),
              style: caption,
            ),
          ],
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                onPressed: pages.isEmpty || picking || endpoint == null
                    ? null
                    : () => notifier.analyzeCurrentPhotos(destination: profile),
                icon: const Icon(Icons.auto_awesome_rounded),
                label: const Text(InstantPaperZh.analyzeAction),
              ),
              if (pages.isEmpty)
                OutlinedButton.icon(
                  onPressed: picking ? null : notifier.analyzeSampleInstant,
                  icon: const Glyph('scan-text', size: 18),
                  label: const Text(InstantPaperZh.sampleInstantAction),
                )
              else
                TextButton(
                  onPressed: picking ? null : notifier.reset,
                  child: const Text(InstantPaperZh.clearDraft),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
