import '../../core/domain/study_plan.dart';
import 'live_diagnosis_models.dart';
import 'live_paper_models.dart';

RemotePaper parseRemotePaper(Object? raw) {
  final map = _map(raw, 'paper');
  return RemotePaper(
    paperId: _nonEmpty(map['paper_id'], 'paper_id'),
    version: _int(map['version'], 'version', min: 1),
    source: _paperSource(map['source']),
    markingStatus: _markingStatus(map['marking_status']),
    device: _nonEmpty(map['device'], 'device'),
    capturedAt: _dateTime(map['captured_at'], 'captured_at'),
    status: _paperStatus(map['status']),
    isReadyForDiagnosis: _bool(
      map['is_ready_for_diagnosis'],
      'is_ready_for_diagnosis',
    ),
    pages: _list(map['pages'], 'pages').map(_page).toList(growable: false),
    candidates: _list(
      map['candidates'],
      'candidates',
    ).map(_candidate).toList(growable: false),
    recognition: map['recognition'] == null
        ? null
        : _recognition(map['recognition']),
    confirmedAt: map['confirmed_at'] == null
        ? null
        : _dateTime(map['confirmed_at'], 'confirmed_at'),
    updatedAt: _dateTime(map['updated_at'], 'updated_at'),
  );
}

SignedPaperAsset parseSignedAsset(Object? raw) {
  final map = _map(raw, 'signed_asset');
  final rawUrl = _nonEmpty(map['read_url'], 'read_url');
  final uri = Uri.tryParse(rawUrl);
  final allowed =
      uri != null &&
      uri.hasAuthority &&
      uri.userInfo.isEmpty &&
      uri.host.isNotEmpty &&
      (uri.scheme == 'https' ||
          (uri.scheme == 'http' &&
              const {'localhost', '127.0.0.1', '::1'}.contains(uri.host)));
  if (!allowed) {
    throw const PaperProtocolException(
      'invalid_response',
      'Signed asset URL uses an unsafe scheme or host',
    );
  }
  return SignedPaperAsset(
    assetKey: _nonEmpty(map['asset_key'], 'asset_key'),
    version: _int(map['version'], 'version', min: 1),
    readUrl: uri,
    expiresInSeconds: _int(
      map['expires_in_seconds'],
      'expires_in_seconds',
      min: 1,
    ),
  );
}

AttemptDiagnosis parseAttemptDiagnosis(Object? raw) {
  final map = _map(raw, 'diagnosis');
  final available = _bool(map['available'], 'available');
  final causes = _list(
    map['causes'],
    'causes',
  ).map(_cause).toList(growable: false);
  if (causes.length > 3) {
    throw const PaperProtocolException(
      'invalid_response',
      'Diagnosis returned more than 3 causes',
    );
  }
  if (!available && causes.isNotEmpty) {
    throw const PaperProtocolException(
      'invalid_response',
      'Unavailable diagnosis cannot contain causes',
    );
  }
  return AttemptDiagnosis(
    traceId: _nonEmpty(map['trace_id'], 'trace_id'),
    available: available,
    causes: causes,
    depth: _depth(map['depth']),
    depthReason: _nonEmpty(map['depth_reason'], 'depth_reason'),
  );
}

RemoteCapturedPage _page(Object? raw) {
  final map = _map(raw, 'page');
  return RemoteCapturedPage(
    pageNumber: _int(
      map['page_number'],
      'page_number',
      min: 1,
      max: maxPaperPages,
    ),
    asset: _asset(map['asset']),
    contentType: _nonEmpty(map['content_type'], 'content_type'),
    byteSize: _int(map['byte_size'], 'byte_size', min: 1),
    sha256: _nonEmpty(map['sha256'], 'sha256'),
    width: _int(map['width'], 'width', min: 1),
    height: _int(map['height'], 'height', min: 1),
    origin: _origin(map['origin']),
    capturedAt: _dateTime(map['captured_at'], 'captured_at'),
    device: _nonEmpty(map['device'], 'device'),
  );
}

RemoteCandidate _candidate(Object? raw) {
  final map = _map(raw, 'candidate');
  return RemoteCandidate(
    candidateId: _nonEmpty(map['candidate_id'], 'candidate_id'),
    questionNumber: _nonEmpty(map['question_number'], 'question_number'),
    pageNumber: _int(
      map['page_number'],
      'page_number',
      min: 1,
      max: maxPaperPages,
    ),
    printedText: _string(map['printed_text'], 'printed_text'),
    formulaLatex: _string(map['formula_latex'], 'formula_latex'),
    studentHandwritingLatex: _string(
      map['student_handwriting_latex'],
      'student_handwriting_latex',
    ),
    teacherMark: _teacherMark(map['teacher_mark']),
    figures: _list(
      map['figures'],
      'figures',
    ).map(_figure).toList(growable: false),
    figureAssetKeys: _list(
      map['figure_asset_keys'],
      'figure_asset_keys',
    ).map(_asset).toList(growable: false),
    confidence: _unit(map['confidence'], 'confidence'),
    formulaConfidence: _unit(map['formula_confidence'], 'formula_confidence'),
    handwritingConfidence: _unit(
      map['handwriting_confidence'],
      'handwriting_confidence',
    ),
    reviewState: _reviewState(map['review_state']),
    reviewReasons: _stringList(map['review_reasons'], 'review_reasons'),
    originalFormulaLatex: _string(
      map['original_formula_latex'],
      'original_formula_latex',
    ),
    originalStudentHandwritingLatex: _string(
      map['original_student_handwriting_latex'],
      'original_student_handwriting_latex',
    ),
    isEdited: _bool(map['is_edited'], 'is_edited'),
  );
}

RecognizedFigure _figure(Object? raw) {
  final map = _map(raw, 'figure');
  return RecognizedFigure(
    figureId: _nonEmpty(map['figure_id'], 'figure_id'),
    pageNumber: _int(
      map['page_number'],
      'page_number',
      min: 1,
      max: maxPaperPages,
    ),
    asset: map['asset'] == null ? null : _asset(map['asset']),
    bbox: map['bbox'] == null ? null : _bbox(map['bbox']),
    description: _string(map['description'], 'description'),
    status: _figureStatus(map['status']),
    confidence: _unit(map['confidence'], 'confidence'),
  );
}

LogicalAsset _asset(Object? raw) {
  final map = _map(raw, 'asset');
  return LogicalAsset(
    assetKey: _nonEmpty(map['asset_key'], 'asset_key'),
    version: _int(map['version'], 'version', min: 1),
  );
}

NormalizedBoundingBox _bbox(Object? raw) {
  final map = _map(raw, 'bbox');
  return NormalizedBoundingBox(
    x: _unit(map['x'], 'bbox.x'),
    y: _unit(map['y'], 'bbox.y'),
    width: _unit(map['width'], 'bbox.width'),
    height: _unit(map['height'], 'bbox.height'),
  );
}

RecognitionRun _recognition(Object? raw) {
  final map = _map(raw, 'recognition');
  return RecognitionRun(
    available: _bool(map['available'], 'available'),
    degraded: _bool(map['degraded'], 'degraded'),
    traceId: _nonEmpty(map['trace_id'], 'trace_id'),
    provider: _nonEmpty(map['provider'], 'provider'),
    model: _nonEmpty(map['model'], 'model'),
    promptVersion: _nonEmpty(map['prompt_version'], 'prompt_version'),
    confidenceThreshold: _unit(
      map['confidence_threshold'],
      'confidence_threshold',
    ),
    recognizedAt: _dateTime(map['recognized_at'], 'recognized_at'),
    failureKind: switch (map['failure_kind']) {
      null => null,
      final String s => s,
      _ => throw const PaperProtocolException(
        'invalid_response',
        'Invalid failure_kind',
      ),
    },
    warnings: _stringList(map['warnings'], 'warnings'),
  );
}

DiagnosisCause _cause(Object? raw) {
  final map = _map(raw, 'cause');
  final evidence = _nonEmpty(map['evidence'], 'evidence');
  if (evidence.length > maxDiagnosisEvidenceChars) {
    throw const PaperProtocolException(
      'invalid_response',
      'Diagnosis evidence exceeds length limit',
    );
  }
  final nodes = _stringList(map['node_ids'], 'node_ids');
  if (nodes.isEmpty || nodes.toSet().length != nodes.length) {
    throw const PaperProtocolException(
      'invalid_response',
      'Diagnosis cause must have unique non-empty node_ids',
    );
  }
  return DiagnosisCause(
    cause: _errorCause(map['cause']),
    confidence: _unit(map['confidence'], 'confidence'),
    evidence: evidence,
    nodeIds: nodes,
  );
}

PaperSource _paperSource(Object? raw) => switch (raw) {
  'exam' => PaperSource.exam,
  'homework' => PaperSource.homework,
  'practice' => PaperSource.practice,
  _ => throw PaperProtocolException('invalid_response', 'Unknown source: $raw'),
};

PaperMarkingStatus _markingStatus(Object? raw) => switch (raw) {
  'marked' => PaperMarkingStatus.marked,
  'unmarked' => PaperMarkingStatus.unmarked,
  'partial' => PaperMarkingStatus.partial,
  _ => throw PaperProtocolException(
    'invalid_response',
    'Unknown marking_status: $raw',
  ),
};

CaptureOrigin _origin(Object? raw) => switch (raw) {
  'camera' => CaptureOrigin.camera,
  'gallery' => CaptureOrigin.gallery,
  _ => throw PaperProtocolException('invalid_response', 'Unknown origin: $raw'),
};

RemotePaperStatus _paperStatus(Object? raw) => switch (raw) {
  'capturing' => RemotePaperStatus.capturing,
  'needs_confirmation' => RemotePaperStatus.needsConfirmation,
  'confirmed' => RemotePaperStatus.confirmed,
  _ => throw PaperProtocolException('invalid_response', 'Unknown status: $raw'),
};

FigureStatus _figureStatus(Object? raw) => switch (raw) {
  'ok' => FigureStatus.ok,
  'corrupted' => FigureStatus.corrupted,
  'missing_crop' => FigureStatus.missingCrop,
  _ => throw PaperProtocolException(
    'invalid_response',
    'Unknown figure status: $raw',
  ),
};

CandidateReviewState _reviewState(Object? raw) => switch (raw) {
  'ready_to_confirm' => CandidateReviewState.readyToConfirm,
  'needs_review' => CandidateReviewState.needsReview,
  'reviewed' => CandidateReviewState.reviewed,
  _ => throw PaperProtocolException(
    'invalid_response',
    'Unknown review_state: $raw',
  ),
};

Mark _teacherMark(Object? raw) => switch (raw) {
  'correct' => Mark.correct,
  'incorrect' => Mark.wrong,
  'unmarked' => Mark.unknown,
  _ => throw PaperProtocolException(
    'invalid_response',
    'Unknown teacher_mark: $raw',
  ),
};

DiagnosisErrorCause _errorCause(Object? raw) => switch (raw) {
  'concept_gap' => DiagnosisErrorCause.conceptGap,
  'model_not_acquired' => DiagnosisErrorCause.modelNotAcquired,
  'computation_slip' => DiagnosisErrorCause.computationSlip,
  'misreading' => DiagnosisErrorCause.misreading,
  'step_omission' => DiagnosisErrorCause.stepOmission,
  'time_pressure' => DiagnosisErrorCause.timePressure,
  _ => throw PaperProtocolException('invalid_response', 'Unknown cause: $raw'),
};

ExplanationDepth _depth(Object? raw) => switch (raw) {
  'concept_repair' => ExplanationDepth.conceptRepair,
  'model_application' => ExplanationDepth.modelApplication,
  'competition_method' => ExplanationDepth.competitionMethod,
  _ => throw PaperProtocolException('invalid_response', 'Unknown depth: $raw'),
};

JsonMap _map(Object? raw, String label) => raw is Map<String, Object?>
    ? raw
    : throw PaperProtocolException('invalid_response', '$label must be object');

List<Object?> _list(Object? raw, String label) => raw is List<Object?>
    ? raw
    : throw PaperProtocolException('invalid_response', '$label must be array');

String _string(Object? raw, String label) => raw is String
    ? raw
    : throw PaperProtocolException('invalid_response', '$label must be string');

String _nonEmpty(Object? raw, String label) {
  final value = _string(raw, label).trim();
  if (value.isEmpty) {
    throw PaperProtocolException(
      'invalid_response',
      '$label must be non-empty',
    );
  }
  return value;
}

List<String> _stringList(Object? raw, String label) =>
    _list(raw, label).map((e) => _nonEmpty(e, label)).toList(growable: false);

bool _bool(Object? raw, String label) => raw is bool
    ? raw
    : throw PaperProtocolException('invalid_response', '$label must be bool');

int _int(Object? raw, String label, {int? min, int? max}) {
  if (raw is! int) {
    throw PaperProtocolException('invalid_response', '$label must be int');
  }
  if ((min != null && raw < min) || (max != null && raw > max)) {
    throw PaperProtocolException('invalid_response', '$label out of range');
  }
  return raw;
}

double _unit(Object? raw, String label) {
  if (raw is! num) {
    throw PaperProtocolException('invalid_response', '$label must be num');
  }
  final value = raw.toDouble();
  if (!value.isFinite || value < 0.0 || value > 1.0) {
    throw PaperProtocolException('invalid_response', '$label out of [0, 1]');
  }
  return value;
}

DateTime _dateTime(Object? raw, String label) =>
    DateTime.tryParse(_nonEmpty(raw, label)) ??
    (throw PaperProtocolException('invalid_response', '$label invalid time'));
