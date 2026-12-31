import 'dart:convert';
import 'dart:typed_data';

import 'package:duvi_client/features/byok/byok_client.dart';
import 'package:duvi_client/features/byok/byok_controller.dart';
import 'package:duvi_client/features/byok/byok_models.dart';
import 'package:duvi_client/features/byok/byok_screen.dart';
import 'package:duvi_client/features/byok/byok_store.dart';
import 'package:duvi_client/features/byok/l10n/byok_zh.dart';
import 'package:duvi_client/ui/studio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('parses WorkBuddy models.json array and rejects insecure URLs', () {
    const raw = '''
    [
      {
        "id": "gpt-4o",
        "name": "My WorkBuddy GPT-4o",
        "vendor": "Custom",
        "url": "https://gateway.example.com/v1/chat/completions",
        "apiKey": "sk-test-1234567890",
        "supportsToolCall": true,
        "supportsImages": true,
        "supportsReasoning": true
      },
      {
        "id": "bad-model",
        "url": "http://insecure.example.com/v1/chat/completions",
        "apiKey": "sk-bad"
      },
      {
        "id": "qwen2.5vl:7b",
        "name": "Local Ollama",
        "url": "http://127.0.0.1:11434/v1/chat/completions",
        "apiKey": ""
      }
    ]
    ''';
    final parsed = parseWorkBuddyModelsJson(raw);
    expect(parsed.length, 2);
    expect(parsed.first.name, 'My WorkBuddy GPT-4o');
    expect(parsed.first.preset, ByokPreset.workbuddy);
    expect(parsed.first.supportsImages, isTrue);
    expect(parsed.first.maskedKey, 'sk-t••••7890');
    expect(parsed.last.isLocalEndpoint, isTrue);
    expect(parsed.last.hasValidCredentials, isTrue);
  });

  test('resolves OpenAI-compatible and Anthropic endpoints accurately', () {
    expect(
      resolveCompletionUri(
        'https://api.openai.com/v1',
        ByokProtocol.openAiCompatible,
      ).toString(),
      'https://api.openai.com/v1/chat/completions',
    );
    expect(
      resolveCompletionUri(
        'https://gateway.example.com/v1/chat/completions',
        ByokProtocol.openAiCompatible,
      ).toString(),
      'https://gateway.example.com/v1/chat/completions',
    );
    expect(
      resolveCompletionUri(
        'https://api.anthropic.com',
        ByokProtocol.anthropic,
      ).toString(),
      'https://api.anthropic.com/v1/messages',
    );
    expect(validateByokEndpoint('http://example.com/v1'), isNull);
    expect(validateByokEndpoint('https://user:pass@api.example.com'), isNull);
    expect(validateByokEndpoint('http://localhost:11434/v1'), isNotNull);
  });

  test('HttpByokAiGateway sends WorkBuddy vision JSON and parses report', () async {
    late Map<String, Object?> capturedBody;
    late Map<String, String> capturedHeaders;
    final mockClient = MockClient((request) async {
      capturedHeaders = request.headers;
      capturedBody = jsonDecode(request.body) as Map<String, Object?>;
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'model': 'gpt-4o',
            'choices': [
              {
                'message': {
                  'content': jsonEncode({
                    'summary': '已识图定位 1 道错题',
                    'weak_nodes': ['内角平分线定理'],
                    'plan_advice': '先看角平分线视频再做 3 题巩固',
                    'findings': [
                      {
                        'question_number': '第 1 题',
                        'prompt': '在三角形 ABC 中 AD 平分角 BAC',
                        'student_step': '取 BC 中点 D',
                        'is_wrong': true,
                        'root_cause': '误把中线当角平分线',
                        'correct_approach': '应用 BD:DC = AB:AC',
                        'knowledge_node': '内角平分线定理',
                      },
                    ],
                  }),
                },
              },
            ],
          }),
        ),
        200,
      );
    });
    final gateway = HttpByokAiGateway(mockClient);
    const profile = ByokProfile(
      id: 'wb-1',
      name: 'WorkBuddy Vision',
      preset: ByokPreset.workbuddy,
      protocol: ByokProtocol.openAiCompatible,
      endpointUrl: 'https://wb.example.com/v1/chat/completions',
      apiKey: 'sk-wb-secret-9999',
      model: 'gpt-4o',
      supportsImages: true,
    );

    final analysis = await gateway.analyzePaperImages(
      profile: profile,
      request: PaperVisionRequest(
        sourceLabel: '考试',
        images: [
          PaperVisionImage(
            mediaType: 'image/png',
            bytes: Uint8List.fromList([137, 80, 78, 71, 1, 2]),
          ),
        ],
      ),
    );

    expect(capturedHeaders['Authorization'], 'Bearer sk-wb-secret-9999');
    final messages = capturedBody['messages']! as List<Object?>;
    final userMsg = messages.last! as Map<String, Object?>;
    expect(userMsg['content'], isList);
    expect(analysis.summary, '已识图定位 1 道错题');
    expect(analysis.findings.single.isWrong, isTrue);
    expect(analysis.findings.single.knowledgeNode, '内角平分线定理');
  });

  test('HttpByokAiGateway supports native Anthropic Messages protocol', () async {
    late Map<String, String> headers;
    final mockClient = MockClient((request) async {
      headers = request.headers;
      return http.Response.bytes(
        utf8.encode(
          jsonEncode({
            'model': 'claude-sonnet-4-20250514',
            'content': [
              {'type': 'text', 'text': '{"ok": true}'},
            ],
          }),
        ),
        200,
      );
    });
    final gateway = HttpByokAiGateway(mockClient);
    const profile = ByokProfile(
      id: 'claude-1',
      name: 'Claude',
      preset: ByokPreset.anthropic,
      protocol: ByokProtocol.anthropic,
      endpointUrl: 'https://api.anthropic.com/v1/messages',
      apiKey: 'sk-ant-1234',
      model: 'claude-sonnet-4-20250514',
    );

    final probe = await gateway.testConnection(profile);
    expect(headers['x-api-key'], 'sk-ant-1234');
    expect(headers['anthropic-version'], '2023-06-01');
    expect(probe.model, 'claude-sonnet-4-20250514');
    expect(probe.latencyMs, greaterThan(0));
  });

  testWidgets('ByokScreen imports WorkBuddy JSON and tests connectivity', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1100, 900);
    addTearDown(tester.view.reset);

    final store = MemoryByokConfigStore();
    final fakeGateway = _FakeStudyAiGateway();
    final container = ProviderContainer(
      overrides: [
        byokStoreProvider.overrideWithValue(store),
        byokGatewayProvider.overrideWithValue(fakeGateway),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: studioTheme(), home: const ByokScreen()),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text(ByokZh.importWorkBuddy));
    await tester.pumpAndSettle();
    for (final field in tester.widgetList<TextField>(find.byType(TextField))) {
      expect(field.autofillHints, isNull);
    }
    await tester.enterText(
      find.byType(TextField),
      '{"id":"qwen-vl-max","name":"WorkBuddy 通义视觉","url":"https://dashscope.aliyuncs.com/compatible-mode/v1/chat/completions","apiKey":"sk-abc123456789","supportsImages":true}',
    );
    await tester.tap(find.text(ByokZh.importAction));
    await tester.pumpAndSettle();

    expect(find.text('WorkBuddy 通义视觉'), findsWidgets);
    expect(container.read(byokProvider).config.hasVisionConfigured, isTrue);

    await tester.tap(find.text(ByokZh.testConnection));
    await tester.pumpAndSettle();
    expect(
      find.text(ByokZh.connectedSummary(42, 'qwen-vl-max')),
      findsOneWidget,
    );
  });
}

class _FakeStudyAiGateway implements StudyAiGateway {
  @override
  Future<ByokProbeResult> testConnection(ByokProfile profile) async =>
      ByokProbeResult(latencyMs: 42, model: profile.model);

  @override
  Future<AiPlanSuggestion> generatePlanAdjustment({
    required ByokProfile profile,
    required PlanAiRequest request,
  }) async => const AiPlanSuggestion(
    summary: '已调优',
    studyMethodTip: '费曼复述',
    paceNote: '提速 1 个月',
  );

  @override
  Future<AiVideoAdaptation> adaptVideoLesson({
    required ByokProfile profile,
    required VideoAdaptationRequest request,
  }) async => const AiVideoAdaptation(
    recommendedDepth: 'advanced',
    changeSummary: '已升级',
    sceneTitles: ['s1'],
    sceneNarrations: ['n1'],
    techniques: ['t1'],
  );

  @override
  Future<AiPaperAnalysis> analyzePaperImages({
    required ByokProfile profile,
    required PaperVisionRequest request,
  }) async => const AiPaperAnalysis(
    summary: 'ok',
    weakNodes: [],
    planAdvice: 'ok',
    findings: [],
  );
}
