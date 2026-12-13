import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart' show ShareParams, SharePlus;

import '../../ui/studio.dart';
import 'l10n/settings_zh.dart';
import 'settings_models.dart';
import 'settings_widgets.dart';

typedef RunSetting = Future<bool> Function(
  Future<void> Function() action, {
  String? message,
  bool reload,
});

class SettingsDetails extends StatelessWidget {
  const SettingsDetails({
    super.key,
    required this.section,
    required this.account,
    required this.policy,
    required this.profile,
    required this.students,
    required this.invite,
    required this.updateInvite,
    required this.openProfile,
    required this.run,
  });

  final SettingsSection section;
  final IdentityAccount account;
  final IdentityPolicy policy;
  final StudentProfile? profile;
  final List<LinkedStudent> students;
  final GuardianInvite? invite;
  final ValueChanged<GuardianInvite?> updateInvite;
  final VoidCallback openProfile;
  final RunSetting run;

  bool get _student => policy.roles.contains(AccountRole.student);
  bool get _guardian => policy.roles.contains(AccountRole.guardian);

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionIntro(section),
      gap16,
      ...switch (section) {
        SettingsSection.account => [_account(context)],
        SettingsSection.guardian => _guardianDetails(context),
        SettingsSection.consent => _consentDetails(context),
        SettingsSection.retention => [_retention(context)],
        SettingsSection.export => [_export(context)],
        SettingsSection.deletion => [_deletion(context)],
      },
    ],
  );

  Widget _requireProfile() => SettingsCard(
    children: [
      const Text(SettingsZh.profileRequired, style: body),
      gap16,
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilledButton(
          onPressed: openProfile,
          child: const Text(SettingsZh.account),
        ),
      ),
    ],
  );

  Widget _account(BuildContext context) => SettingsCard(
    title: SettingsZh.account,
    children: [
      if (profile case final existing?) ...[
        Text(
          '${SettingsZh.birthdate} · ${formatDate(context, existing.birthdate)}',
          style: strong,
        ),
        gap8,
      ],
      const Text(SettingsZh.verifiedDate, style: caption),
      gap16,
      SettingsField(
        initial: profile?.displayName ?? '',
        label: SettingsZh.displayName,
        hint: SettingsZh.displayNameHint,
        button: SettingsZh.save,
        submit: (value) => run(() async {
          await account.saveProfile(value);
        }, message: SettingsZh.saved),
      ),
    ],
  );

  List<Widget> _guardianDetails(BuildContext context) {
    final student = profile;
    return [
      if (_student)
        if (student != null)
          _inviteGuardian(context, student)
        else
          _requireProfile(),
      if (_student && _guardian) gap16,
      if (_guardian)
        SettingsCard(
          title: SettingsZh.linkedStudents,
          children: [
            if (students.isEmpty)
              const Text(SettingsZh.noStudents, style: caption),
            for (final linked in students)
              _linkRow(
                context,
                linked.displayName,
                linked.link.boundAt,
                () => account.revokeStudent(linked.link.id),
              ),
            gap16,
            SettingsField(
              label: SettingsZh.inviteLabel,
              hint: SettingsZh.enterInvite,
              button: SettingsZh.acceptInvite,
              invitation: true,
              submit: (code) => run(() => account.acceptInvite(code)),
            ),
          ],
        ),
    ];
  }

  Widget _inviteGuardian(BuildContext context, StudentProfile student) {
    final pending = student.invitationExpiresAt;
    final live = invite;
    return SettingsCard(
      title: SettingsZh.linkedGuardians,
      children: [
        if (student.guardians.isEmpty)
          const Text(SettingsZh.noGuardians, style: caption),
        for (final link in student.guardians)
          _linkRow(
            context,
            SettingsZh.guardianName,
            link.boundAt,
            () => account.revokeGuardian(link.id),
          ),
        gap16,
        const Text(SettingsZh.guardianIntro, style: body),
        Text(SettingsZh.inviteDuration(policy.inviteMinutes), style: caption),
        if (pending != null) ...[
          gap8,
          Text(
            SettingsZh.validUntil(formatTime(context, pending)),
            style: strong,
          ),
          if (live != null && live.expiresAt == pending) ...[
            SelectableText(live.code, style: body),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => run(
                  () => Clipboard.setData(ClipboardData(text: live.code)),
                  message: SettingsZh.copied,
                  reload: false,
                ),
                icon: const Icon(Icons.copy, size: 18),
                label: const Text(SettingsZh.copy),
              ),
            ),
          ] else
            const Text(SettingsZh.invitePending, style: caption),
        ],
        gap16,
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton(
              onPressed: () => run(() async {
                updateInvite(await account.createInvite());
              }),
              child: Text(
                pending == null
                    ? SettingsZh.createInvite
                    : SettingsZh.replaceInvite,
              ),
            ),
            if (pending != null)
              OutlinedButton(
                onPressed: () => run(() async {
                  await account.cancelInvite();
                  updateInvite(null);
                }),
                child: const Text(SettingsZh.cancelInvite),
              ),
          ],
        ),
      ],
    );
  }

  Widget _linkRow(
    BuildContext context,
    String name,
    DateTime boundAt,
    Future<void> Function() unlink,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Divider(),
      Text(name, style: strong),
      Text(
        SettingsZh.boundOn(formatDate(context, boundAt.toLocal())),
        style: caption,
      ),
      TextButton(
        onPressed: () async {
          final confirmed = await confirmSetting(
            context,
            title: SettingsZh.unlink,
            message: SettingsZh.unlinkDetail,
            action: SettingsZh.unlink,
          );
          if (confirmed && context.mounted) await run(unlink);
        },
        child: const Text(SettingsZh.unlink),
      ),
    ],
  );

  List<Widget> _consentDetails(BuildContext context) => [
    SettingsCard(
      title: SettingsZh.consentVersion(policy.consentVersion),
      children: [
        const Text(SettingsZh.consentScope, style: body),
        gap8,
        Text(SettingsZh.ageRule(policy.guardianConsentAge), style: caption),
      ],
    ),
    if (_student) ...[
      gap16,
      if (profile case final student?)
        SettingsCard(
          title: student.consentRole == AccountRole.guardian
              ? SettingsZh.guardianRequired
              : SettingsZh.studentRequired,
          children: [
            _consentStatus(student.consentCurrent),
            if (student.consentRole == AccountRole.student)
              _consentActions(
                student.consentCurrent,
                (decision) =>
                    account.studentConsent(policy.consentVersion, decision),
              ),
            ConsentHistory(student.consent),
          ],
        )
      else
        _requireProfile(),
    ],
    if (_guardian && students.isEmpty) ...[
      gap16,
      const SettingsCard(children: [Text(SettingsZh.noStudents, style: body)]),
    ],
    for (final student in students) ...[
      gap16,
      SettingsCard(
        title: student.displayName,
        children: [
          if (student.consentRequired) ...[
            _consentStatus(_hasGuardianConsent(student)),
            _consentActions(
              _hasGuardianConsent(student),
              (decision) => account.guardianConsent(
                student.link.id,
                policy.consentVersion,
                decision,
              ),
            ),
          ] else
            const Text(SettingsZh.studentRequired, style: caption),
          ConsentHistory(student.consent),
        ],
      ),
    ],
  ];

  bool _hasGuardianConsent(LinkedStudent student) {
    for (final entry in student.consent.reversed) {
      if (entry.version == policy.consentVersion) {
        return entry.decision == ConsentDecision.granted;
      }
    }
    return false;
  }

  Widget _consentStatus(bool granted) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Label(
      granted ? SettingsZh.granted : SettingsZh.noConsent,
      color: granted ? const Color(0xffe1f7ef) : paper,
      foreground: granted ? teal : muted,
    ),
  );

  Widget _consentActions(
    bool granted,
    Future<void> Function(ConsentDecision) save,
  ) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: granted
          ? OutlinedButton(
              onPressed: () => run(() => save(ConsentDecision.withdrawn)),
              child: const Text(SettingsZh.withdraw),
            )
          : FilledButton(
              onPressed: () => run(() => save(ConsentDecision.granted)),
              child: const Text(SettingsZh.grant),
            ),
    ),
  );

  Widget _retention(BuildContext context) => SettingsCard(
    title: SettingsZh.retentionDuration(policy.retentionDays),
    children: [
      const Text(SettingsZh.retentionScope, style: body),
      if (profile case final student?) ...[
        gap16,
        const Text(SettingsZh.expiryLabel, style: strong),
        Text(formatTime(context, student.expiresAt), style: caption),
      ],
    ],
  );

  Widget _export(BuildContext context) => profile == null
      ? _requireProfile()
      : SettingsCard(
          children: [
            const Text(SettingsZh.exportDetail, style: body),
            const Text(SettingsZh.dataScope, style: caption),
            gap16,
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Builder(
                builder: (buttonContext) => FilledButton.icon(
                  onPressed: () => run(() async {
                    final render = buttonContext.findRenderObject();
                    final origin = render is RenderBox
                        ? render.localToGlobal(Offset.zero) & render.size
                        : null;
                    final data = await account.exportIdentity();
                    const name = 'duvi-student-identity.json';
                    final file = XFile.fromData(
                      data,
                      mimeType: 'application/json',
                      name: name,
                    );
                    if (!kIsWeb &&
                        const {
                          TargetPlatform.linux,
                          TargetPlatform.macOS,
                          TargetPlatform.windows,
                        }.contains(defaultTargetPlatform)) {
                      final destination = await getSaveLocation(
                        suggestedName: name,
                      );
                      if (destination != null) {
                        await file.saveTo(destination.path);
                      }
                      return;
                    }
                    await SharePlus.instance.share(
                      ShareParams(
                        files: [file],
                        fileNameOverrides: [name],
                        sharePositionOrigin: origin,
                      ),
                    );
                  }, reload: false),
                  icon: const Icon(Icons.download_outlined),
                  label: const Text(SettingsZh.download),
                ),
              ),
            ),
          ],
        );

  Widget _deletion(BuildContext context) => profile == null
      ? _requireProfile()
      : SettingsCard(
          children: [
            const Text(SettingsZh.deletionDetail, style: body),
            const Text(SettingsZh.dataScope, style: caption),
            gap16,
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: SettingsSection.deletion.accent,
                ),
                onPressed: () async {
                  final confirmed = await confirmSetting(
                    context,
                    title: SettingsZh.deleteConfirm,
                    message: SettingsZh.deletionDetail,
                    action: SettingsZh.delete,
                  );
                  if (confirmed && context.mounted) {
                    await run(() async {
                      await account.deleteIdentity();
                      updateInvite(null);
                    }, message: SettingsZh.deleteDone);
                  }
                },
                child: const Text(SettingsZh.delete),
              ),
            ),
          ],
        );
}
