import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import 'l10n/settings_zh.dart';
import 'settings_models.dart';

enum SettingsSection {
  account(
    Icons.person_outline,
    SettingsZh.account,
    SettingsZh.accountSummary,
    teal,
  ),
  guardian(
    Icons.group_outlined,
    SettingsZh.guardian,
    SettingsZh.guardianSummary,
    violet,
  ),
  consent(
    Icons.verified_user_outlined,
    SettingsZh.consent,
    SettingsZh.consentSummary,
    teal,
  ),
  retention(
    Icons.schedule,
    SettingsZh.retention,
    SettingsZh.retentionSummary,
    violet,
  ),
  export(
    Icons.download_outlined,
    SettingsZh.export,
    SettingsZh.exportSummary,
    teal,
  ),
  deletion(
    Icons.delete_outline,
    SettingsZh.deletion,
    SettingsZh.deletionSummary,
    Color(0xffa22640),
  );

  const SettingsSection(this.icon, this.label, this.detail, this.accent);

  final IconData icon;
  final String label, detail;
  final Color accent;
}

class SectionIntro extends StatelessWidget {
  const SectionIntro(this.section, {super.key});

  final SettingsSection section;

  @override
  Widget build(BuildContext context) => Panel(
    color: const Color(0xffedf0ff),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(section.icon, color: section.accent, size: 32),
        gap8,
        Semantics(header: true, child: Text(section.label, style: title)),
        Text(section.detail, style: body),
      ],
    ),
  );
}

class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.children, this.title});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title case final text?) ...[
          Semantics(header: true, child: Text(text, style: heading)),
          gap8,
        ],
        ...children,
      ],
    ),
  );
}

class SettingsMenuTile extends StatelessWidget {
  const SettingsMenuTile(this.section, {super.key, required this.open});

  final SettingsSection section;
  final VoidCallback open;

  @override
  Widget build(BuildContext context) => Panel(
    padding: 0,
    child: ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 18),
      leading: DecoratedBox(
        decoration: BoxDecoration(
          color: section.accent.withValues(alpha: .09),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(section.icon, color: section.accent),
        ),
      ),
      title: Text(section.label, style: strong),
      subtitle: Text(section.detail, style: caption),
      trailing: const ExcludeSemantics(
        child: Icon(Icons.chevron_right, color: muted),
      ),
      onTap: open,
    ),
  );
}

class SettingsField extends StatefulWidget {
  const SettingsField({
    super.key,
    required this.label,
    required this.hint,
    required this.button,
    required this.submit,
    this.initial = '',
    this.invitation = false,
  });

  final String label, hint, button, initial;
  final bool invitation;
  final Future<bool> Function(String) submit;

  @override
  State<SettingsField> createState() => _SettingsFieldState();
}

class _SettingsFieldState extends State<SettingsField> {
  final _form = GlobalKey<FormState>();
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final succeeded = await widget.submit(_controller.text.trim());
    if (mounted && succeeded && widget.invitation) _controller.clear();
  }

  @override
  Widget build(BuildContext context) => Form(
    key: _form,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextFormField(
          controller: _controller,
          autofillHints: null,
          autocorrect: !widget.invitation,
          enableSuggestions: !widget.invitation,
          textInputAction: TextInputAction.done,
          onFieldSubmitted: (_) => _submit(),
          validator: (value) {
            final text = (value ?? '').trim();
            final invalid = widget.invitation
                ? !RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch(text)
                : text.isEmpty || text.runes.length > 80;
            return invalid ? widget.hint : null;
          },
          decoration: InputDecoration(
            labelText: widget.label,
            hintText: widget.hint,
          ),
        ),
        gap16,
        FilledButton(onPressed: _submit, child: Text(widget.button)),
      ],
    ),
  );
}

String formatDate(BuildContext context, DateTime value) =>
    MaterialLocalizations.of(context).formatFullDate(value);

String formatTime(BuildContext context, DateTime value) {
  final local = value.toLocal();
  final day = formatDate(context, local);
  final time = MaterialLocalizations.of(context)
      .formatTimeOfDay(TimeOfDay.fromDateTime(local));
  return '$day $time';
}

class ConsentHistory extends StatelessWidget {
  const ConsentHistory(this.entries, {super.key});

  final List<ConsentEntry> entries;

  @override
  Widget build(BuildContext context) => entries.isEmpty
      ? const SizedBox.shrink()
      : Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            gap16,
            const Text(SettingsZh.consentHistory, style: strong),
            for (final entry in entries.reversed.take(5))
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  '${entry.decision == ConsentDecision.granted ? SettingsZh.granted : SettingsZh.withdrawn}'
                  ' · ${SettingsZh.consentVersion(entry.version)}'
                  ' · ${formatTime(context, entry.recordedAt)}',
                  style: caption,
                ),
              ),
          ],
        );
}

Future<bool> confirmSetting(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(SettingsZh.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: SettingsSection.deletion.accent,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;
