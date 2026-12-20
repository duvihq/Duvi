import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'byok_models.dart';
import 'l10n/byok_zh.dart';

const _probeTimeout = Duration(seconds: 15);
const _generationTimeout = Duration(seconds: 45);

final class ByokGatewayException implements Exception {
  const ByokGatewayException(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => 'ByokGatewayException($code): $message';
}

final class ByokProbeResult {
  const ByokProbeResult({required this.latencyMs, required this.model});
  final int latencyMs;
  final String model;
}

final class PlanAiRequest {
  const PlanAiRequest({
    required this.trackTitle,
    required this.currentTierTitle,
    required this.dailyMinutes,
    required this.milestoneSummaries,
  });
  final String trackTitle;
  final String currentTierTitle;
  final int dailyMinutes;
  final List<String> milestoneSummaries;
}

final class AiPlanSuggestion {
  const AiPlanSuggestion({
    required this.summary,
    required this.studyMethodTip,
    required this.paceNote,
  });
  final String summary;
  final String studyMethodTip;
  final String paceNote;
}

final class VideoAdaptationRequest {
  const VideoAdaptationRequest({
    required this.lessonTitle,
    required this.sourceStyle,
    required this.currentDepth,
    required this.feedbackLabel,
    required this.probeQuestion,
    required this.studentAnswer,
  });
  final String lessonTitle;
  final String sourceStyle;
  final String currentDepth;
  final String feedbackLabel;
  final String probeQuestion;
  final String studentAnswer;
}

final class AiVideoAdaptation {
  const AiVideoAdaptation({
    required this.recommendedDepth,
    required this.changeSummary,
    required this.sceneTitles,
    required this.sceneNarrations,
    required this.techniques,
  });
  final String recommendedDepth;
  final String changeSummary;
  final List<String> sceneTitles;
  final List<String> sceneNarrations;
  final List<String> techniques;
}

final class PaperVisionImage {
  const PaperVisionImage({required this.mediaType, required this.bytes});
  final String mediaType;
  final Uint8List bytes;
}

final class PaperVisionRequest {
  const PaperVisionRequest({required this.sourceLabel, required this.images});
  final String sourceLabel;
  final List<PaperVisionImage> images;
}

final class AiPaperQuestionFinding {
  const AiPaperQuestionFinding({
    required this.questionNumber,
    required this.prompt,
    required this.studentStep,
    required this.isWrong,
    required this.rootCause,
    required this.correctApproach,
    required this.knowledgeNode,
  });
  final String questionNumber;
  final String prompt;
  final String studentStep;
  final bool isWrong;
  final String rootCause;
  final String correctApproach;
  final String knowledgeNode;
}

final class AiPaperAnalysis {
  const AiPaperAnalysis({
    required this.summary,
    required this.weakNodes,
    required this.planAdvice,
    required this.findings,
  });
  final String summary;
  final List<String> weakNodes;
  final String planAdvice;
  final List<AiPaperQuestionFinding> findings;
}

abstract interface class StudyAiGateway {
  Future<ByokProbeResult> testConnection(ByokProfile profile);
  Future<AiPlanSuggestion> generatePlanAdjustment({
    required ByokProfile profile,
    required PlanAiRequest request,
  });
  Future<AiVideoAdaptation> adaptVideoLesson({
    required ByokProfile profile,
    required VideoAdaptationRequest request,
  });
  Future<AiPaperAnalysis> analyzePaperImages({
    required ByokProfile profile,
    required PaperVisionRequest request,
  });
}

final class HttpByokAiGateway implements StudyAiGateway {
  HttpByokAiGateway(this._client, {Stopwatch Function()? stopwatchFactory})
    : _stopwatchFactory = stopwatchFactory ?? Stopwatch.new;

  final http.Client _client;
  final Stopwatch Function() _stopwatchFactory;

  @override
  Future<ByokProbeResult> testConnection(ByokProfile profile) async {
    final watch = _stopwatchFactory()..start();
    final response = await _completeText(
      profile: profile,
      systemPrompt: 'Reply with compact JSON {"ok": true}.',
      userPrompt: 'ping',
      maxTokens: 32,
      timeout: _probeTimeout,
    );
    watch.stop();
    return ByokProbeResult(
      latencyMs: watch.elapsedMilliseconds.clamp(1, 60000),
      model: response.model,
    );
  }

  @override
  Future<AiPlanSuggestion> generatePlanAdjustment({
    required ByokProfile profile,
    required PlanAiRequest request,
  }) async {
    final result = await _completeText(
      profile: profile,
      systemPrompt:
          'You are an adaptive K-12 math learning planner. Return strict JSON '
          'with string keys: summary, study_method_tip, pace_note (in Simplified Chinese).',
      userPrompt:
          'Track: ${request.trackTitle}; Tier: ${request.currentTierTitle}; '
          'Daily budget: ${request.dailyMinutes} min; '
          'Annual milestones: ${request.milestoneSummaries.join(" | ")}. '
          'Give a concise recalibration suggestion.',
      maxTokens: 420,
      timeout: _generationTimeout,
    );
    final json = _parseJsonObject(result.text);
    return AiPlanSuggestion(
      summary: _stringOr(json['summary'], ByokZh.fallbackPlanSummary),
      studyMethodTip: _stringOr(
        json['study_method_tip'],
        ByokZh.fallbackPlanMethod,
      ),
      paceNote: _stringOr(json['pace_note'], ByokZh.fallbackPlanPace),
    );
  }

  @override
  Future<AiVideoAdaptation> adaptVideoLesson({
    required ByokProfile profile,
    required VideoAdaptationRequest request,
  }) async {
    final result = await _completeText(
      profile: profile,
      systemPrompt:
          'You are an adaptive math video director. Return strict JSON with keys: '
          'recommended_depth (foundation|standard|advanced|olympiad), '
          'change_summary (string), scene_titles (array of 3 strings), '
          'scene_narrations (array of 3 strings), techniques (array of 3 strings). '
          'Write values in Simplified Chinese.',
      userPrompt:
          'Lesson: ${request.lessonTitle}; Baseline style: ${request.sourceStyle}; '
          'Current depth: ${request.currentDepth}; Student feedback: ${request.feedbackLabel}; '
          'Probe question: ${request.probeQuestion}; Student answer: ${request.studentAnswer}.',
      maxTokens: 700,
      timeout: _generationTimeout,
    );
    final json = _parseJsonObject(result.text);
    return AiVideoAdaptation(
      recommendedDepth: _stringOr(json['recommended_depth'], 'advanced'),
      changeSummary: _stringOr(
        json['change_summary'],
        ByokZh.fallbackVideoSummary,
      ),
      sceneTitles: _stringList(json['scene_titles']),
      sceneNarrations: _stringList(json['scene_narrations']),
      techniques: _stringList(json['techniques']),
    );
  }

  @override
  Future<AiPaperAnalysis> analyzePaperImages({
    required ByokProfile profile,
    required PaperVisionRequest request,
  }) async {
    final result = await _completeText(
      profile: profile,
      systemPrompt:
          'You are a math exam paper analyzer. Directly inspect the attached paper photos '
          'without requiring manual transcription. Return strict JSON with keys: '
          'summary (string), weak_nodes (array of strings), plan_advice (string), '
          'findings (array of objects with question_number, prompt, student_step, '
          'is_wrong (bool), root_cause, correct_approach, knowledge_node). '
          'Write values in Simplified Chinese.',
      userPrompt:
          'Paper source: ${request.sourceLabel}. Analyze all visible questions and student answers.',
      images: request.images,
      maxTokens: 1200,
      timeout: _generationTimeout,
    );
    final json = _parseJsonObject(result.text);
    final rawFindings = json['findings'];
    final findings = <AiPaperQuestionFinding>[];
    if (rawFindings is List<Object?>) {
      for (final item in rawFindings) {
        if (item is! Map<String, Object?>) continue;
        findings.add(
          AiPaperQuestionFinding(
            questionNumber: _stringOr(item['question_number'], '${findings.length + 1}'),
            prompt: _stringOr(item['prompt'], ByokZh.fallbackFindingPrompt),
            studentStep: _stringOr(item['student_step'], ByokZh.fallbackFindingStep),
            isWrong: item['is_wrong'] as bool? ?? true,
            rootCause: _stringOr(item['root_cause'], ByokZh.fallbackFindingCause),
            correctApproach: _stringOr(
              item['correct_approach'],
              ByokZh.fallbackFindingApproach,
            ),
            knowledgeNode: _stringOr(item['knowledge_node'], ByokZh.fallbackFindingNode),
          ),
        );
      }
    }
    if (findings.isEmpty) {
      throw const ByokGatewayException('invalid_schema', ByokZh.errorInvalidSchema);
    }
    return AiPaperAnalysis(
      summary: _stringOr(json['summary'], ByokZh.fallbackPaperSummary),
      weakNodes: _stringList(json['weak_nodes']),
      planAdvice: _stringOr(json['plan_advice'], ByokZh.fallbackPaperAdvice),
      findings: List.unmodifiable(findings),
    );
  }

  Future<({String text, String model})> _completeText({
    required ByokProfile profile,
    required String systemPrompt,
    required String userPrompt,
    List<PaperVisionImage> images = const [],
    required int maxTokens,
    required Duration timeout,
  }) async {
    if (validateByokEndpoint(profile.endpointUrl) == null) {
      throw const ByokGatewayException('invalid_endpoint', ByokZh.errorInvalidEndpoint);
    }
    final uri = resolveCompletionUri(profile.endpointUrl, profile.protocol);
    final request = http.Request('POST', uri)
      ..followRedirects = false
      ..headers['Content-Type'] = 'application/json';
    if (profile.protocol == ByokProtocol.anthropic) {
      if (profile.apiKey.trim().isNotEmpty) {
        request.headers['x-api-key'] = profile.apiKey.trim();
      }
      request.headers['anthropic-version'] = '2023-06-01';
      request.body = jsonEncode(_anthropicBody(
        profile: profile,
        systemPrompt: systemPrompt,
        userPrompt: userPrompt,
        images: images,
        maxTokens: maxTokens,
      ));
    } else {
      if (profile.apiKey.trim().isNotEmpty) {
        request.headers['Authorization'] = 'Bearer ${profile.apiKey.trim()}';
      }
      request.body = jsonEncode(_openAiBody(
        profile: profile,
        systemPrompt: systemPrompt,
        userPrompt: userPrompt,
        images: images,
        maxTokens: maxTokens,
      ));
    }
    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } on TimeoutException {
      throw const ByokGatewayException('timeout', ByokZh.errorTimeout);
    } on Exception {
      throw const ByokGatewayException('network', ByokZh.errorNetwork);
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const ByokGatewayException('auth', ByokZh.errorAuth);
    }
    if (response.statusCode == 429) {
      throw const ByokGatewayException('rate_limit', ByokZh.errorRateLimit);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ByokGatewayException(
        'http_${response.statusCode}',
        'HTTP ${response.statusCode}',
      );
    }
    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const ByokGatewayException('invalid_json', ByokZh.errorInvalidJson);
    }
    if (decoded is! Map<String, Object?>) {
      throw const ByokGatewayException('invalid_json', ByokZh.errorInvalidJson);
    }
    final resolvedModel = decoded['model'] is String
        ? decoded['model']! as String
        : profile.model;
    final text = profile.protocol == ByokProtocol.anthropic
        ? _extractAnthropicText(decoded)
        : _extractOpenAiText(decoded);
    return (text: text, model: resolvedModel);
  }
}

Map<String, Object?> _openAiBody({
  required ByokProfile profile,
  required String systemPrompt,
  required String userPrompt,
  required List<PaperVisionImage> images,
  required int maxTokens,
}) {
  final Object userContent = images.isEmpty
      ? userPrompt
      : [
          {'type': 'text', 'text': userPrompt},
          for (final image in images)
            {
              'type': 'image_url',
              'image_url': {
                'url':
                    'data:${image.mediaType};base64,${base64Encode(image.bytes)}',
              },
            },
        ];
  return {
    'model': profile.model,
    'max_tokens': maxTokens,
    'temperature': 0.2,
    'messages': [
      {'role': 'system', 'content': systemPrompt},
      {'role': 'user', 'content': userContent},
    ],
  };
}

Map<String, Object?> _anthropicBody({
  required ByokProfile profile,
  required String systemPrompt,
  required String userPrompt,
  required List<PaperVisionImage> images,
  required int maxTokens,
}) {
  final content = <Map<String, Object?>>[
    {'type': 'text', 'text': userPrompt},
    for (final image in images)
      {
        'type': 'image',
        'source': {
          'type': 'base64',
          'media_type': image.mediaType,
          'data': base64Encode(image.bytes),
        },
      },
  ];
  return {
    'model': profile.model,
    'max_tokens': maxTokens,
    'system': systemPrompt,
    'messages': [
      {'role': 'user', 'content': content},
    ],
  };
}

String _extractOpenAiText(Map<String, Object?> payload) {
  final choices = payload['choices'];
  if (choices is List<Object?> && choices.isNotEmpty) {
    final first = choices.first;
    if (first is Map<String, Object?>) {
      final message = first['message'];
      if (message is Map<String, Object?>) {
        final content = message['content'];
        if (content is String) return content;
        if (content is List<Object?>) {
          final buffer = StringBuffer();
          for (final part in content) {
            if (part is Map<String, Object?> && part['text'] is String) {
              buffer.write(part['text']);
            }
          }
          if (buffer.isNotEmpty) return buffer.toString();
        }
      }
    }
  }
  throw const ByokGatewayException('empty_content', ByokZh.errorInvalidJson);
}

String _extractAnthropicText(Map<String, Object?> payload) {
  final content = payload['content'];
  if (content is List<Object?>) {
    final buffer = StringBuffer();
    for (final block in content) {
      if (block is Map<String, Object?> && block['text'] is String) {
        buffer.write(block['text']);
      }
    }
    if (buffer.isNotEmpty) return buffer.toString();
  }
  throw const ByokGatewayException('empty_content', ByokZh.errorInvalidJson);
}

Map<String, Object?> _parseJsonObject(String raw) {
  final trimmed = raw.trim();
  final fenceMatch = RegExp(r'```(?:json)?\s*([\s\S]*?)```').firstMatch(trimmed);
  final candidate = (fenceMatch?.group(1) ?? trimmed).trim();
  final start = candidate.indexOf('{');
  final end = candidate.lastIndexOf('}');
  if (start < 0 || end <= start) {
    throw const ByokGatewayException('invalid_schema', ByokZh.errorInvalidSchema);
  }
  try {
    final decoded = jsonDecode(candidate.substring(start, end + 1));
    if (decoded is Map<String, Object?>) return decoded;
  } on FormatException {
    // Handled below with typed exception.
  }
  throw const ByokGatewayException('invalid_schema', ByokZh.errorInvalidSchema);
}

String _stringOr(Object? value, String fallback) =>
    value is String && value.trim().isNotEmpty ? value.trim() : fallback;

List<String> _stringList(Object? value) {
  if (value is! List<Object?>) return const [];
  return List.unmodifiable([
    for (final item in value)
      if (item is String && item.trim().isNotEmpty) item.trim(),
  ]);
}
