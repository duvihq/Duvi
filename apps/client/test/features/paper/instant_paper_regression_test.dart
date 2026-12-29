import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/byok/byok_controller.dart';
import 'package:duvi_client/features/byok/byok_models.dart';
import 'package:duvi_client/features/byok/byok_store.dart';
import 'package:duvi_client/features/desk/study_controller.dart';
import 'package:duvi_client/features/paper/instant_paper_controller.dart';
import 'package:duvi_client/features/paper/live_paper_models.dart';
import 'package:duvi_client/features/paper/live_paper_ports.dart';
import 'package:duvi_client/features/paper/live_paper_providers.dart';
import 'package:duvi_client/features/planner/planner_controller.dart';
import 'package:duvi_client/features/quiz/quiz_history_store.dart';
import 'package:duvi_client/features/settings/auth_session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';

const _profile = ByokProfile(
  id: 'vision',
  name: 'Vision',
  preset: ByokPreset.custom,
  protocol: ByokProtocol.openAiCompatible,
  endpointUrl: 'https://vision.example.org/v1',
  apiKey: 'synthetic',
  model: 'example',
  supportsImages: true,
);

const _finding = <String, Object?>{
  'question_number': '1',
  'prompt': '已知向量 a=(1,2)，求 a·a。',
  'student_step': 'a·a=3',
  'is_wrong': true,
  'root_cause': '没有分别平方。',
  'correct_approach': '1² + 2² = 5',
  'knowledge_node': '平面向量数量积',
};

http.Response _response(List<Object?> findings) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'choices': [
        {
          'message': {
            'content': jsonEncode({
              'summary': '模型概要',
              'weak_nodes': ['未证实的弱项'],
              'plan_advice': '已修改全年计划',
              'findings': findings,
            }),
          },
        },
      ],
    }),
  ),
  200,
);

Future<ProviderContainer> _prepare(Future<http.Response> response) async {
  final client = MockClient((_) => response);
  addTearDown(client.close);
  final container = ProviderContainer(
    overrides: [
      quizHistoryProvider.overrideWithValue(MemoryQuizHistoryStore()),
      byokHttpClientProvider.overrideWithValue(client),
      byokStoreProvider.overrideWithValue(
        MemoryByokConfigStore(const ByokWorkspaceConfig(profiles: [_profile])),
      ),
    ],
  );
  addTearDown(container.dispose);
  await container.read(byokProvider.notifier).settled;
  await container.read(studyProvider.notifier).settled;
  container.listen(instantPaperProvider, (_, _) {});
  final controller = container.read(instantPaperProvider.notifier);
  controller.setSource(PaperSource.homework);
  controller.addPhotos([
    (
      bytes: Uint8List.fromList([137, 80, 78, 71, 13, 10, 26, 10]),
      time: DateTime.utc(2026, 12, 20),
      device: 'test',
    ),
  ]);
  return container;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'the local example counts its items and only flags its missed topic',
    () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(instantPaperProvider.notifier).analyzeSampleInstant();
      final report =
          (container.read(instantPaperProvider) as InstantPaperAnalyzed).report;
      expect(report.findings, hasLength(2));
      expect(report.summary, contains('2 道'));
      expect(report.weakNodes, ['内角平分线定理']);
    },
  );

  test('a vector suggestion is not a teacher mark or plan evidence', () async {
    final container = await _prepare(Future.value(_response([_finding])));
    final before = container.read(plannerProvider).rewards.xp;
    await container.read(instantPaperProvider.notifier).analyzeCurrentPhotos();
    expect(container.read(studyProvider).paper, isNull);
    expect(container.read(studyProvider).repair, isFalse);
    expect(container.read(plannerProvider).rewards.xp, before);
  });

  test('reset discards only this report from the current study day', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(instantPaperProvider.notifier);
    controller.analyzeSampleInstant();
    controller.reset();
    expect(container.read(studyProvider).paper, isNull);
    expect(container.read(studyProvider).repair, isFalse);
    controller.analyzeSampleInstant();
    final newer = Paper(PaperSource.practice, [
      const Entry('a', 'b', Mark.unknown),
    ]);
    container.read(studyProvider.notifier).record(newer);
    controller.reset();
    expect(container.read(studyProvider).paper, same(newer));
  });

  test(
    'abandoned vision requests cannot re-create reports or rewards',
    () async {
      final response = Completer<http.Response>();
      final container = await _prepare(response.future);
      final before = container.read(plannerProvider).rewards.xp;
      final controller = container.read(instantPaperProvider.notifier);
      final pending = controller.analyzeCurrentPhotos();
      controller.reset();
      response.complete(_response([_finding]));
      await pending;
      expect(container.read(instantPaperProvider), isA<InstantPaperIdle>());
      expect(container.read(studyProvider).paper, isNull);
      expect(container.read(plannerProvider).rewards.xp, before);
    },
  );

  test('an invalid response leaves the original photo removable', () async {
    final container = await _prepare(Future.value(_response([])));
    final controller = container.read(instantPaperProvider.notifier);
    await controller.analyzeCurrentPhotos();
    expect(container.read(instantPaperProvider), isA<InstantPaperError>());
    controller.removePhoto(0);
    final state = container.read(instantPaperProvider) as InstantPaperIdle;
    expect(state.pages, isEmpty);
    expect(state.source, PaperSource.homework);
  });

  final malformed = <String, List<Object?>>{
    'missing decision': [Map.of(_finding)..remove('is_wrong')],
    'empty prompt': [
      {..._finding, 'prompt': ' '},
    ],
    'missing step': [Map.of(_finding)..remove('student_step')],
    'invalid node': [
      {..._finding, 'knowledge_node': 1},
    ],
    'partial list': [_finding, null],
    'duplicate item': [_finding, _finding],
  };
  for (final entry in malformed.entries) {
    test(
      'rejects a report with ${entry.key} without fabricating evidence',
      () async {
        final container = await _prepare(Future.value(_response(entry.value)));
        final before = container.read(plannerProvider).rewards.xp;
        await container
            .read(instantPaperProvider.notifier)
            .analyzeCurrentPhotos();
        expect(container.read(instantPaperProvider), isA<InstantPaperError>());
        expect(container.read(studyProvider).paper, isNull);
        expect(container.read(plannerProvider).rewards.xp, before);
      },
    );
  }

  test(
    'signing out after leaving the capture tab clears an accepted report',
    () async {
      final container = ProviderContainer(
        overrides: [
          quizHistoryProvider.overrideWithValue(MemoryQuizHistoryStore()),
        ],
      );
      addTearDown(container.dispose);
      final account = container.read(authSessionProvider.notifier);
      account.signIn('synthetic-session');
      final active = container.listen(instantPaperProvider, (_, _) {});
      container.read(instantPaperProvider.notifier).analyzeSampleInstant();
      active.close();
      await container.pump();
      expect(container.read(studyProvider).paper, isNotNull);
      account.signOut();
      expect(container.read(studyProvider).paper, isNull);
      expect(container.read(instantPaperProvider), isA<InstantPaperIdle>());
    },
  );

  test(
    'invalidating a pending request discards a stale response on rebuild',
    () async {
      final response = Completer<http.Response>();
      final container = await _prepare(response.future);
      final pending = container
          .read(instantPaperProvider.notifier)
          .analyzeCurrentPhotos();
      container.invalidate(instantPaperProvider);
      container
          .read(instantPaperProvider.notifier)
          .setSource(PaperSource.practice);
      response.complete(_response([_finding]));
      await pending;
      final current = container.read(instantPaperProvider) as InstantPaperIdle;
      expect(current.source, PaperSource.practice);
      expect(current.pages, isEmpty);
      expect(container.read(studyProvider).paper, isNull);
    },
  );

  test(
    'leaving before the photo picker returns cannot repopulate a new draft',
    () async {
      final picker = _PendingPicker();
      final container = ProviderContainer(
        overrides: [
          quizHistoryProvider.overrideWithValue(MemoryQuizHistoryStore()),
          paperPhotoPickerProvider.overrideWithValue(picker),
        ],
      );
      addTearDown(container.dispose);
      final active = container.listen(instantPaperProvider, (_, _) {});
      final pending = container
          .read(instantPaperProvider.notifier)
          .pickPhotos(ImageSource.camera);
      expect(picker.remaining, maxPaperPages);
      active.close();
      await container.pump();
      container.listen(instantPaperProvider, (_, _) {});
      container
          .read(instantPaperProvider.notifier)
          .setSource(PaperSource.practice);
      picker.response.complete([
        LocalPage(
          bytes: Uint8List.fromList([255, 216, 255, 0]),
          contentType: 'image/jpeg',
          origin: CaptureOrigin.camera,
          capturedAt: DateTime.utc(2026, 12, 20),
          device: 'test',
        ),
      ]);
      await pending;
      final current = container.read(instantPaperProvider) as InstantPaperIdle;
      expect(current.source, PaperSource.practice);
      expect(current.pages, isEmpty);
    },
  );

  test(
    'invalid image types and overfull batches leave the draft intact',
    () async {
      final container = await _prepare(Future.value(_response([_finding])));
      final controller = container.read(instantPaperProvider.notifier);
      final page = (container.read(
        instantPaperProvider,
      ) as InstantPaperIdle).pages.single;
      controller.addPhotos([
        (bytes: Uint8List(8), time: page.time, device: page.device),
      ]);
      final invalid = container.read(instantPaperProvider) as InstantPaperError;
      expect(invalid.pages, [page]);
      controller.addPhotos(List.filled(maxPaperPages, page));
      final full = container.read(instantPaperProvider) as InstantPaperError;
      expect(full.pages, [page]);
      expect(full.message, isNot(invalid.message));
    },
  );
}

final class _PendingPicker implements PaperPhotoPicker {
  final response = Completer<List<LocalPage>>();
  int? remaining;

  @override
  Future<List<LocalPage>> pick(CaptureOrigin origin, int remaining) {
    this.remaining = remaining;
    return response.future;
  }
}
