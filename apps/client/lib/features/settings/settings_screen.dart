import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../../ui/studio.dart';
import 'l10n/settings_zh.dart';
import 'settings_details.dart';
import 'settings_http.dart';
import 'settings_models.dart';
import 'settings_sign_in.dart';
import 'settings_widgets.dart';

class SettingsRoute extends StatefulWidget {
  const SettingsRoute({super.key});

  @override
  State<SettingsRoute> createState() => _SettingsRouteState();
}

class _SettingsRouteState extends State<SettingsRoute> {
  final _http = http.Client();

  @override
  void dispose() {
    _http.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const configured = String.fromEnvironment('DUVI_API_ORIGIN');
    final api = secureEndpoint(
      configured.isEmpty && kIsWeb ? Uri.base.origin : configured,
    );
    final issuer = secureEndpoint(
      const String.fromEnvironment('DUVI_KEYCLOAK_ISSUER'),
    );
    const clientId = String.fromEnvironment('DUVI_KEYCLOAK_CLIENT_ID');
    return SettingsScreen(
      signIn: api != null && issuer != null && clientId.isNotEmpty
          ? KeycloakDeviceSignIn(_http, issuer, clientId)
          : null,
      accountFor: (token) => HttpIdentityAccount(_http, api!, token),
    );
  }
}

enum _Activity { ready, working }

typedef _SettingsData = ({
  IdentityPolicy policy,
  StudentProfile? profile,
  List<LinkedStudent> students,
});

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.signIn,
    required this.accountFor,
  });

  final SettingsSignIn? signIn;
  final IdentityAccount Function(String token) accountFor;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  IdentityAccount? _account;
  Future<_SettingsData?>? _data;
  SettingsSection? _section;
  GuardianInvite? _invite;
  _Activity _activity = _Activity.ready;

  Future<_SettingsData?> _load(IdentityAccount account) async {
    try {
      final policy = await account.policy();
      final profile = policy.roles.contains(AccountRole.student)
          ? await account.profile()
          : null;
      final students = policy.roles.contains(AccountRole.guardian)
          ? await account.linkedStudents()
          : const <LinkedStudent>[];
      return (policy: policy, profile: profile, students: students);
    } on SettingsProblem catch (problem) {
      if (mounted &&
          identical(_account, account) &&
          problem.code == 'authentication_required') {
        _endSession();
        _notice(SettingsZh.sessionEnded);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  void _endSession() => setState(() {
    _account = null;
    _data = null;
    _section = null;
    _invite = null;
  });

  void _notice(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  void _refresh() {
    if (_account case final account?) {
      final data = _load(account);
      setState(() {
        _data = data;
      });
    }
  }

  Future<void> _authenticate() async {
    final signIn = widget.signIn;
    if (signIn == null) return;
    await _perform(
      () async {
        final signInDevice = await signIn.start();
        if (!mounted) return;
        final token = await showDialog<String>(
          context: context,
          builder: (context) =>
              DeviceSignInDialog(flow: signIn, device: signInDevice),
        );
        if (token == null || !mounted) return;
        _account = widget.accountFor(token);
        _refresh();
      },
      reload: false,
      fallback: SettingsZh.signInFailed,
    );
  }

  Future<bool> _perform(
    Future<void> Function() action, {
    String? message,
    bool reload = true,
    String fallback = SettingsZh.requestFailed,
  }) async {
    if (_activity == _Activity.working) return false;
    setState(() => _activity = _Activity.working);
    try {
      await action();
      if (mounted) {
        if (reload) _refresh();
        if (message != null) _notice(message);
      }
      return true;
    } catch (error) {
      if (mounted) {
        final code = error is SettingsProblem ? error.code : null;
        if (code == 'authentication_required') _endSession();
        if (code == 'consent_version_mismatch' || code == 'profile_not_found') {
          _refresh();
        }
        _notice(switch (code) {
          'authentication_required' => SettingsZh.sessionEnded,
          'verified_birthdate_required' => SettingsZh.birthdateRequired,
          'invitation_not_found' => SettingsZh.invalidInvite,
          'binding_exists' => SettingsZh.linkExists,
          'consent_version_mismatch' => SettingsZh.consentConflict,
          _ => fallback,
        });
      }
      return false;
    } finally {
      if (mounted) setState(() => _activity = _Activity.ready);
    }
  }

  void _select(SettingsSection? section) => setState(() => _section = section);

  @override
  Widget build(BuildContext context) {
    final working = _activity == _Activity.working;
    return PopScope(
      canPop: _section == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _section != null) _select(null);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _section == null ? SettingsZh.settings : SettingsZh.privacy,
          ),
          leading: _section == null
              ? null
              : IconButton(
                  tooltip: SettingsZh.back,
                  onPressed: () => _select(null),
                  icon: const Icon(Icons.arrow_back),
                ),
          actions: [
            if (_account != null)
              IconButton(
                tooltip: SettingsZh.retry,
                onPressed: working ? null : _refresh,
                icon: const Icon(Icons.refresh),
              ),
            if (_account != null && _section == null)
              TextButton(
                onPressed: working ? null : _endSession,
                child: const Text(SettingsZh.signOut),
              ),
          ],
          bottom: working
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(3),
                  child: LinearProgressIndicator(
                    semanticsLabel: SettingsZh.saving,
                  ),
                )
              : null,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 704),
              child: FocusScope(
                canRequestFocus: !working,
                child: AbsorbPointer(
                  absorbing: working,
                  child: ListView(
                    key: ValueKey(_section),
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
                    children: [_content()],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content() {
    final account = _account;
    if (account == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _hero(),
          gap16,
          SettingsCard(
            title: SettingsZh.signedOut,
            children: [
              Text(
                widget.signIn == null
                    ? SettingsZh.unconfigured
                    : SettingsZh.signedOutDetail,
                style: body,
              ),
              if (widget.signIn != null) ...[
                gap16,
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton(
                    onPressed: _authenticate,
                    child: const Text(SettingsZh.signIn),
                  ),
                ),
              ],
            ],
          ),
        ],
      );
    }
    return FutureBuilder<_SettingsData?>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: CircularProgressIndicator(
                semanticsLabel: SettingsZh.loading,
              ),
            ),
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return SettingsCard(
            title: SettingsZh.requestFailed,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: OutlinedButton(
                  onPressed: _refresh,
                  child: const Text(SettingsZh.retry),
                ),
              ),
            ],
          );
        }
        final section = _section;
        return section == null
            ? _menu(data.policy)
            : SettingsDetails(
                section: section,
                account: account,
                policy: data.policy,
                profile: data.profile,
                students: data.students,
                invite: _invite,
                updateInvite: (value) {
                  if (mounted && identical(_account, account)) {
                    setState(() => _invite = value);
                  }
                },
                openProfile: () => _select(SettingsSection.account),
                run: _perform,
              );
      },
    );
  }

  Widget _hero() => Panel(
    color: const Color(0xffe7f6f4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Label(SettingsZh.privacy, color: Colors.white, foreground: teal),
        gap16,
        Semantics(
          header: true,
          child: const Text(SettingsZh.control, style: title),
        ),
        const Text(SettingsZh.overview, style: body),
      ],
    ),
  );

  Widget _menu(IdentityPolicy policy) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _hero(),
      gap8,
      for (final section in SettingsSection.values)
        if (policy.roles.contains(AccountRole.student) ||
            const [
              SettingsSection.guardian,
              SettingsSection.consent,
              SettingsSection.retention,
            ].contains(section)) ...[
          gap8,
          SettingsMenuTile(section, open: () => _select(section)),
        ],
    ],
  );
}
