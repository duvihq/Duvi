import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/live_paper_zh.dart';
import '../../l10n/paper_zh.dart';
import '../../ui/motion.dart';
import '../../ui/studio.dart';
import '../settings/auth_session.dart';
import '../settings/l10n/settings_zh.dart';
import '../settings/settings_sign_in.dart';
import 'live_draft_pages.dart';
import 'live_paper_controller.dart';
import 'live_paper_models.dart';
import 'live_paper_workflow.dart';
import 'live_review_section.dart';

class LiveCaptureSection extends ConsumerWidget {
  const LiveCaptureSection({super.key, required this.split});

  final bool split;

  Future<void> _signIn(BuildContext context, WidgetRef ref) async {
    final flow = ref.read(settingsSignInProvider);
    if (flow == null) return;
    try {
      final device = await flow.start();
      if (!context.mounted) return;
      final token = await showDialog<String>(
        context: context,
        builder: (_) => DeviceSignInDialog(flow: flow, device: device),
      );
      if (token == null || !context.mounted) return;
      ref.read(authSessionProvider.notifier).signIn(token);
    } on Object {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(SettingsZh.signInFailed)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(livePaperProvider);
    final controller = ref.read(livePaperProvider.notifier);
    return switch (state) {
      LiveUnconfigured() => _unconfiguredCard(),
      LiveSignedOut(:final noticeCode) => _signedOutCard(
        context,
        ref,
        noticeCode,
      ),
      LiveCheckingConsent() => const Panel(
        child: DelayedProgressIndicator(
          statusLabel: LivePaperZh.checkingConsent,
        ),
      ),
      final LiveConsentBlocked blocked => _consentBlockedCard(
        context,
        ref,
        controller,
        blocked,
      ),
      final LiveComposing draft => _composingCard(
        context,
        ref,
        controller,
        draft,
      ),
      final LiveUploading uploading => _uploadingCard(uploading),
      final LiveReviewing reviewing => LiveReviewSection(
        state: reviewing,
        split: split,
        onConfirmed: () {
          if (context.mounted) context.replace('/diagnosis');
        },
      ),
      final LiveDiagnosing diagnosing => _diagnosingCard(diagnosing),
      final LiveCompleted completed => _completedCard(
        context,
        controller,
        completed,
      ),
      final LiveRecoverableError error => _errorCard(controller, error),
    };
  }

  Widget _unconfiguredCard() => const Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SectionHeading(LivePaperZh.liveTitle),
            Label(LivePaperZh.liveBadge),
          ],
        ),
        gap8,
        Text(LivePaperZh.unconfiguredNotice, style: caption),
      ],
    ),
  );

  Widget _signedOutCard(
    BuildContext context,
    WidgetRef ref,
    String? noticeCode,
  ) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SectionHeading(LivePaperZh.liveTitle),
            Label(LivePaperZh.liveBadge, color: mint),
          ],
        ),
        gap8,
        if (noticeCode != null) ...[
          MotionReveal(
            child: MotionStateBox(
              color: const Color(0xfffff7de),
              borderColor: sun,
              child: Semantics(
                liveRegion: true,
                child: Text(
                  LivePaperZh.errorMessageForCode(noticeCode),
                  style: body,
                ),
              ),
            ),
          ),
          gap16,
        ],
        const Text(LivePaperZh.signInPrompt, style: body),
        gap8,
        const Text(LivePaperZh.livePrivacyNote, style: caption),
        gap16,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: () => _signIn(context, ref),
              child: const Text(LivePaperZh.signInAction),
            ),
            TextButton(
              onPressed: () => context.push('/settings'),
              child: const Text(LivePaperZh.openSettings),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _consentBlockedCard(
    BuildContext context,
    WidgetRef ref,
    LivePaperController controller,
    LiveConsentBlocked blocked,
  ) {
    final detail = switch (blocked.reason) {
      ConsentBlockReason.notStudentRole => LivePaperZh.notStudentRole,
      ConsentBlockReason.profileMissing => LivePaperZh.profileMissing,
      ConsentBlockReason.studentConsentRequired =>
        LivePaperZh.studentConsentNeeded,
      ConsentBlockReason.guardianConsentRequired =>
        LivePaperZh.guardianConsentNeeded,
      ConsentBlockReason.identityUnavailable => LivePaperZh.identityCheckFailed,
    };
    return Panel(
      child: MotionReveal(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SectionHeading(LivePaperZh.consentBlockedTitle),
                Label(LivePaperZh.liveBadge, color: sun),
              ],
            ),
            gap8,
            Semantics(liveRegion: true, child: Text(detail, style: body)),
            if (blocked.consentVersion case final version?) ...[
              gap8,
              Text(LivePaperZh.consentVersionLabel(version), style: caption),
            ],
            gap16,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (blocked.canGrantInApp)
                  FilledButton(
                    onPressed: () => controller.grantStudentConsentAndContinue(
                      blocked.consentVersion!,
                    ),
                    child: const Text(LivePaperZh.grantConsentAction),
                  ),
                OutlinedButton(
                  onPressed: () => context.push('/settings'),
                  child: const Text(LivePaperZh.openSettings),
                ),
                TextButton(
                  onPressed: controller.refreshConsent,
                  child: const Text(LivePaperZh.recheckConsentAction),
                ),
                TextButton(
                  onPressed: () =>
                      ref.read(authSessionProvider.notifier).signOut(),
                  child: const Text(LivePaperZh.signOutAction),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _composingCard(
    BuildContext context,
    WidgetRef ref,
    LivePaperController controller,
    LiveComposing draft,
  ) {
    final canCamera =
        kIsWeb ||
        const [
          TargetPlatform.android,
          TargetPlatform.iOS,
        ].contains(defaultTargetPlatform);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SectionHeading(LivePaperZh.liveTitle),
                    Label(LivePaperZh.liveBadge, color: mint),
                  ],
                ),
              ),
              TextButton(
                onPressed: () =>
                    ref.read(authSessionProvider.notifier).signOut(),
                child: const Text(LivePaperZh.signOutAction),
              ),
            ],
          ),
          gap8,
          const Text(LivePaperZh.uploadHint, style: caption),
          gap8,
          const Text(PaperZh.hint, style: caption),
          gap16,
          const Text(PaperZh.source, style: strong),
          gap8,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final source in PaperSource.values)
                ChoiceChip(
                  label: Text(PaperZh.sources[source.index]),
                  selected: draft.source == source,
                  selectedColor: mint,
                  onSelected: (_) => controller.setSource(source),
                ),
            ],
          ),
          gap16,
          const Text(LivePaperZh.markingStatusTitle, style: strong),
          gap8,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final status in PaperMarkingStatus.values)
                ChoiceChip(
                  label: Text(LivePaperZh.markingLabel(status)),
                  selected: draft.markingStatus == status,
                  selectedColor: mint,
                  onSelected: (_) => controller.setMarkingStatus(status),
                ),
            ],
          ),
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (canCamera)
                OutlinedButton.icon(
                  onPressed: draft.pages.length >= maxPaperPages
                      ? null
                      : () => controller.pickPages(CaptureOrigin.camera),
                  icon: const Glyph('camera'),
                  label: const Text(PaperZh.camera),
                ),
              OutlinedButton.icon(
                onPressed: draft.pages.length >= maxPaperPages
                    ? null
                    : () => controller.pickPages(CaptureOrigin.gallery),
                icon: const Glyph('images'),
                label: const Text(PaperZh.album),
              ),
            ],
          ),
          gap16,
          Text(LivePaperZh.pageSummary(draft.pages.length), style: caption),
          if (draft.pages.isNotEmpty) ...[
            gap8,
            LiveDraftPagesList(
              pages: draft.pages,
              onRemove: controller.removePage,
              onReorder: controller.reorderPage,
            ),
          ],
          if (draft.errorCode case final code?) ...[
            gap8,
            Semantics(
              key: ValueKey(draft.errorNonce),
              container: true,
              liveRegion: true,
              child: Text(LivePaperZh.errorMessageForCode(code), style: body),
            ),
          ],
          gap16,
          FilledButton(
            onPressed: draft.pages.isEmpty
                ? null
                : controller.uploadAndRecognize,
            child: const Text(LivePaperZh.uploadAndRecognize),
          ),
        ],
      ),
    );
  }

  Widget _uploadingCard(LiveUploading uploading) {
    final label = switch (uploading.phase) {
      LiveUploadPhase.creatingPaper => LivePaperZh.creatingPaper,
      LiveUploadPhase.uploadingPage => LivePaperZh.uploadingPage(
        uploading.uploadedPages,
        uploading.pages.length,
      ),
      LiveUploadPhase.recognizing => LivePaperZh.recognizingPaper,
    };
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(LivePaperZh.liveTitle),
          gap16,
          DelayedProgressIndicator(statusLabel: label, linear: true),
        ],
      ),
    );
  }

  Widget _diagnosingCard(LiveDiagnosing diagnosing) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeading(LivePaperZh.diagnosingTitle),
        gap16,
        DelayedProgressIndicator(
          statusLabel: LivePaperZh.diagnosingProgress(
            diagnosing.completedCount,
            diagnosing.totalCount,
          ),
          linear: true,
        ),
      ],
    ),
  );

  Widget _completedCard(
    BuildContext context,
    LivePaperController controller,
    LiveCompleted completed,
  ) => Panel(
    child: MotionReveal(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SectionHeading(LivePaperZh.completedBanner),
              Label(LivePaperZh.liveResultBadge, color: mint),
            ],
          ),
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: () => context.push('/diagnosis'),
                child: const Text(LivePaperZh.viewDiagnosis),
              ),
              OutlinedButton(
                onPressed: controller.startNewDraft,
                child: const Text(LivePaperZh.startNewPaper),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _errorCard(
    LivePaperController controller,
    LiveRecoverableError error,
  ) => Panel(
    color: const Color(0xfffff7de),
    child: MotionReveal(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionHeading(LivePaperZh.liveTitle),
          gap8,
          Semantics(
            liveRegion: true,
            child: Text(
              LivePaperZh.errorMessageForCode(error.code),
              style: body,
            ),
          ),
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton(
                onPressed: controller.recoverFromError,
                child: Text(
                  error.fallbackState is LiveReviewing
                      ? LivePaperZh.returnToEdit
                      : LivePaperZh.returnToPages,
                ),
              ),
              OutlinedButton(
                onPressed: controller.startNewDraft,
                child: const Text(LivePaperZh.startNewPaper),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
