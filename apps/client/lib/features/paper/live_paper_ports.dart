import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/domain/study_plan.dart';
import 'live_diagnosis_models.dart';
import 'live_paper_models.dart';

abstract interface class PaperCapturePort {
  Future<RemotePaper> createPaper({
    required PaperSource source,
    required PaperMarkingStatus markingStatus,
    required String device,
    required DateTime capturedAt,
  });

  Future<RemotePaper> uploadPage({
    required String paperId,
    required int pageNumber,
    required CaptureOrigin origin,
    required String contentType,
    required Uint8List bytes,
    required String device,
    required DateTime capturedAt,
  });

  Future<RemotePaper> recognizePaper(String paperId);

  Future<RemotePaper> updateMetadata({
    required String paperId,
    PaperSource? source,
    PaperMarkingStatus? markingStatus,
  });

  Future<RemotePaper> editCandidate({
    required String paperId,
    required String candidateId,
    String? printedText,
    String? formulaLatex,
    String? studentHandwritingLatex,
    Mark? teacherMark,
  });

  Future<RemotePaper> addCandidate({
    required String paperId,
    required String questionNumber,
    required int pageNumber,
    required String printedText,
    required String formulaLatex,
    required String studentHandwritingLatex,
    required Mark teacherMark,
  });

  Future<RemotePaper> removeCandidate({
    required String paperId,
    required String candidateId,
  });

  Future<RemotePaper> confirmPaper({
    required String paperId,
    required Set<String> reviewedCandidateIds,
    PaperSource? source,
  });

  Future<SignedPaperAsset> signAsset({
    required String paperId,
    required LogicalAsset asset,
  });
}

abstract interface class AttemptDiagnosisPort {
  Future<AttemptDiagnosis> diagnoseAttempt({
    required String paperId,
    required String candidateId,
    required String questionLatex,
    required String studentStepLatex,
    required Mark teacherMark,
    required List<String> nodeIds,
  });
}

abstract interface class PaperPhotoPicker {
  Future<List<LocalPage>> pick(CaptureOrigin origin, int remaining);
}

final class ImagePickerPaperPhotoPicker implements PaperPhotoPicker {
  const ImagePickerPaperPhotoPicker({this.clock = DateTime.now});

  final DateTime Function() clock;

  @override
  Future<List<LocalPage>> pick(CaptureOrigin origin, int remaining) async {
    final picker = ImagePicker();
    final List<XFile> files;
    if (origin == CaptureOrigin.camera) {
      final image = await picker.pickImage(
        source: ImageSource.camera,
        maxWidth: 2400,
      );
      files = [?image];
    } else {
      files = await picker.pickMultiImage(maxWidth: 2400);
    }
    if (files.length > remaining) {
      throw const PaperProtocolException(
        'page_limit_exceeded',
        'Selected more pages than remaining capacity',
      );
    }
    final pages = <LocalPage>[];
    for (final file in files) {
      final bytes = await file.readAsBytes();
      if (bytes.length > maxPageImageBytes) {
        throw const PaperProtocolException(
          'payload_too_large',
          'Page image exceeds 8 MB limit',
        );
      }
      final contentType = detectImageContentType(bytes);
      if (contentType == null) {
        throw const PaperProtocolException(
          'unsupported_media_type',
          'Upload a PNG, JPEG, or WebP page image',
        );
      }
      pages.add(
        LocalPage(
          bytes: bytes,
          contentType: contentType,
          origin: origin,
          capturedAt: clock().toUtc(),
          device: defaultTargetPlatform.name,
        ),
      );
    }
    return pages;
  }
}
