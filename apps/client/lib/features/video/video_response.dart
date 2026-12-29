import '../byok/byok_client.dart';
import '../byok/l10n/byok_zh.dart';
import 'l10n/video_zh.dart';
import 'video_models.dart';

VideoLesson? validateVideoResponse(
  VideoLesson current,
  AiVideoAdaptation response,
) {
  bool invalid(String text, int limit) =>
      text.trim().isEmpty || text.length > limit || text.contains('\u0000');

  final depth = VideoDepth.values
      .where((value) => value.name == response.recommendedDepth)
      .firstOrNull;
  final titles = response.sceneTitles;
  final narrations = response.sceneNarrations;
  final tips = response.techniques;
  if (depth == null ||
      invalid(response.changeSummary, 500) ||
      response.changeSummary == ByokZh.fallbackVideoSummary ||
      titles.isEmpty ||
      titles.length > 3 ||
      titles.length != narrations.length ||
      titles.any((text) => invalid(text, 100)) ||
      narrations.any((text) => invalid(text, 1200)) ||
      tips.isEmpty ||
      tips.length > 3 ||
      tips.any((text) => invalid(text, 400))) {
    return null;
  }
  // The gateway supplies prose only. Attaching an unrelated local formula
  // would imply that the generated reasoning and our calculations match.
  return current.adapt(
    sourceStyle: VideoZh.modelSource,
    version: current.version + 1,
    depth: depth,
    scenes: [
      for (final (index, title) in titles.indexed)
        VideoScene(
          title: title.trim(),
          narration: narrations[index].trim(),
          animationStep: 0,
        ),
    ],
    techniques: tips,
    adaptationLog: response.changeSummary.trim(),
  );
}
