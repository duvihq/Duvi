import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/paper_zh.dart';
import '../byok/byok_client.dart';
import '../byok/byok_controller.dart';
import '../desk/study_controller.dart';
import '../planner/planner_controller.dart';
import 'diagnosis.dart';
import 'intake.dart';
import 'l10n/instant_paper_zh.dart';

final class InstantPaperFinding {
  const InstantPaperFinding({
    required this.questionNumber,
    required this.prompt,
    required this.studentStep,
    required this.isWrong,
    required this.rootCause,
    required this.correctApproach,
    required this.knowledgeNode,
    required this.recommendedVideoId,
  });

  final String questionNumber;
  final String prompt;
  final String studentStep;
  final bool isWrong;
  final String rootCause;
  final String correctApproach;
  final String knowledgeNode;
  final String recommendedVideoId;
}

final class InstantPaperReport {
  const InstantPaperReport({
    required this.source,
    required this.summary,
    required this.weakNodes,
    required this.planAdvice,
    required this.findings,
  });

  final PaperSource source;
  final String summary;
  final List<String> weakNodes;
  final String planAdvice;
  final List<InstantPaperFinding> findings;
}

sealed class InstantPaperState {
  const InstantPaperState();
}

final class InstantPaperIdle extends InstantPaperState {
  const InstantPaperIdle({
    this.source = PaperSource.exam,
    this.pages = const [],
    this.error,
  });

  final PaperSource source;
  final List<Photo> pages;
  final String? error;
}

final class InstantPaperPicking extends InstantPaperState {
  const InstantPaperPicking({required this.source, required this.pages});
  final PaperSource source;
  final List<Photo> pages;
}

final class InstantPaperAnalyzing extends InstantPaperState {
  const InstantPaperAnalyzing({required this.source, required this.pages});
  final PaperSource source;
  final List<Photo> pages;
}

final class InstantPaperAnalyzed extends InstantPaperState {
  const InstantPaperAnalyzed({
    required this.report,
    required this.usedByok,
  });
  final InstantPaperReport report;
  final bool usedByok;
}

final class InstantPaperError extends InstantPaperState {
  const InstantPaperError({
    required this.message,
    required this.source,
    required this.pages,
  });
  final String message;
  final PaperSource source;
  final List<Photo> pages;
}

final instantPaperProvider =
    NotifierProvider<InstantPaperController, InstantPaperState>(
      InstantPaperController.new,
    );

class InstantPaperController extends Notifier<InstantPaperState> {
  @override
  InstantPaperState build() => const InstantPaperIdle();

  void setSource(PaperSource source) {
    final current = state;
    if (current is InstantPaperIdle) {
      state = InstantPaperIdle(
        source: source,
        pages: current.pages,
        error: current.error,
      );
    } else if (current is InstantPaperError) {
      state = InstantPaperIdle(source: source, pages: current.pages);
    }
  }

  void addPhotos(List<Photo> added) {
    final current = state;
    final existing = switch (current) {
      InstantPaperIdle(:final pages) => pages,
      InstantPaperError(:final pages) => pages,
      _ => const <Photo>[],
    };
    final source = switch (current) {
      InstantPaperIdle(:final source) => source,
      InstantPaperError(:final source) => source,
      _ => PaperSource.exam,
    };
    final merged = [...existing, ...added].take(6).toList(growable: false);
    state = InstantPaperIdle(source: source, pages: merged);
  }

  void removePhoto(int index) {
    final current = state;
    if (current is! InstantPaperIdle) return;
    final next = [...current.pages]..removeAt(index);
    state = InstantPaperIdle(source: current.source, pages: List.unmodifiable(next));
  }

  Future<void> pickPhotos(ImageSource mode) async {
    final current = state;
    if (current is! InstantPaperIdle && current is! InstantPaperError) return;
    final source = current is InstantPaperIdle
        ? current.source
        : (current as InstantPaperError).source;
    final pages = current is InstantPaperIdle
        ? current.pages
        : (current as InstantPaperError).pages;
    if (pages.length >= 6) {
      state = InstantPaperIdle(
        source: source,
        pages: pages,
        error: PaperZh.limit,
      );
      return;
    }
    state = InstantPaperPicking(source: source, pages: pages);
    try {
      final chosen = await readPhotos(mode, 6 - pages.length);
      if (!ref.mounted) return;
      state = InstantPaperIdle(
        source: source,
        pages: List.unmodifiable([...pages, ...chosen]),
      );
    } on FormatException {
      if (!ref.mounted) return;
      state = InstantPaperIdle(
        source: source,
        pages: pages,
        error: PaperZh.limit,
      );
    } on Object {
      if (!ref.mounted) return;
      state = InstantPaperIdle(
        source: source,
        pages: pages,
        error: PaperZh.failed,
      );
    }
  }

  Future<void> analyzeCurrentPhotos() async {
    final current = state;
    final (source, pages) = switch (current) {
      InstantPaperIdle(:final source, :final pages) => (source, pages),
      InstantPaperError(:final source, :final pages) => (source, pages),
      _ => (null, null),
    };
    if (source == null || pages == null || pages.isEmpty) return;

    final visionProfile = ref.read(byokProvider).config.effectiveVisionProfile;
    if (visionProfile == null || !visionProfile.supportsImages) {
      state = InstantPaperError(
        message: InstantPaperZh.noVisionModel,
        source: source,
        pages: pages,
      );
      return;
    }

    state = InstantPaperAnalyzing(source: source, pages: pages);
    try {
      final analysis = await ref
          .read(byokGatewayProvider)
          .analyzePaperImages(
            profile: visionProfile,
            request: PaperVisionRequest(
              sourceLabel: PaperZh.sources[source.index],
              images: [
                for (final page in pages)
                  PaperVisionImage(
                    mediaType: _mediaTypeForBytes(page.bytes),
                    bytes: page.bytes,
                  ),
              ],
            ),
          );
      if (!ref.mounted) return;
      final findings = [
        for (final f in analysis.findings)
          InstantPaperFinding(
            questionNumber: f.questionNumber,
            prompt: f.prompt,
            studentStep: f.studentStep,
            isWrong: f.isWrong,
            rootCause: f.rootCause,
            correctApproach: f.correctApproach,
            knowledgeNode: f.knowledgeNode,
            recommendedVideoId: _inferVideoId(f.knowledgeNode, f.prompt),
          ),
      ];
      final report = InstantPaperReport(
        source: source,
        summary: analysis.summary,
        weakNodes: analysis.weakNodes,
        planAdvice: analysis.planAdvice,
        findings: List.unmodifiable(findings),
      );
      _syncToStudyPlan(report, isSample: false);
      state = InstantPaperAnalyzed(report: report, usedByok: true);
    } on ByokGatewayException catch (error) {
      if (!ref.mounted) return;
      state = InstantPaperError(
        message: error.message,
        source: source,
        pages: pages,
      );
    } on Object {
      if (!ref.mounted) return;
      state = InstantPaperError(
        message: PaperZh.failed,
        source: source,
        pages: pages,
      );
    }
  }

  void analyzeSampleInstant() {
    final source = switch (state) {
      InstantPaperIdle(:final source) => source,
      InstantPaperError(:final source) => source,
      _ => PaperSource.exam,
    };
    final report = InstantPaperReport(
      source: source,
      summary: '整卷已直接分析完成：共识别 3 道核心题，定位 1 处典型概念混淆（角平分线误作中线），已自动联动学习规划与教学视频。',
      weakNodes: const ['内角平分线定理', '平面向量线性运算'],
      planAdvice: '已在每日与全年规划中优先插入“角平分线专项修复”与《角平分线与中线辨析》教学视频。',
      findings: const [
        InstantPaperFinding(
          questionNumber: '第 1 题',
          prompt: PaperZh.samplePrompt,
          studentStep: PaperZh.sampleStep,
          isWrong: true,
          rootCause: PaperZh.cause,
          correctApproach: '由内角平分线定理直接得 BD : DC = AB : AC = 3 : 5，不可默认 D 为 BC 中点。',
          knowledgeNode: '内角平分线定理',
          recommendedVideoId: 'bisector',
        ),
        InstantPaperFinding(
          questionNumber: '第 2 题',
          prompt: PaperZh.sampleVector,
          studentStep: PaperZh.sampleVectorStep,
          isWrong: false,
          rootCause: '坐标分量加法准确无误。',
          correctApproach: '继续保持向量坐标运算准确度，可进阶练习数量积与极化恒等式。',
          knowledgeNode: '平面向量坐标运算',
          recommendedVideoId: 'vectors',
        ),
      ],
    );
    _syncToStudyPlan(report, isSample: true);
    state = InstantPaperAnalyzed(report: report, usedByok: false);
  }

  void reset() {
    state = const InstantPaperIdle();
  }

  void _syncToStudyPlan(InstantPaperReport report, {required bool isSample}) {
    final entries = [
      for (final f in report.findings)
        Entry(
          f.prompt,
          f.studentStep,
          f.isWrong ? Mark.wrong : Mark.correct,
        ),
    ];
    final needsRepair = report.findings.any((f) => f.isWrong);
    ref
        .read(studyProvider.notifier)
        .record(
          Paper(
            report.source,
            entries.isEmpty ? examples() : entries,
            remoteNeedsRepair: needsRepair,
            isSample: isSample,
          ),
        );
    ref.read(plannerProvider.notifier).awardOnce(isSample ? 'paper/sample' : 'paper/first', isSample ? 20 : 40);
  }
}

String _mediaTypeForBytes(List<int> bytes) {
  if (bytes.length >= 4 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47) {
    return 'image/png';
  }
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 &&
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    return 'image/webp';
  }
  return 'image/jpeg';
}

String _inferVideoId(String node, String prompt) {
  final combined = '$node $prompt';
  if (combined.contains('分式')) return 'fractions';
  if (combined.contains('整式') || combined.contains('因式')) return 'polynomials';
  if (combined.contains('向量')) return 'vectors';
  return 'bisector';
}
