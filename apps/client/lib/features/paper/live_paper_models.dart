import 'dart:typed_data';

import '../../core/domain/study_plan.dart';

const maxPaperPages = 6;
const maxPageImageBytes = 8 * 1024 * 1024;
const maxCandidatesPerPaper = 40;
const maxDiagnosisEvidenceChars = 240;

typedef JsonMap = Map<String, Object?>;

enum PaperMarkingStatus {
  marked('marked'),
  unmarked('unmarked'),
  partial('partial');

  const PaperMarkingStatus(this.wireValue);
  final String wireValue;
}

enum CaptureOrigin {
  camera('camera'),
  gallery('gallery');

  const CaptureOrigin(this.wireValue);
  final String wireValue;
}

enum RemotePaperStatus {
  capturing('capturing'),
  needsConfirmation('needs_confirmation'),
  confirmed('confirmed');

  const RemotePaperStatus(this.wireValue);
  final String wireValue;
}

enum FigureStatus {
  ok('ok'),
  corrupted('corrupted'),
  missingCrop('missing_crop');

  const FigureStatus(this.wireValue);
  final String wireValue;
}

enum CandidateReviewState {
  readyToConfirm('ready_to_confirm'),
  needsReview('needs_review'),
  reviewed('reviewed');

  const CandidateReviewState(this.wireValue);
  final String wireValue;
}

String teacherMarkWireValue(Mark mark) => switch (mark) {
  Mark.correct => 'correct',
  Mark.wrong => 'incorrect',
  Mark.unknown => 'unmarked',
};

final class PaperProtocolException implements Exception {
  const PaperProtocolException(
    this.code,
    this.message, {
    this.statusCode,
    this.unreviewedCandidateIds = const [],
  });

  final String code;
  final String message;
  final int? statusCode;
  final List<String> unreviewedCandidateIds;

  @override
  String toString() => 'PaperProtocolException($code): $message';
}

final class LocalPage {
  const LocalPage({
    required this.bytes,
    required this.contentType,
    required this.origin,
    required this.capturedAt,
    required this.device,
  });

  final Uint8List bytes;
  final String contentType;
  final CaptureOrigin origin;
  final DateTime capturedAt;
  final String device;
}

String? detectImageContentType(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > maxPageImageBytes) return null;
  if (bytes.length >= 8 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47 &&
      bytes[4] == 0x0D &&
      bytes[5] == 0x0A &&
      bytes[6] == 0x1A &&
      bytes[7] == 0x0A) {
    return 'image/png';
  }
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'image/jpeg';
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
  return null;
}

final class LogicalAsset {
  const LogicalAsset({required this.assetKey, required this.version});

  final String assetKey;
  final int version;

  String get cacheKey => '$assetKey@$version';
}

final class NormalizedBoundingBox {
  const NormalizedBoundingBox({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final double x, y, width, height;
}

final class RemoteCapturedPage {
  const RemoteCapturedPage({
    required this.pageNumber,
    required this.asset,
    required this.contentType,
    required this.byteSize,
    required this.sha256,
    required this.width,
    required this.height,
    required this.origin,
    required this.capturedAt,
    required this.device,
  });

  final int pageNumber;
  final LogicalAsset asset;
  final String contentType;
  final int byteSize;
  final String sha256;
  final int width, height;
  final CaptureOrigin origin;
  final DateTime capturedAt;
  final String device;
}

final class RecognizedFigure {
  const RecognizedFigure({
    required this.figureId,
    required this.pageNumber,
    required this.asset,
    required this.bbox,
    required this.description,
    required this.status,
    required this.confidence,
  });

  final String figureId;
  final int pageNumber;
  final LogicalAsset? asset;
  final NormalizedBoundingBox? bbox;
  final String description;
  final FigureStatus status;
  final double confidence;
}

final class RemoteCandidate {
  const RemoteCandidate({
    required this.candidateId,
    required this.questionNumber,
    required this.pageNumber,
    required this.printedText,
    required this.formulaLatex,
    required this.studentHandwritingLatex,
    required this.teacherMark,
    required this.figures,
    required this.figureAssetKeys,
    required this.confidence,
    required this.formulaConfidence,
    required this.handwritingConfidence,
    required this.reviewState,
    required this.reviewReasons,
    required this.originalFormulaLatex,
    required this.originalStudentHandwritingLatex,
    required this.isEdited,
  });

  final String candidateId;
  final String questionNumber;
  final int pageNumber;
  final String printedText;
  final String formulaLatex;
  final String studentHandwritingLatex;
  final Mark teacherMark;
  final List<RecognizedFigure> figures;
  final List<LogicalAsset> figureAssetKeys;
  final double confidence;
  final double formulaConfidence;
  final double handwritingConfidence;
  final CandidateReviewState reviewState;
  final List<String> reviewReasons;
  final String originalFormulaLatex;
  final String originalStudentHandwritingLatex;
  final bool isEdited;

  String get displayQuestion {
    final text = printedText.trim();
    final formula = formulaLatex.trim();
    if (text.isEmpty) return formula;
    if (formula.isEmpty || text.contains(formula)) return text;
    return '$text\n$formula';
  }
}

final class RecognitionRun {
  const RecognitionRun({
    required this.available,
    required this.degraded,
    required this.traceId,
    required this.provider,
    required this.model,
    required this.promptVersion,
    required this.confidenceThreshold,
    required this.recognizedAt,
    required this.failureKind,
    required this.warnings,
  });

  final bool available;
  final bool degraded;
  final String traceId;
  final String provider;
  final String model;
  final String promptVersion;
  final double confidenceThreshold;
  final DateTime recognizedAt;
  final String? failureKind;
  final List<String> warnings;
}

final class RemotePaper {
  const RemotePaper({
    required this.paperId,
    required this.version,
    required this.source,
    required this.markingStatus,
    required this.device,
    required this.capturedAt,
    required this.status,
    required this.isReadyForDiagnosis,
    required this.pages,
    required this.candidates,
    required this.recognition,
    required this.confirmedAt,
    required this.updatedAt,
  });

  final String paperId;
  final int version;
  final PaperSource source;
  final PaperMarkingStatus markingStatus;
  final String device;
  final DateTime capturedAt;
  final RemotePaperStatus status;
  final bool isReadyForDiagnosis;
  final List<RemoteCapturedPage> pages;
  final List<RemoteCandidate> candidates;
  final RecognitionRun? recognition;
  final DateTime? confirmedAt;
  final DateTime updatedAt;

  List<RemoteCandidate> get candidatesNeedingReview => candidates
      .where((c) => c.reviewState == CandidateReviewState.needsReview)
      .toList(growable: false);
}

final class SignedPaperAsset {
  const SignedPaperAsset({
    required this.assetKey,
    required this.version,
    required this.readUrl,
    required this.expiresInSeconds,
  });

  final String assetKey;
  final int version;
  final Uri readUrl;
  final int expiresInSeconds;
}
