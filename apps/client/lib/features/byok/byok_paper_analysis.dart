import 'dart:convert';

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
  factory AiPaperAnalysis.parse(String raw) {
    final text = raw.trim();
    final enclosed = RegExp(
      r'^```(?:json)?\s*([\s\S]*?)```$',
      caseSensitive: false,
    ).firstMatch(text);
    final object = jsonDecode(enclosed?.group(1) ?? text);
    if (object is! Map<String, Object?>) {
      throw const FormatException('Expected one paper analysis object.');
    }
    return AiPaperAnalysis.fromJson(object);
  }

  factory AiPaperAnalysis.fromJson(Map<String, Object?> json) {
    final findings = json['findings'];
    final nodes = json['weak_nodes'];
    if (json.length != 4 ||
        findings is! List<Object?> ||
        findings.isEmpty ||
        findings.length > 40 ||
        nodes is! List<Object?> ||
        nodes.length > 40) {
      throw const FormatException('Invalid paper analysis.');
    }

    final numbers = <String>{};
    final items = <AiPaperQuestionFinding>[];
    for (final item in findings) {
      if (item is! Map<String, Object?> || item.length != 7) {
        throw const FormatException('Invalid paper finding.');
      }
      final wrong = item['is_wrong'];
      final number = switch (item['question_number']) {
        final int n when n > 0 && n <= 9999 => n.toString(),
        final value => _text(value, 32),
      };
      if (wrong is! bool || !numbers.add(number)) {
        throw const FormatException('Invalid or duplicate paper finding.');
      }
      items.add(
        AiPaperQuestionFinding(
          questionNumber: number,
          prompt: _text(item['prompt'], 1500),
          studentStep: _text(item['student_step'], 1000),
          isWrong: wrong,
          rootCause: _text(item['root_cause'], 1000, minLength: wrong ? 1 : 0),
          correctApproach: _text(
            item['correct_approach'],
            1500,
            minLength: wrong ? 1 : 0,
          ),
          knowledgeNode: _text(item['knowledge_node'], 120),
        ),
      );
    }
    return AiPaperAnalysis(
      summary: _text(json['summary'], 1500),
      weakNodes: List.unmodifiable(nodes.map((node) => _text(node, 120))),
      planAdvice: _text(json['plan_advice'], 1500),
      findings: List.unmodifiable(items),
    );
  }

  final String summary;
  final List<String> weakNodes;
  final String planAdvice;
  final List<AiPaperQuestionFinding> findings;
}

String _text(Object? value, int limit, {int minLength = 1}) {
  if (value is! String ||
      value.trim().length < minLength ||
      value.length > limit) {
    throw const FormatException('Invalid paper analysis field.');
  }
  return value.trim();
}
