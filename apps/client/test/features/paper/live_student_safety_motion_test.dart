import 'package:duvi_client/app.dart';
import 'package:duvi_client/features/paper/capture.dart';
import 'package:duvi_client/features/paper/l10n/instant_paper_zh.dart';
import 'package:duvi_client/features/paper/live_paper_controller.dart';
import 'package:duvi_client/features/paper/live_paper_models.dart';
import 'package:duvi_client/features/settings/auth_session.dart';
import 'package:duvi_client/features/settings/l10n/settings_zh.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/l10n/live_paper_zh.dart';
import 'package:duvi_client/l10n/paper_zh.dart';
import 'package:duvi_client/ui/motion.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'live_paper_fakes.dart';

void main() {
  testWidgets(
    'degraded recognition blocks silent confirmation and supports manual candidate fallback',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 900);
      addTearDown(tester.view.reset);

      final account = FakeIdentityAccount(consentCurrent: true);
      final picker = FakePhotoPicker([
        [
          LocalPage(
            bytes: validPngBytes,
            contentType: 'image/png',
            origin: CaptureOrigin.gallery,
            capturedAt: testNow,
            device: 'ios',
          ),
        ],
      ]);
      final paperPort = FakePaperCapturePort(degradedRecognition: true);
      final diagPort = FakeAttemptDiagnosisPort();

      final container = ProviderContainer(
        overrides: [
          runtimeEndpointsProvider.overrideWithValue(testEndpoints),
          settingsSignInProvider.overrideWithValue(FakeDeviceSignIn()),
          identityAccountFactoryProvider.overrideWithValue((_) => account),
          paperPhotoPickerProvider.overrideWithValue(picker),
          paperCapturePortFactoryProvider.overrideWithValue((_) => paperPort),
          attemptDiagnosisPortFactoryProvider.overrideWithValue(
            (_) => diagPort,
          ),
          paperClockProvider.overrideWithValue(() => testNow),
        ],
      );
      addTearDown(container.dispose);
      container.read(authSessionProvider.notifier).signIn('tok-degraded');

      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const DuviApp()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(Zh.navCapture).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text(PaperZh.album).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(LivePaperZh.uploadAndRecognize));
      await tester.pumpAndSettle();

      expect(find.text(LivePaperZh.degradedRecognitionTitle), findsOneWidget);
      await tester.tap(find.text(LivePaperZh.confirmAndDiagnose));
      await tester.pumpAndSettle();
      expect(paperPort.confirmCalls, 0);
      expect(find.text(LivePaperZh.confirmBlockedEmpty), findsOneWidget);

      // Add a manual candidate through the dialog and confirm.
      await tester.tap(find.text('+ ${LivePaperZh.addManualCandidate}'));
      await tester.pumpAndSettle();
      for (final field in tester.widgetList<TextField>(
        find.byType(TextField),
      )) {
        expect(field.autofillHints, isNull);
      }
      await tester.enterText(
        find.widgetWithText(TextField, LivePaperZh.printedTextLabel),
        '三角形 ABC 中 AD 平分角 BAC',
      );
      await tester.enterText(
        find.widgetWithText(TextField, LivePaperZh.handwritingLabel),
        '取 BC 中点 D',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(LivePaperZh.saveCandidate));
      await tester.pumpAndSettle();
      expect(paperPort.addCalls, 1);

      await tester.tap(find.text(LivePaperZh.confirmAndDiagnose));
      await tester.pumpAndSettle();
      expect(paperPort.confirmCalls, 1);
      expect(diagPort.calls, 1);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'manual private path and sample flow never call live paper or diagnosis APIs',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1000);
      addTearDown(tester.view.reset);

      final account = FakeIdentityAccount(consentCurrent: true);
      final paperPort = FakePaperCapturePort();
      final diagPort = FakeAttemptDiagnosisPort();

      final container = ProviderContainer(
        overrides: [
          runtimeEndpointsProvider.overrideWithValue(testEndpoints),
          settingsSignInProvider.overrideWithValue(FakeDeviceSignIn()),
          identityAccountFactoryProvider.overrideWithValue((_) => account),
          paperCapturePortFactoryProvider.overrideWithValue((_) => paperPort),
          attemptDiagnosisPortFactoryProvider.overrideWithValue(
            (_) => diagPort,
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(authSessionProvider.notifier).signIn('tok-private');

      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const DuviApp()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(Zh.navCapture).first);
      await tester.pumpAndSettle();

      // Optional manual and sample paths remain strictly local.
      final advanced = find.text(InstantPaperZh.advancedToolsTitle);
      await tester.scrollUntilVisible(
        advanced,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(advanced);
      await tester.pumpAndSettle();

      final manualBtn = find.text(PaperZh.manual);
      await tester.ensureVisible(manualBtn);
      await tester.pumpAndSettle();
      await tester.tap(manualBtn);
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextFormField).at(0), '已知 x + 1 = 3');
      await tester.enterText(find.byType(TextFormField).at(1), 'x = 1');
      await tester.tap(find.text(PaperZh.confirm).last);
      await tester.pumpAndSettle();

      expect(paperPort.createCalls, 0);
      expect(diagPort.calls, 0);
      expect(find.text(LivePaperZh.manualBadge), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text(Zh.navCapture).first);
      await tester.pumpAndSettle();

      // Instant sample path is also strictly local.
      final instantBtn = find.text(InstantPaperZh.sampleInstantAction);
      await tester.scrollUntilVisible(
        instantBtn,
        250,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(instantBtn);
      await tester.pumpAndSettle();
      await tester.tap(instantBtn);
      await tester.pumpAndSettle();
      expect(find.text(InstantPaperZh.sampleReportBadge), findsOneWidget);
      expect(paperPort.createCalls, 0);
      expect(diagPort.calls, 0);

      await tester.tap(find.text(Zh.navPlan).first);
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'DelayedProgressIndicator delays spinner by 150ms and honors reduced motion',
    (tester) async {
      final reduce = ValueNotifier(false);
      addTearDown(reduce.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: studioTheme(),
          home: ValueListenableBuilder<bool>(
            valueListenable: reduce,
            builder: (context, value, _) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: value),
              child: const Scaffold(
                body: DelayedProgressIndicator(statusLabel: '正在上传试卷页…'),
              ),
            ),
          ),
        ),
      );

      // Accessible status is immediate, visual spinner does not flash at 80 ms.
      expect(find.text('正在上传试卷页…'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 80));
      expect(find.byType(CircularProgressIndicator), findsNothing);

      // Slow wait (>150 ms) reveals spinner.
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Reduced motion hides animated spinner immediately while keeping status text.
      reduce.value = true;
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('正在上传试卷页…'), findsOneWidget);
    },
  );

  testWidgets(
    'MotionReveal settles immediately when reduced motion turns on mid-reveal',
    (tester) async {
      final reduce = ValueNotifier(false);
      addTearDown(reduce.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: studioTheme(),
          home: ValueListenableBuilder<bool>(
            valueListenable: reduce,
            builder: (context, value, _) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: value),
              child: const Scaffold(body: MotionReveal(child: Text('诊断结果已就绪'))),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 60));
      expect(find.byType(Opacity), findsOneWidget);

      reduce.value = true;
      await tester.pump();
      expect(find.byType(Opacity), findsNothing);
      expect(find.text('诊断结果已就绪'), findsOneWidget);
    },
  );

  testWidgets(
    'live capture screen renders cleanly at 320px width with 2x text scale',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 800);
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [
          runtimeEndpointsProvider.overrideWithValue(testEndpoints),
          settingsSignInProvider.overrideWithValue(FakeDeviceSignIn()),
          identityAccountFactoryProvider.overrideWithValue(
            (_) => FakeIdentityAccount(consentCurrent: true),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.read(authSessionProvider.notifier).signIn('tok-narrow');

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: studioTheme(),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(320, 800),
                textScaler: TextScaler.linear(2.0),
              ),
              child: Capture(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(LivePaperZh.uploadAndRecognize), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Settings sign-in shares private in-memory session with live capture',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 900);
      addTearDown(tester.view.reset);

      final account = FakeIdentityAccount(consentCurrent: true);
      final container = ProviderContainer(
        overrides: [
          runtimeEndpointsProvider.overrideWithValue(testEndpoints),
          settingsSignInProvider.overrideWithValue(FakeDeviceSignIn()),
          identityAccountFactoryProvider.overrideWithValue((_) => account),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const DuviApp()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(Zh.settings));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, SettingsZh.privacy));
      await tester.pumpAndSettle();

      await tester.tap(find.text(SettingsZh.signIn));
      await tester.pumpAndSettle();
      expect(container.read(authSessionProvider).accessToken, 'mem-token-1');

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tester.tap(find.text(Zh.navCapture).first);
      await tester.pumpAndSettle();

      // Already signed in and consented from Settings — directly ready to compose.
      expect(find.text(LivePaperZh.uploadAndRecognize), findsOneWidget);
      expect(find.text(LivePaperZh.signInAction), findsNothing);

      // Signing out clears the in-memory token immediately.
      await tester.tap(find.text(LivePaperZh.signOutAction));
      await tester.pumpAndSettle();
      expect(container.read(authSessionProvider).accessToken, isNull);
      expect(find.text(LivePaperZh.signInAction), findsOneWidget);

      await tester.tap(find.text(Zh.navPlan).first);
      await tester.pumpAndSettle();
    },
  );
}
