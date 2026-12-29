import 'dart:async';
import 'dart:convert';

import 'package:duvi_client/core/learning_progress.dart';
import 'package:duvi_client/features/byok/byok_client.dart';
import 'package:duvi_client/features/byok/byok_controller.dart';
import 'package:duvi_client/features/byok/byok_models.dart';
import 'package:duvi_client/features/byok/byok_store.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/planner/l10n/planner_zh.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/planner/planner_models.dart';
import 'package:duvi_client/features/planner/planner_screen.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _profile = ByokProfile(
  id: 'fixture',
  name: 'Fixture',
  preset: ByokPreset.custom,
  protocol: ByokProtocol.openAiCompatible,
  endpointUrl: 'https://planner.example.test/v1',
  apiKey: 'fake-key-only',
  model: 'fake-tutor',
);

const _valid = {
  'summary': 'Try a short review',
  'study_method_tip': 'Recall the key step',
  'pace_note': 'Compare your work',
};

http.Response _reply(Object answer) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'model': _profile.model,
      'choices': [
        {
          'message': {'content': jsonEncode(answer)},
        },
      ],
    }),
  ),
  200,
);

Future<ProviderContainer> _app(
  Future<http.Response> Function(http.Request) reply,
) async {
  final client = MockClient(reply);
  addTearDown(client.close);
  final container = ProviderContainer(
    overrides: [
      byokStoreProvider.overrideWithValue(
        MemoryByokConfigStore(const ByokWorkspaceConfig(profiles: [_profile])),
      ),
      byokHttpClientProvider.overrideWithValue(client),
    ],
  );
  addTearDown(container.dispose);
  await container.read(byokProvider.notifier).settled;
  expect(container.read(byokProvider).config.activeProfile, same(_profile));
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'recalibrating with a configured profile stays on this device',
    () async {
      var requests = 0;
      final app = await _app((_) async {
        requests++;
        return _reply(_valid);
      });
      final plan = app.read(plannerProvider.notifier);
      await plan.recalibratePlan();
      expect(requests, 0);
      expect(app.read(plannerProvider).milestones.last.startMonth, 11);
    },
  );

  test('reject incomplete, malformed or extra provider fields', () async {
    for (final answer in <Object>[
      {'summary': 'Not enough'},
      {..._valid, 'study_method_tip': false},
      {..._valid, 'pace_note': '   '},
      {..._valid, 'summary': 'a' * 401},
      {..._valid, 'xp': 500},
      [_valid],
    ]) {
      final client = MockClient((_) async => _reply(answer));
      addTearDown(client.close);
      await expectLater(
        HttpByokAiGateway(client).generatePlanAdjustment(
          profile: _profile,
          request: const PlanAiRequest(
            trackTitle: 'Geometry',
            currentTierTitle: 'Core',
            dailyMinutes: 45,
            milestoneSummaries: ['Triangle'],
          ),
        ),
        throwsA(isA<ByokGatewayException>()),
      );
    }
  });

  PlanAiAdjusted result(ProviderContainer app) =>
      app.read(plannerProvider).aiState as PlanAiAdjusted;

  test(
    'explicit advice gets only the plan and cannot change the dates or XP',
    () async {
      final requests = <http.Request>[];
      final app = await _app((request) async {
        requests.add(request);
        return _reply(_valid);
      });
      final controller = app.read(plannerProvider.notifier);
      await controller.recalibratePlan();
      final plan = result(app);
      final original = app.read(plannerProvider);
      await controller.requestAdvice(
        plan: plan,
        confirmed: _profile,
        minutes: 45,
      );
      expect(requests, hasLength(1));
      final sent = requests.single;
      expect(sent.url.host, 'planner.example.test');
      expect(sent.body, contains('45 min'));
      expect(sent.body, contains('90%'));
      expect(sent.body, isNot(contains('fake-key-only')));
      expect(sent.body, isNot(contains('image_url')));
      expect(sent.body, isNot(contains('xp')));
      expect(result(app).advice, isA<AdviceReady>());
      expect(result(app).paceNotes, same(plan.paceNotes));
      expect(app.read(plannerProvider).milestones, same(original.milestones));
      expect(app.read(plannerProvider).rewards.xp, original.rewards.xp);
      final saved = jsonEncode(app.read(progressProvider).read('planner'));
      expect(saved, isNot(contains(_valid['summary']!)));
      expect(saved, isNot(contains('example.test')));
      expect(saved, isNot(contains('fake-key-only')));
      controller.stopAdvice();
      expect(result(app).advice, isA<AdviceIdle>());
    },
  );

  test(
    'a failed model call retains local advice and requires a new tap',
    () async {
      var calls = 0;
      final app = await _app(
        (_) async =>
            ++calls == 1 ? http.Response('fixture', 503) : _reply(_valid),
      );
      final controller = app.read(plannerProvider.notifier);
      await controller.recalibratePlan();
      final plan = result(app);
      await controller.requestAdvice(
        plan: plan,
        confirmed: _profile,
        minutes: 45,
      );
      expect(result(app).advice, isA<AdviceFailed>());
      expect(result(app).paceNotes, same(plan.paceNotes));
      expect(calls, 1);
      await controller.requestAdvice(
        plan: result(app),
        confirmed: _profile,
        minutes: 45,
      );
      expect(calls, 2);
      expect(result(app).advice, isA<AdviceReady>());
    },
  );

  for (final action in [
    'stop',
    'rating',
    'track',
    'profile',
    'budget',
    'recalculate',
  ]) {
    test(
      '$action invalidates late advice, even on a successful response',
      () async {
        final response = Completer<http.Response>();
        var calls = 0;
        final app = await _app((_) {
          calls++;
          return response.future;
        });
        final controller = app.read(plannerProvider.notifier);
        await controller.recalibratePlan();
        final displayed = result(app);
        final pending = controller.requestAdvice(
          plan: displayed,
          confirmed: _profile,
          minutes: 45,
        );
        await controller.requestAdvice(
          plan: result(app),
          confirmed: _profile,
          minutes: 45,
        );
        expect(result(app).advice, isA<AdvicePending>());
        switch (action) {
          case 'stop':
            controller.stopAdvice();
          case 'rating':
            controller.updateMilestoneMastery('poly', 25);
          case 'track':
            controller.selectTrack(StudyTrackId.highSchoolVectors);
          case 'profile':
            await app.read(byokProvider.notifier).clearAll();
          case 'budget':
            app.read(studyProvider.notifier).adjust(60);
          case 'recalculate':
            await controller.recalibratePlan();
        }
        response.complete(_reply(_valid));
        await pending;
        final state = app.read(plannerProvider).aiState;
        if (state is PlanAiAdjusted) expect(state.advice, isA<AdviceIdle>());
        await controller.requestAdvice(
          plan: displayed,
          confirmed: _profile,
          minutes: 45,
        );
        expect(calls, 1);
      },
    );
  }

  test(
    'stale destination and daily minutes cannot authorize a new request',
    () async {
      var requests = 0;
      final app = await _app((_) async {
        requests++;
        return _reply(_valid);
      });
      final plan = app.read(plannerProvider.notifier);
      await plan.recalibratePlan();
      final current = result(app);
      await plan.requestAdvice(plan: current, confirmed: _profile, minutes: 30);
      await app
          .read(byokProvider.notifier)
          .saveProfile(
            _profile.copyWith(endpointUrl: 'https://other.example.test/v1'),
          );
      await plan.requestAdvice(plan: current, confirmed: _profile, minutes: 45);
      expect(requests, 0);
      expect(result(app).advice, isA<AdviceIdle>());
    },
  );

  testWidgets(
    'plan control shows a cost notice before sending and can stop waiting',
    (tester) async {
      final response = Completer<http.Response>();
      var calls = 0;
      final app = await _app((_) {
        calls++;
        return response.future;
      });
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: app,
          child: MaterialApp(theme: studioTheme(), home: const PlannerScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(PlannerZh.recalibrate));
      await tester.pumpAndSettle();
      expect(calls, 0);
      expect(
        find.text(PlannerZh.adviceNotice('https://planner.example.test', 45)),
        findsOneWidget,
      );
      expect(find.textContaining('fake-key-only'), findsNothing);
      final send = find.text(PlannerZh.sendAdvice);
      await tester.ensureVisible(send);
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls, 1);
      expect(find.text(PlannerZh.adviceSent), findsOneWidget);
      final stop = find.text(PlannerZh.stopAdvice);
      await tester.ensureVisible(stop);
      await tester.pump();
      await tester.tap(stop);
      response.complete(_reply(_valid));
      await tester.pumpAndSettle();
      expect(find.text(_valid['summary']!), findsNothing);
      expect(find.text(PlannerZh.localAdjustedBadge), findsOneWidget);
      expect(find.text(PlannerZh.sendAdvice), findsOneWidget);
    },
  );
}
