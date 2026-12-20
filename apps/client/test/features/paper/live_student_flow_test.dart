import 'package:duvi_client/app.dart';
import 'package:duvi_client/features/paper/live_diagnosis_models.dart';
import 'package:duvi_client/features/paper/live_paper_controller.dart';
import 'package:duvi_client/features/paper/live_paper_models.dart';
import 'package:duvi_client/features/settings/auth_session.dart';
import 'package:duvi_client/features/settings/settings_models.dart';
import 'package:duvi_client/l10n/desk_zh.dart';
import 'package:duvi_client/l10n/live_paper_zh.dart';
import 'package:duvi_client/l10n/paper_zh.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'live_paper_fakes.dart';

void main() {
  testWidgets(
    'live student path runs private sign-in, consent, 2 pages, review gate, confirmation, and real quoted diagnosis',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1000);
      addTearDown(tester.view.reset);

      final signIn = FakeDeviceSignIn();
      final account = FakeIdentityAccount(consentCurrent: false);
      final picker = FakePhotoPicker([
        [
          LocalPage(
            bytes: validPngBytes,
            contentType: 'image/png',
            origin: CaptureOrigin.camera,
            capturedAt: testNow,
            device: 'ios',
          ),
        ],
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
      final paperPort = FakePaperCapturePort(includeFlaggedCandidate: true);
      final diagPort = FakeAttemptDiagnosisPort();

      final container = ProviderContainer(
        overrides: [
          runtimeEndpointsProvider.overrideWithValue(testEndpoints),
          settingsSignInProvider.overrideWithValue(signIn),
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

      await tester.pumpWidget(
        UncontrolledProviderScope(container: container, child: const DuviApp()),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text(Zh.navCapture).first);
      await tester.pumpAndSettle();

      // Starts signed out; no paper API calls yet.
      expect(find.text(LivePaperZh.signInAction), findsOneWidget);
      expect(paperPort.createCalls, 0);

      // Sign in via Keycloak device flow; token stays strictly in memory.
      await tester.tap(find.text(LivePaperZh.signInAction));
      await tester.pumpAndSettle();
      expect(signIn.startCalls, 1);
      expect(container.read(authSessionProvider).accessToken, 'mem-token-1');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);

      // Consent required before uploading pages.
      expect(find.text(LivePaperZh.grantConsentAction), findsOneWidget);
      await tester.tap(find.text(LivePaperZh.grantConsentAction));
      await tester.pumpAndSettle();
      expect(account.grantCalls, 1);

      // Add page 1 (camera) and page 2 (gallery), then upload & recognize.
      expect(find.text(LivePaperZh.uploadAndRecognize), findsOneWidget);
      final albumButton = find.text(PaperZh.album).first;
      await tester.ensureVisible(albumButton);
      await tester.tap(albumButton);
      await tester.pumpAndSettle();
      await tester.tap(albumButton);
      await tester.pumpAndSettle();
      expect(find.text(LivePaperZh.pageSummary(2)), findsOneWidget);

      final uploadButton = find.text(LivePaperZh.uploadAndRecognize);
      await tester.ensureVisible(uploadButton);
      await tester.tap(uploadButton);
      await tester.pumpAndSettle();

      expect(paperPort.createCalls, 1);
      expect(paperPort.uploadedPageNumbers, [1, 2]);
      expect(paperPort.recognizeCalls, 1);

      // Review stage shows trace ID and blocks confirmation until flagged item is reviewed.
      expect(
        find.text(LivePaperZh.traceIdLabel('trace-live-99')),
        findsOneWidget,
      );
      expect(find.text(LivePaperZh.needsReviewBadge), findsOneWidget);

      final confirmButton = find.widgetWithText(
        FilledButton,
        LivePaperZh.confirmAndDiagnose,
      );
      await tester.ensureVisible(confirmButton);
      await tester.pumpAndSettle();
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();
      expect(paperPort.confirmCalls, 0);
      expect(find.text(LivePaperZh.confirmBlockedReview), findsOneWidget);

      // Explicitly check review confirmation for flagged candidate, then confirm.
      final reviewCheckbox = find.text(LivePaperZh.confirmCandidateCheckbox);
      await tester.ensureVisible(reviewCheckbox);
      await tester.pumpAndSettle();
      await tester.tap(reviewCheckbox);
      await tester.pumpAndSettle();

      await tester.ensureVisible(confirmButton);
      await tester.pumpAndSettle();
      await tester.tap(confirmButton);
      await tester.pumpAndSettle();

      expect(paperPort.confirmCalls, 1);
      expect(paperPort.lastReviewedIds, {'cand-1'});
      expect(diagPort.calls, 1);

      // Real quoted diagnosis rendered on Results screen.
      expect(find.text(LivePaperZh.liveResultBadge), findsOneWidget);
      expect(find.text(LivePaperZh.quotedEvidenceTitle), findsOneWidget);
      expect(find.textContaining('取 BC 中点 D，连接 AD，BD:DC=1:1'), findsWidgets);
      expect(
        find.text(LivePaperZh.causeLabel(DiagnosisErrorCause.modelNotAcquired)),
        findsOneWidget,
      );
      expect(
        find.textContaining(
          LivePaperZh.depthLabel(ExplanationDepth.modelApplication),
        ),
        findsOneWidget,
      );

      // Clean up back to Learning Plan root tab so GoRouter stays reset.
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('minor student requiring guardian consent cannot upload pages', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 900);
    addTearDown(tester.view.reset);

    final account = FakeIdentityAccount(
      consentRole: AccountRole.guardian,
      consentCurrent: false,
    );
    final paperPort = FakePaperCapturePort();
    final container = ProviderContainer(
      overrides: [
        runtimeEndpointsProvider.overrideWithValue(testEndpoints),
        settingsSignInProvider.overrideWithValue(FakeDeviceSignIn()),
        identityAccountFactoryProvider.overrideWithValue((_) => account),
        paperCapturePortFactoryProvider.overrideWithValue((_) => paperPort),
      ],
    );
    addTearDown(container.dispose);
    container.read(authSessionProvider.notifier).signIn('minor-token');

    await tester.pumpWidget(
      UncontrolledProviderScope(container: container, child: const DuviApp()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(Zh.navCapture).first);
    await tester.pumpAndSettle();

    expect(find.text(LivePaperZh.guardianConsentNeeded), findsOneWidget);
    expect(find.text(LivePaperZh.grantConsentAction), findsNothing);
    expect(find.text(LivePaperZh.uploadAndRecognize), findsNothing);
    expect(paperPort.createCalls, 0);

    await tester.tap(find.text(Zh.navPlan).first);
    await tester.pumpAndSettle();
  });

  testWidgets(
    'degraded diagnosis surfaces safe fallback without fabricated causes and allows retry',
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
      final paperPort = FakePaperCapturePort(includeFlaggedCandidate: false);
      final diagPort = FakeAttemptDiagnosisPort(
        responses: [
          const AttemptDiagnosis(
            traceId: 'trc_degraded',
            available: false,
            causes: [],
            depth: ExplanationDepth.conceptRepair,
            depthReason: 'Prerequisites below concept-repair threshold.',
          ),
          const AttemptDiagnosis(
            traceId: 'trc_test',
            available: true,
            causes: [
              DiagnosisCause(
                cause: DiagnosisErrorCause.modelNotAcquired,
                confidence: 0.88,
                evidence: '取 BC 中点 D，连接 AD，BD:DC=1:1',
                nodeIds: ['math.geometry.angle_bisector'],
              ),
            ],
            depth: ExplanationDepth.modelApplication,
            depthReason: 'Apply angle bisector model.',
          ),
        ],
      );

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
      container.read(authSessionProvider.notifier).signIn('tok-2');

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
      await tester.tap(find.text(LivePaperZh.confirmAndDiagnose));
      await tester.pumpAndSettle();

      expect(
        find.text(LivePaperZh.diagnosisTrace('trc_degraded')),
        findsOneWidget,
      );
      // Safe degraded fallback shown — no invented error cause.
      expect(find.text(LivePaperZh.diagnosisUnavailableTitle), findsOneWidget);
      expect(find.text(LivePaperZh.diagnosisUnavailableBody), findsOneWidget);
      expect(
        find.text(LivePaperZh.causeLabel(DiagnosisErrorCause.modelNotAcquired)),
        findsNothing,
      );

      // Retrying single candidate fetches real quoted diagnosis.
      final retryBtn = find.text(LivePaperZh.retryCandidateDiagnosis);
      await tester.ensureVisible(retryBtn);
      await tester.tap(retryBtn);
      await tester.pumpAndSettle();

      expect(diagPort.calls, 2);
      expect(
        find.text(LivePaperZh.diagnosisTrace('trc_degraded')),
        findsNothing,
      );
      expect(find.text(LivePaperZh.diagnosisTrace('trc_test')), findsOneWidget);
      expect(find.text(LivePaperZh.diagnosisUnavailableTitle), findsNothing);
      expect(
        find.text(LivePaperZh.causeLabel(DiagnosisErrorCause.modelNotAcquired)),
        findsOneWidget,
      );

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'editing text cannot attest a damaged figure and a 409 reopens review',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1200, 1000);
      addTearDown(tester.view.reset);

      final account = FakeIdentityAccount(consentCurrent: true);
      final picker = FakePhotoPicker([
        [
          LocalPage(
            bytes: validPngBytes,
            contentType: 'image/png',
            origin: CaptureOrigin.camera,
            capturedAt: testNow,
            device: 'ios',
          ),
        ],
      ]);
      final paperPort = FakePaperCapturePort(includeFlaggedCandidate: true);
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
      container.read(authSessionProvider.notifier).signIn('tok-edit');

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

      // Original recognized formula is shown before edits.
      expect(find.text(LivePaperZh.originalFormula), findsOneWidget);
      final stepField = find
          .widgetWithText(TextField, LivePaperZh.handwritingLabel)
          .first;
      await tester.ensureVisible(stepField);
      await tester.pumpAndSettle();
      await tester.enterText(stepField, '取 BC 中点 D，连接 AD，所以 BD:DC=1:1');
      await tester.pumpAndSettle();

      final saveBtn = find
          .widgetWithText(FilledButton, LivePaperZh.saveCandidate)
          .first;
      await tester.ensureVisible(saveBtn);
      await tester.pumpAndSettle();
      await tester.tap(saveBtn);
      await tester.pumpAndSettle();
      expect(paperPort.editCalls, 1);

      expect(find.text(LivePaperZh.needsReviewBadge), findsOneWidget);
      paperPort.rejectFirstConfirmation = true;
      final confirmBtn = find.widgetWithText(
        FilledButton,
        LivePaperZh.confirmAndDiagnose,
      );
      Future<void> tapVisible(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tapVisible(confirmBtn);
      expect(paperPort.confirmCalls, 0);
      final checkbox = find.text(LivePaperZh.confirmCandidateCheckbox);
      await tapVisible(checkbox);
      await tapVisible(confirmBtn);
      expect(paperPort.confirmCalls, 1);
      expect(find.text(LivePaperZh.needsReviewBadge), findsOneWidget);
      expect(find.text(LivePaperZh.confirmBlockedReview), findsOneWidget);
      expect(diagPort.calls, 0);
      await tapVisible(confirmBtn);
      expect(paperPort.confirmCalls, 1);
      await tapVisible(checkbox);
      await tapVisible(confirmBtn);
      expect(paperPort.confirmCalls, 2);
      expect(paperPort.lastReviewedIds, {'cand-1'});
      expect(diagPort.calls, 1);
      expect(find.text(LivePaperZh.liveResultBadge), findsOneWidget);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    },
  );
}
