import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import 'byok_controller.dart';
import 'byok_models.dart';
import 'l10n/byok_zh.dart';

class ByokStatusPill extends ConsumerWidget {
  const ByokStatusPill({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(byokProvider).config;
    final active = config.activeProfile;
    final configured = active != null;
    final label = configured
        ? (compact ? ByokZh.statusConnected : active.model)
        : ByokZh.statusUnconfigured;
    return Semantics(
      button: true,
      label: '${ByokZh.title}：$label',
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          backgroundColor: configured ? const Color(0xffe1fbf3) : paper,
          side: BorderSide(color: configured ? teal : edge),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        onPressed: () => context.push('/byok'),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              configured ? Icons.bolt_rounded : Icons.vpn_key_outlined,
              size: 18,
              color: configured ? teal : muted,
            ),
            const SizedBox(width: 6),
            Flexible(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: compact ? 76 : 136),
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: caption.copyWith(
                    color: configured ? teal : ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class ByokProfileEditorDialog extends StatefulWidget {
  const ByokProfileEditorDialog({super.key, this.initial, this.initialPreset});

  final ByokProfile? initial;
  final ByokPreset? initialPreset;

  @override
  State<ByokProfileEditorDialog> createState() =>
      _ByokProfileEditorDialogState();
}

class _ByokProfileEditorDialogState extends State<ByokProfileEditorDialog> {
  late ByokPreset _preset =
      widget.initial?.preset ?? widget.initialPreset ?? ByokPreset.workbuddy;
  late ByokProtocol _protocol = widget.initial?.protocol ?? _preset.protocol;
  late final TextEditingController _name = TextEditingController(
    text: widget.initial?.name ?? ByokZh.presetName(_preset),
  );
  late final TextEditingController _endpoint = TextEditingController(
    text: widget.initial?.endpointUrl ?? _preset.defaultEndpoint,
  );
  late final TextEditingController _apiKey = TextEditingController(
    text: widget.initial?.apiKey ?? '',
  );
  late final TextEditingController _model = TextEditingController(
    text: widget.initial?.model ?? _preset.defaultModel,
  );
  late bool _supportsImages =
      widget.initial?.supportsImages ?? _preset.supportsImages;
  late bool _supportsReasoning =
      widget.initial?.supportsReasoning ?? _preset.supportsReasoning;
  late bool _supportsToolCall =
      widget.initial?.supportsToolCall ?? _preset.supportsToolCall;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _endpoint.dispose();
    _apiKey.dispose();
    _model.dispose();
    super.dispose();
  }

  void _applyPreset(ByokPreset preset) {
    setState(() {
      _preset = preset;
      _protocol = preset.protocol;
      _name.text = ByokZh.presetName(preset);
      _endpoint.text = preset.defaultEndpoint;
      _model.text = preset.defaultModel;
      _supportsImages = preset.supportsImages;
      _supportsReasoning = preset.supportsReasoning;
      _supportsToolCall = preset.supportsToolCall;
      _error = null;
    });
  }

  void _submit() {
    final uri = validateByokEndpoint(_endpoint.text);
    if (uri == null) {
      setState(() => _error = ByokZh.invalidEndpoint);
      return;
    }
    final model = _model.text.trim();
    if (model.isEmpty) {
      setState(() => _error = ByokZh.invalidModel);
      return;
    }
    final key = _apiKey.text.trim();
    if (key.isEmpty && !isLoopbackHost(uri.host)) {
      setState(() => _error = ByokZh.missingKey);
      return;
    }
    final name = _name.text.trim().isEmpty
        ? '${ByokZh.presetName(_preset)} · $model'
        : _name.text.trim();
    final id = widget.initial?.id ??
        '${_preset.name}-${DateTime.now().microsecondsSinceEpoch}';
    Navigator.pop(
      context,
      ByokProfile(
        id: id,
        name: name,
        preset: _preset,
        protocol: _protocol,
        endpointUrl: uri.toString(),
        apiKey: key,
        model: model,
        supportsImages: _supportsImages,
        supportsReasoning: _supportsReasoning,
        supportsToolCall: _supportsToolCall,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(
        widget.initial == null ? ByokZh.addProfile : ByokZh.editProfile,
      ),
      content: SizedBox(
        width: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(ByokZh.presetLabel, style: caption),
            gap8,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final preset in ByokPreset.values)
                  ChoiceChip(
                    label: Text(ByokZh.presetName(preset)),
                    selected: _preset == preset,
                    selectedColor: mint,
                    onSelected: (_) => _applyPreset(preset),
                  ),
              ],
            ),
            gap16,
            TextField(
              controller: _name,
              autofillHints: null,
              decoration: const InputDecoration(
                labelText: ByokZh.nameLabel,
                hintText: ByokZh.nameHint,
              ),
            ),
            gap16,
            const Text(ByokZh.protocolLabel, style: caption),
            gap8,
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final protocol in ByokProtocol.values)
                  ChoiceChip(
                    label: Text(ByokZh.protocolName(protocol)),
                    selected: _protocol == protocol,
                    selectedColor: mint,
                    onSelected: (_) => setState(() => _protocol = protocol),
                  ),
              ],
            ),
            gap16,
            TextField(
              controller: _endpoint,
              autofillHints: null,
              decoration: const InputDecoration(
                labelText: ByokZh.endpointLabel,
                hintText: ByokZh.endpointHint,
              ),
            ),
            gap16,
            TextField(
              controller: _apiKey,
              autofillHints: null,
              obscureText: true,
              decoration: const InputDecoration(
                labelText: ByokZh.apiKeyLabel,
                hintText: ByokZh.apiKeyOptionalHint,
              ),
            ),
            gap16,
            TextField(
              controller: _model,
              autofillHints: null,
              decoration: const InputDecoration(
                labelText: ByokZh.modelLabel,
                hintText: ByokZh.modelHint,
              ),
            ),
            gap16,
            const Text(ByokZh.capabilitiesLabel, style: caption),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _supportsImages,
              title: const Text(ByokZh.supportsImages, style: body),
              onChanged: (v) => setState(() => _supportsImages = v ?? true),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _supportsReasoning,
              title: const Text(ByokZh.supportsReasoning, style: body),
              onChanged: (v) => setState(() => _supportsReasoning = v ?? false),
            ),
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _supportsToolCall,
              title: const Text(ByokZh.supportsToolCall, style: body),
              onChanged: (v) => setState(() => _supportsToolCall = v ?? true),
            ),
            if (_error case final message?) ...[
              gap8,
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  style: caption.copyWith(color: const Color(0xffb42318)),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(ByokZh.cancel),
        ),
        FilledButton(onPressed: _submit, child: const Text(ByokZh.save)),
      ],
    );
  }
}

class WorkBuddyImportDialog extends StatefulWidget {
  const WorkBuddyImportDialog({super.key});

  @override
  State<WorkBuddyImportDialog> createState() => _WorkBuddyImportDialogState();
}

class _WorkBuddyImportDialogState extends State<WorkBuddyImportDialog> {
  final TextEditingController _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text(ByokZh.importWorkBuddy),
      content: SizedBox(
        width: 480,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(ByokZh.workBuddyGuideBody, style: caption),
            gap16,
            TextField(
              controller: _input,
              autofillHints: null,
              maxLines: 8,
              decoration: const InputDecoration(
                labelText: ByokZh.importPasteHint,
                alignLabelWithHint: true,
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text(ByokZh.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _input.text),
          child: const Text(ByokZh.importAction),
        ),
      ],
    );
  }
}
