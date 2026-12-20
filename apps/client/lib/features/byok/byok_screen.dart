import 'package:file_selector/file_selector.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import 'byok_controller.dart';
import 'byok_models.dart';
import 'byok_widgets.dart';
import 'l10n/byok_zh.dart';

class ByokScreen extends ConsumerWidget {
  const ByokScreen({super.key});

  Future<void> _openEditor(
    BuildContext context,
    WidgetRef ref, {
    ByokProfile? initial,
    ByokPreset? preset,
  }) async {
    final saved = await showDialog<ByokProfile>(
      context: context,
      builder: (_) =>
          ByokProfileEditorDialog(initial: initial, initialPreset: preset),
    );
    if (saved == null) return;
    await ref.read(byokProvider.notifier).saveProfile(saved);
  }

  Future<void> _importFromPaste(BuildContext context, WidgetRef ref) async {
    final raw = await showDialog<String>(
      context: context,
      builder: (_) => const WorkBuddyImportDialog(),
    );
    if (raw == null || raw.trim().isEmpty || !context.mounted) return;
    await _applyImport(context, ref, raw);
  }

  Future<void> _importFromFile(BuildContext context, WidgetRef ref) async {
    try {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(label: 'JSON', extensions: ['json']),
        ],
      );
      if (file == null || !context.mounted) return;
      final content = await file.readAsString();
      if (!context.mounted) return;
      await _applyImport(context, ref, content);
    } on Object {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(ByokZh.importFailed)));
    }
  }

  Future<void> _applyImport(
    BuildContext context,
    WidgetRef ref,
    String raw,
  ) async {
    final count = await ref.read(byokProvider.notifier).importWorkBuddyJson(raw);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          count > 0 ? ByokZh.importSuccess(count) : ByokZh.importFailed,
        ),
      ),
    );
  }

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text(ByokZh.clearConfirmTitle),
        content: const Text(ByokZh.clearConfirmBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text(ByokZh.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text(ByokZh.clearAll),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref.read(byokProvider.notifier).clearAll();
    if (!context.mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text(ByokZh.clearDone)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(byokProvider);
    final config = state.config;
    final notifier = ref.read(byokProvider.notifier);

    return Detail(
      ByokZh.title,
      child: Pair(
        main: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Panel(
              color: const Color(0xffe7f6f4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Label(
                    ByokZh.badge,
                    color: Colors.white,
                    foreground: teal,
                  ),
                  gap16,
                  const SectionHeading(ByokZh.title, style: title, level: 2),
                  gap8,
                  const Text(ByokZh.subtitle, style: body),
                  gap8,
                  const Text(ByokZh.privacyNote, style: caption),
                  gap16,
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () => _openEditor(
                          context,
                          ref,
                          preset: ByokPreset.workbuddy,
                        ),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text(ByokZh.addProfile),
                      ),
                      OutlinedButton.icon(
                        onPressed: () => _importFromPaste(context, ref),
                        icon: const Icon(Icons.code_rounded),
                        label: const Text(ByokZh.importWorkBuddy),
                      ),
                      TextButton.icon(
                        onPressed: () => _importFromFile(context, ref),
                        icon: const Icon(Icons.upload_file_rounded),
                        label: const Text(ByokZh.importFile),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            gap24,
            const SectionHeading(ByokZh.profilesTitle),
            gap16,
            if (config.profiles.isEmpty)
              Panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(ByokZh.emptyProfiles, style: body),
                    gap16,
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final preset in const [
                          ByokPreset.workbuddy,
                          ByokPreset.bailian,
                          ByokPreset.openai,
                          ByokPreset.deepseek,
                          ByokPreset.anthropic,
                          ByokPreset.ollama,
                        ])
                          ActionChip(
                            label: Text(ByokZh.presetName(preset)),
                            onPressed: () =>
                                _openEditor(context, ref, preset: preset),
                          ),
                      ],
                    ),
                  ],
                ),
              )
            else
              for (final profile in config.profiles) ...[
                _ProfileCard(
                  profile: profile,
                  isActive: config.activeProfile?.id == profile.id,
                  isVision: config.effectiveVisionProfile?.id == profile.id,
                  connection: state.connection,
                  onSelectActive: () => notifier.selectActiveProfile(profile.id),
                  onSelectVision: () => notifier.selectVisionProfile(profile.id),
                  onTest: () => notifier.testConnection(profile),
                  onEdit: () => _openEditor(context, ref, initial: profile),
                  onDelete: () => notifier.deleteProfile(profile.id),
                ),
                gap16,
              ],
          ],
        ),
        side: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Panel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SectionHeading(ByokZh.routingTitle, style: strong),
                  gap8,
                  const Text(ByokZh.routingHint, style: caption),
                  gap16,
                  _RouteRow(
                    label: ByokZh.defaultRouteLabel,
                    value: config.activeProfile?.name ?? ByokZh.statusUnconfigured,
                    ready: config.isConfigured,
                  ),
                  const Divider(height: 24),
                  _RouteRow(
                    label: ByokZh.visionRouteLabel,
                    value: config.effectiveVisionProfile?.name ??
                        ByokZh.statusUnconfigured,
                    ready: config.hasVisionConfigured,
                  ),
                ],
              ),
            ),
            gap16,
            const Panel(
              color: Color(0xfffff7de),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SectionHeading(ByokZh.workBuddyGuideTitle, style: strong),
                  gap8,
                  Text(ByokZh.workBuddyGuideBody, style: caption),
                ],
              ),
            ),
            if (config.profiles.isNotEmpty) ...[
              gap16,
              SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: () => _confirmClear(context, ref),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: const Text(ByokZh.clearAll),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RouteRow extends StatelessWidget {
  const _RouteRow({
    required this.label,
    required this.value,
    required this.ready,
  });

  final String label;
  final String value;
  final bool ready;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: caption),
              const SizedBox(height: 4),
              Text(value, style: strong),
            ],
          ),
        ),
        Label(
          ready ? ByokZh.statusConnected : ByokZh.statusUnconfigured,
          color: ready ? mint : paper,
        ),
      ],
    );
  }
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({
    required this.profile,
    required this.isActive,
    required this.isVision,
    required this.connection,
    required this.onSelectActive,
    required this.onSelectVision,
    required this.onTest,
    required this.onEdit,
    required this.onDelete,
  });

  final ByokProfile profile;
  final bool isActive;
  final bool isVision;
  final ByokConnectionState connection;
  final VoidCallback onSelectActive;
  final VoidCallback onSelectVision;
  final VoidCallback onTest;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final testing =
        connection is ByokConnectionTesting &&
        (connection as ByokConnectionTesting).profileId == profile.id;
    final verified =
        connection is ByokConnectionVerified &&
        (connection as ByokConnectionVerified).profileId == profile.id
        ? connection as ByokConnectionVerified
        : null;
    final failed =
        connection is ByokConnectionFailed &&
        (connection as ByokConnectionFailed).profileId == profile.id
        ? connection as ByokConnectionFailed
        : null;

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(profile.name, style: strong),
              if (isActive) const Label(ByokZh.activeBadge, color: mint),
              if (isVision && profile.supportsImages)
                const Label(ByokZh.visionBadge, color: sun),
            ],
          ),
          gap8,
          Text(
            '${profile.model} · ${profile.maskedKey}',
            style: caption.copyWith(color: ink),
          ),
          Text(profile.endpointUrl, style: caption),
          gap8,
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              if (profile.supportsImages) const Label(ByokZh.statusVisionReady),
              if (profile.supportsReasoning) const Label(ByokZh.badgeReasoning),
              if (profile.supportsToolCall) const Label(ByokZh.badgeToolCall),
            ],
          ),
          if (testing) ...[
            gap16,
            const Text(ByokZh.testing, style: caption),
          ] else if (verified != null) ...[
            gap16,
            Semantics(
              liveRegion: true,
              child: Label(
                ByokZh.connectedSummary(verified.latencyMs, verified.model),
                color: const Color(0xffe1fbf3),
                foreground: teal,
              ),
            ),
          ] else if (failed != null) ...[
            gap16,
            Semantics(
              liveRegion: true,
              child: Label(
                ByokZh.failedSummary(failed.message),
                color: const Color(0xfffff0ee),
                foreground: const Color(0xffb42318),
              ),
            ),
          ],
          gap16,
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!isActive)
                FilledButton(
                  onPressed: onSelectActive,
                  child: const Text(ByokZh.setActive),
                ),
              if (profile.supportsImages && !isVision)
                OutlinedButton(
                  onPressed: onSelectVision,
                  child: const Text(ByokZh.setVision),
                ),
              OutlinedButton(
                onPressed: testing ? null : onTest,
                child: const Text(ByokZh.testConnection),
              ),
              TextButton(
                onPressed: onEdit,
                child: const Text(ByokZh.editProfile),
              ),
              TextButton(
                onPressed: onDelete,
                child: const Text(ByokZh.delete),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
