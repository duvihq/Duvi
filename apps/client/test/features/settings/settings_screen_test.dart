import 'dart:io';
import 'dart:ui' as ui;

import 'package:duvi_client/app.dart';
import 'package:duvi_client/features/settings/l10n/settings_zh.dart';
import 'package:duvi_client/features/settings/settings_models.dart';
import 'package:duvi_client/features/settings/settings_screen.dart';
import 'package:duvi_client/features/settings/settings_widgets.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _screens = String.fromEnvironment('DUVI_SETTINGS_SCREENSHOTS');
final _captureKey = GlobalKey();
final _date = DateTime(2026, 10, 16, 11, 30);
const _inviteCode = 'DXIx1BHp7Wz8HPZZ52KHtLhe-4rmtkZBFyRbeNnXuVE';

void main() {
  testWidgets(
    'account and privacy is reachable from the existing settings menu',
    (tester) async {
      await tester.pumpWidget(const ProviderScope(child: DuviApp()));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(Zh.settings));
      await tester.pumpAndSettle();
      final privacy = find.widgetWithText(TextButton, SettingsZh.privacy);
      await tester.ensureVisible(privacy);
      await tester.pumpAndSettle();
      await tester.tap(privacy);
      await tester.pumpAndSettle();
      expect(find.byType(SettingsScreen), findsOneWidget);
      expect(find.text(SettingsZh.unconfigured), findsOneWidget);
    },
  );

  testWidgets('student manages identity, invitations, consent and deletion', (
    tester,
  ) async {
    final account = _FixtureAccount({AccountRole.student});
    await _render(tester, account);
    await _capture(tester, '01-sign-in');
    await _signIn(tester);
    expect(find.text(SettingsZh.signInFailed), findsNothing);
    await _capture(tester, '02-settings');

    await _open(tester, SettingsSection.account);
    await _capture(tester, '03-student-profile');
    await tester.enterText(find.byType(TextFormField), 'Mina');
    await tester.tap(find.text(SettingsZh.save));
    await tester.pumpAndSettle();
    expect(account.displayName, 'Mina');
    expect(find.text(SettingsZh.requestFailed), findsNothing);

    await _back(tester);
    await _open(tester, SettingsSection.guardian);
    await tester.tap(find.text(SettingsZh.createInvite));
    await tester.pumpAndSettle();
    expect(find.text(_inviteCode), findsOneWidget);
    expect(find.text(SettingsZh.requestFailed), findsNothing);
    await _capture(tester, '04-guardian-invite');
    await tester.tap(find.text(SettingsZh.cancelInvite));
    await tester.pumpAndSettle();
    expect(find.text(_inviteCode), findsNothing);
    expect(account.invite, isNull);

    await _back(tester);
    await _open(tester, SettingsSection.consent);
    await _capture(tester, '05-consent');
    await tester.tap(find.text(SettingsZh.grant));
    await tester.pumpAndSettle();
    expect(account.consent.single.version, '1');
    expect(account.consent.single.decision, ConsentDecision.granted);
    await tester.tap(find.text(SettingsZh.withdraw));
    await tester.pumpAndSettle();
    expect(account.consent.last.decision, ConsentDecision.withdrawn);

    await _back(tester);
    await _open(tester, SettingsSection.retention);
    expect(find.text(SettingsZh.expiryLabel), findsOneWidget);
    await _capture(tester, '06-retention');

    await _back(tester);
    await _open(tester, SettingsSection.export);
    expect(find.text(SettingsZh.download), findsOneWidget);
    await _capture(tester, '07-export');

    await _back(tester);
    await _open(tester, SettingsSection.deletion);
    await tester.tap(find.text(SettingsZh.delete));
    await tester.pumpAndSettle();
    expect(account.removed, isFalse);
    await _capture(tester, '08-delete-confirmation');
    await tester.tap(find.text(SettingsZh.cancel));
    await tester.pumpAndSettle();
    expect(account.removed, isFalse);
    await tester.tap(find.text(SettingsZh.delete));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, SettingsZh.delete).last);
    await tester.pumpAndSettle();
    expect(account.removed, isTrue);
    expect(find.text(SettingsZh.profileRequired), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'guardian only sees linked students and their own consent actions',
    (tester) async {
      final account = _FixtureAccount({AccountRole.guardian});
      await _render(tester, account);
      await _signIn(tester);
      expect(find.byType(SettingsMenuTile), findsNWidgets(3));

      await _open(tester, SettingsSection.guardian);
      await tester.enterText(find.byType(TextFormField), _inviteCode);
      await tester.tap(find.text(SettingsZh.acceptInvite));
      await tester.pumpAndSettle();
      expect(account.linked, isTrue);
      expect(find.text('林同学'), findsOneWidget);
      await _capture(tester, '09-guardian-linked-student');
      await _back(tester);
      await _open(tester, SettingsSection.consent);
      await tester.tap(find.text(SettingsZh.grant));
      await tester.pumpAndSettle();
      expect(account.consent.single.role, AccountRole.guardian);
      expect(find.text(SettingsZh.withdraw), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _render(WidgetTester tester, IdentityAccount account) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(560, 980);
  addTearDown(tester.view.reset);
  if (_screens.isNotEmpty) {
    await tester.runAsync(() async {
      for (final (family, assets) in [
        ('Duvi Sans', ['assets/fonts/Regular.otf', 'assets/fonts/Bold.otf']),
        ('Duvi Settings', ['assets/fonts/Settings.otf']),
        ('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']),
      ]) {
        final loader = FontLoader(family);
        for (final asset in assets) {
          loader.addFont(rootBundle.load(asset));
        }
        await loader.load();
      }
    });
  }
  await tester.pumpWidget(
    RepaintBoundary(
      key: _captureKey,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: studioTheme(),
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        supportedLocales: const [Locale('zh', 'CN')],
        home: SettingsScreen(
          signIn: _FixtureSignIn(),
          accountFor: (_) => account,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _capture(WidgetTester tester, String name) async {
  if (_screens.isEmpty) return;
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpAndSettle();
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_captureKey),
  );
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$_screens/$name.png').writeAsBytes(png!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

Future<void> _signIn(WidgetTester tester) async {
  await tester.tap(find.text(SettingsZh.signIn));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
  expect(find.text(SettingsZh.signInCode), findsOneWidget);
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

Future<void> _open(WidgetTester tester, SettingsSection section) async {
  final tile = find.widgetWithText(SettingsMenuTile, section.label);
  await tester.ensureVisible(tile);
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

Future<void> _back(WidgetTester tester) async {
  await tester.tap(find.byTooltip(SettingsZh.back));
  await tester.pumpAndSettle();
}

class _FixtureSignIn implements SettingsSignIn {
  @override
  Future<DeviceSignIn> start() async => DeviceSignIn(
    deviceCode: 'device',
    userCode: 'ABCD-EFGH',
    verificationUri: Uri.https('auth.example.org'),
    expiresAt: _date.add(const Duration(minutes: 5)),
    interval: const Duration(seconds: 1),
  );

  @override
  Future<String?> finish(DeviceSignIn signIn, bool Function() active) async {
    await Future<void>.delayed(const Duration(seconds: 1));
    return active() ? 'test-access-token' : null;
  }
}

class _FixtureAccount implements IdentityAccount {
  _FixtureAccount(this.roles);

  final Set<AccountRole> roles;
  String displayName = '林同学';
  bool linked = false;
  bool removed = false;
  GuardianInvite? invite;
  final List<ConsentEntry> consent = [];

  @override
  Future<IdentityPolicy> policy() async => IdentityPolicy(
    roles: roles,
    guardianConsentAge: 14,
    consentVersion: '1',
    inviteMinutes: 30,
    retentionDays: 365,
  );

  @override
  Future<StudentProfile?> profile() async => removed ? null : _profile();

  StudentProfile _profile() => StudentProfile(
    displayName: displayName,
    birthdate: DateTime(2010, 5, 21),
    expiresAt: _date.add(const Duration(days: 365)),
    guardians: const [],
    invitationExpiresAt: invite?.expiresAt,
    consentRole: AccountRole.student,
    consentCurrent:
        consent.isNotEmpty && consent.last.decision == ConsentDecision.granted,
    consent: List.of(consent),
  );

  @override
  Future<StudentProfile> saveProfile(String displayName) async {
    this.displayName = displayName;
    return _profile();
  }

  @override
  Future<GuardianInvite> createInvite() async => invite = GuardianInvite(
    _inviteCode,
    _date.add(const Duration(minutes: 30)),
  );

  @override
  Future<void> cancelInvite() async {
    invite = null;
  }

  @override
  Future<void> revokeGuardian(String bindingId) async {}

  @override
  Future<void> acceptInvite(String code) async {
    linked = true;
  }

  @override
  Future<List<LinkedStudent>> linkedStudents() async => [
    if (linked)
      LinkedStudent(GuardianLink('link', _date), '林同学', true, List.of(consent)),
  ];

  @override
  Future<void> revokeStudent(String bindingId) async {
    linked = false;
  }

  @override
  Future<void> studentConsent(String version, ConsentDecision decision) async {
    consent.add(ConsentEntry(version, AccountRole.student, decision, _date));
  }

  @override
  Future<void> guardianConsent(
    String bindingId,
    String version,
    ConsentDecision decision,
  ) async {
    consent.add(ConsentEntry(version, AccountRole.guardian, decision, _date));
  }

  @override
  Future<Uint8List> exportIdentity() async => Uint8List.fromList([123, 125]);

  @override
  Future<void> deleteIdentity() async {
    removed = true;
  }
}
