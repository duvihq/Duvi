import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import '../byok/byok_controller.dart';
import '../byok/byok_models.dart';
import '../desk/study_controller.dart';
import 'l10n/planner_zh.dart';
import 'planner_controller.dart';
import 'planner_models.dart';

class PaceFeedback extends ConsumerWidget {
  const PaceFeedback(this.result, {super.key});

  final PlanAiAdjusted result;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(plannerProvider.notifier);
    final profile = ref.watch(
      byokProvider.select((s) => s.config.activeProfile),
    );
    final minutes = ref.watch(studyProvider.select((day) => day.budget));
    final target = profile == null
        ? null
        : validateByokEndpoint(profile.endpointUrl);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(PlannerZh.shiftBannerTitle, style: strong),
              Label(PlannerZh.localAdjustedBadge, color: mint),
            ],
          ),
          gap8,
          Semantics(
            liveRegion: true,
            child: Text(result.paceNotes.join('\n'), style: body),
          ),
          if (profile != null &&
              target != null &&
              profile.hasValidCredentials) ...[
            const Divider(height: 24),
            ...switch (result.advice) {
              AdvicePending() => [
                const LinearProgressIndicator(
                  semanticsLabel: PlannerZh.recalibrating,
                ),
                gap8,
                const Text(PlannerZh.adviceSent, style: caption),
                TextButton(
                  onPressed: notifier.stopAdvice,
                  child: const Text(PlannerZh.stopAdvice),
                ),
              ],
              final AdviceReady ready => [
                const Text(PlannerZh.adviceLabel, style: strong),
                gap8,
                Text(ready.summary, style: body),
                Text(ready.paceNote, style: caption),
                Text(ready.methodTip, style: caption.copyWith(color: teal)),
                TextButton(
                  onPressed: notifier.stopAdvice,
                  child: const Text(PlannerZh.dismissAdvice),
                ),
              ],
              AdviceIdle() || AdviceFailed() => [
                if (result.advice is AdviceFailed)
                  Semantics(
                    liveRegion: true,
                    child: const Text(PlannerZh.adviceFailed, style: strong),
                  ),
                Text(
                  PlannerZh.adviceNotice(target.origin, minutes),
                  style: caption,
                ),
                gap8,
                OutlinedButton(
                  onPressed: () => notifier.requestAdvice(
                    plan: result,
                    confirmed: profile,
                    minutes: minutes,
                  ),
                  child: const Text(PlannerZh.sendAdvice),
                ),
              ],
            },
          ],
        ],
      ),
    );
  }
}
