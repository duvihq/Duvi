import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../ui/studio.dart';
import 'l10n/settings_zh.dart';
import 'settings_models.dart';

class DeviceSignInDialog extends StatefulWidget {
  const DeviceSignInDialog({
    super.key,
    required this.flow,
    required this.device,
  });

  final SettingsSignIn flow;
  final DeviceSignIn device;

  @override
  State<DeviceSignInDialog> createState() => _DeviceSignInDialogState();
}

class _DeviceSignInDialogState extends State<DeviceSignInDialog> {
  late final Future<String?> _completion;

  @override
  void initState() {
    super.initState();
    _completion = _wait();
  }

  Future<String?> _wait() async {
    final token = await widget.flow.finish(widget.device, () => mounted);
    if (token != null &&
        mounted &&
        (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop(token);
    }
    return token;
  }

  Future<void> _open() async {
    try {
      if (await launchUrl(widget.device.verificationUri)) return;
    } on Exception {
      if (!mounted) return;
    }
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text(SettingsZh.signInFailed)));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    title: const Text(SettingsZh.signInCode),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(SettingsZh.signInCodeDetail, style: body),
        gap16,
        SelectableText(widget.device.userCode, style: heading),
        gap16,
        FutureBuilder<String?>(
          future: _completion,
          builder: (context, snapshot) => Semantics(
            liveRegion: true,
            child: Text(
              snapshot.connectionState == ConnectionState.done
                  ? SettingsZh.signInFailed
                  : SettingsZh.awaiting,
              style: caption,
            ),
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text(SettingsZh.cancel),
      ),
      FilledButton(onPressed: _open, child: const Text(SettingsZh.openLogin)),
    ],
  );
}
