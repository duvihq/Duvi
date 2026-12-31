import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/domain/study_plan.dart';
import '../../l10n/paper_zh.dart';
import '../byok/byok_client.dart';
import '../byok/byok_controller.dart';
import '../byok/byok_models.dart';
import '../desk/study_controller.dart';
import '../planner/planner_controller.dart';
import '../settings/auth_session.dart';
import 'instant_paper_report.dart';
import 'intake.dart';
import 'l10n/instant_paper_zh.dart';
import 'live_paper_models.dart';
import 'live_paper_providers.dart' show paperPhotoPickerProvider;

sealed class InstantPaperState {
  const InstantPaperState();
}

sealed class InstantPaperDraft extends InstantPaperState {
  const InstantPaperDraft({
    this.source = PaperSource.exam,
    this.pages = const [],
  });

  final PaperSource source;
  final List<Photo> pages;
}

final class InstantPaperIdle extends InstantPaperDraft {
  const InstantPaperIdle({super.source, super.pages});
}

final class InstantPaperError extends InstantPaperDraft {
  const InstantPaperError({
    required this.message,
    required super.source,
    required super.pages,
  });
  final String message;
}

final class InstantPaperPicking extends InstantPaperState {
  const InstantPaperPicking(this.draft);
  final InstantPaperDraft draft;
}

final class InstantPaperAnalyzing extends InstantPaperState {
  const InstantPaperAnalyzing(this.draft);
  final InstantPaperDraft draft;
}

sealed class InstantPaperResult extends InstantPaperState {
  const InstantPaperResult({required this.report});
  final InstantPaperReport report;
}

final class InstantPaperReviewing extends InstantPaperResult {
  const InstantPaperReviewing({required super.report, required this.pages});
  final List<Photo> pages;
}

final class InstantPaperAnalyzed extends InstantPaperResult {
  const InstantPaperAnalyzed({required super.report, required this.paper});
  final Paper paper;
}

final instantPaperProvider =
    NotifierProvider.autoDispose<InstantPaperController, InstantPaperState>(
      InstantPaperController.new,
    );

class InstantPaperController extends Notifier<InstantPaperState> {
  @override
  InstantPaperState build() {
    // Keep accepted feedback available when switching tabs. Draft images and
    // unfinished requests belong only to the active capture route.
    void Function()? release;
    listenSelf((_, next) {
      if (next is InstantPaperAnalyzed) {
        release ??= ref.keepAlive().close;
      } else {
        release?.call();
        release = null;
      }
    });
    ref.listen(authSessionProvider, (_, _) => reset());
    ref.listen(byokProvider.select((s) => s.config.effectiveVisionProfile), (
      _,
      _,
    ) {
      if (state case InstantPaperAnalyzing(:final draft)) {
        _fail(draft, InstantPaperZh.modelChanged);
      }
    });
    ref.listen(studyProvider.select((s) => s.paper), (_, paper) {
      final current = state;
      if (current is InstantPaperAnalyzed && identical(current.paper, paper)) {
        return;
      }
      state = const InstantPaperIdle();
    });
    return const InstantPaperIdle();
  }

  void setSource(PaperSource source) {
    if (state case final InstantPaperDraft draft) {
      state = InstantPaperIdle(source: source, pages: draft.pages);
    }
  }

  void addPhotos(List<Photo> added) {
    if (state case final InstantPaperDraft draft) {
      _append(draft, added);
    }
  }

  void _append(InstantPaperDraft draft, List<Photo> added) {
    if (draft.pages.length + added.length > maxPaperPages) {
      return _fail(draft, PaperZh.limit);
    }
    if (added.any((page) => detectImageContentType(page.bytes) == null)) {
      return _fail(draft, InstantPaperZh.invalidPhoto);
    }
    state = InstantPaperIdle(
      source: draft.source,
      pages: List.unmodifiable([...draft.pages, ...added]),
    );
  }

  void _fail(InstantPaperDraft draft, String message) {
    state = InstantPaperError(
      source: draft.source,
      pages: draft.pages,
      message: message,
    );
  }

  void removePhoto(int index) {
    final draft = state;
    if (draft is! InstantPaperDraft ||
        index < 0 ||
        index >= draft.pages.length) {
      return;
    }
    state = InstantPaperIdle(
      source: draft.source,
      pages: List.unmodifiable([...draft.pages]..removeAt(index)),
    );
  }

  Future<void> pickPhotos(ImageSource mode) async {
    final draft = state;
    if (draft is! InstantPaperDraft) return;
    final remaining = maxPaperPages - draft.pages.length;
    if (remaining <= 0) return _fail(draft, PaperZh.limit);
    final request = InstantPaperPicking(draft);
    state = request;
    try {
      final chosen = await ref
          .read(paperPhotoPickerProvider)
          .pick(
            mode == ImageSource.camera
                ? CaptureOrigin.camera
                : CaptureOrigin.gallery,
            remaining,
          );
      if (!ref.mounted || !identical(state, request)) return;
      _append(draft, [
        for (final page in chosen)
          (
            bytes: page.bytes,
            time: page.capturedAt.toLocal(),
            device: page.device,
          ),
      ]);
    } on PaperProtocolException catch (error) {
      if (!ref.mounted || !identical(state, request)) return;
      _fail(
        draft,
        error.code == 'unsupported_media_type'
            ? InstantPaperZh.invalidPhoto
            : PaperZh.limit,
      );
    } on Object {
      if (!ref.mounted || !identical(state, request)) return;
      _fail(draft, PaperZh.failed);
    }
  }

  void cancelAnalysis() {
    if (state case InstantPaperAnalyzing(:final draft)) {
      state = InstantPaperIdle(source: draft.source, pages: draft.pages);
    }
  }

  Future<void> analyzeCurrentPhotos({ByokProfile? destination}) async {
    final draft = state;
    if (draft is! InstantPaperDraft || draft.pages.isEmpty) return;
    final profile = ref.read(byokProvider).config.effectiveVisionProfile;
    if (destination != null && !identical(profile, destination)) {
      return _fail(draft, InstantPaperZh.modelChanged);
    }
    if (profile == null ||
        !profile.supportsImages ||
        !profile.hasValidCredentials ||
        validateByokEndpoint(profile.endpointUrl) == null) {
      return _fail(draft, InstantPaperZh.noVisionModel);
    }
    final images = <PaperVisionImage>[];
    for (final page in draft.pages) {
      final type = detectImageContentType(page.bytes);
      if (type == null) return _fail(draft, InstantPaperZh.invalidPhoto);
      images.add(PaperVisionImage(mediaType: type, bytes: page.bytes));
    }
    final request = InstantPaperAnalyzing(draft);
    state = request;
    try {
      final analysis = await ref
          .read(byokGatewayProvider)
          .analyzePaperImages(
            profile: profile,
            request: PaperVisionRequest(
              sourceLabel: PaperZh.sources[draft.source.index],
              images: images,
            ),
          );
      if (!ref.mounted || !identical(state, request)) return;
      state = InstantPaperReviewing(
        report: InstantPaperReport.fromAnalysis(draft.source, analysis),
        pages: draft.pages,
      );
    } on ByokGatewayException catch (error) {
      if (!ref.mounted || !identical(state, request)) return;
      _fail(draft, error.message);
    } on Object {
      if (!ref.mounted || !identical(state, request)) return;
      _fail(draft, InstantPaperZh.failed);
    }
  }

  void review(InstantPaperFinding item, PaperReviewDecision decision) {
    final current = state;
    if (current is! InstantPaperReviewing ||
        !current.report.findings.contains(item)) {
      return;
    }
    state = InstantPaperReviewing(
      report: current.report.review(item, decision),
      pages: current.pages,
    );
  }

  void confirm(InstantPaperReport report) {
    final current = state;
    if (current is! InstantPaperReviewing ||
        !identical(current.report, report) ||
        !report.canConfirm) {
      return;
    }
    _record(report.forSession());
  }

  void analyzeSampleInstant() {
    if (state case final InstantPaperDraft draft) {
      _record(InstantPaperReport.sample(draft.source));
    }
  }

  void _record(InstantPaperReport report) {
    final isSample = report.isSample;
    final paper = report.toStudyPaper();
    state = InstantPaperAnalyzed(report: report, paper: paper);
    ref.read(studyProvider.notifier).record(paper);
    ref
        .read(plannerProvider.notifier)
        .awardOnce(
          isSample ? 'paper/sample' : 'paper/first',
          isSample ? 20 : 40,
        );
  }

  void reset() {
    final current = state;
    state = const InstantPaperIdle();
    if (current is InstantPaperAnalyzed &&
        identical(ref.read(studyProvider).paper, current.paper)) {
      ref.read(studyProvider.notifier).reset();
    }
  }
}
