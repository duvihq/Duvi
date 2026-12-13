import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:http/http.dart' as http;

import '../../core/domain/study_plan.dart';
import 'live_diagnosis_models.dart';
import 'live_paper_json.dart';
import 'live_paper_models.dart';
import 'live_paper_ports.dart';

const _standardTimeout = Duration(seconds: 15);
const _modelTimeout = Duration(seconds: 45);

Future<http.Response> _send(
  http.Client client,
  http.Request request,
  Duration timeout,
) async {
  request.followRedirects = false;
  try {
    return await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(timeout);
  } on TimeoutException {
    throw const PaperProtocolException('timeout', 'Request timed out');
  } on Exception {
    throw const PaperProtocolException(
      'network_error',
      'Network request failed',
    );
  }
}

Object? _decodeJson(http.Response response) {
  try {
    return jsonDecode(utf8.decode(response.bodyBytes));
  } on FormatException {
    throw const PaperProtocolException(
      'invalid_response',
      'Server returned malformed JSON',
    );
  }
}

Never _throwHttpError(http.Response response) {
  final status = response.statusCode;
  if (status == 401) {
    throw const PaperProtocolException(
      'authentication_required',
      'Student authentication required',
      statusCode: 401,
    );
  }
  Object? decoded;
  try {
    decoded = jsonDecode(utf8.decode(response.bodyBytes));
  } on FormatException {
    decoded = null;
  }
  final detail = decoded is Map<String, Object?> ? decoded['detail'] : null;
  if (detail is Map<String, Object?>) {
    final code = detail['code'] is String
        ? detail['code']! as String
        : _defaultCode(status);
    final message = detail['message'] is String
        ? detail['message']! as String
        : code;
    final rawUnreviewed = detail['unreviewed_candidate_ids'];
    final unreviewed = rawUnreviewed is List<Object?>
        ? rawUnreviewed.whereType<String>().toList(growable: false)
        : const <String>[];
    throw PaperProtocolException(
      code,
      message,
      statusCode: status,
      unreviewedCandidateIds: unreviewed,
    );
  }
  if (detail is String && detail.isNotEmpty) {
    final code = status == 403 && detail == 'paper_consent_required'
        ? 'paper_consent_required'
        : _defaultCode(status);
    throw PaperProtocolException(code, detail, statusCode: status);
  }
  throw PaperProtocolException(
    _defaultCode(status),
    'Request failed with status $status',
    statusCode: status,
  );
}

String _defaultCode(int status) => switch (status) {
  403 => 'forbidden',
  404 => 'not_found',
  409 => 'conflict',
  413 => 'payload_too_large',
  415 => 'unsupported_media_type',
  422 => 'validation_error',
  503 => 'service_unavailable',
  _ => 'server_error',
};

final class HttpPaperCapturePort implements PaperCapturePort {
  const HttpPaperCapturePort(this.client, this.origin, this.accessToken);

  final http.Client client;
  final Uri origin;
  final String accessToken;

  Future<http.Response> _jsonRequest(
    String method,
    String path, {
    JsonMap? body,
    Map<String, String>? query,
    Duration timeout = _standardTimeout,
  }) async {
    final base = origin.resolve('/v1/papers$path');
    final uri = query == null ? base : base.replace(queryParameters: query);
    final request = http.Request(method, uri);
    request.headers['Authorization'] = 'Bearer $accessToken';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _send(client, request, timeout);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    _throwHttpError(response);
  }

  @override
  Future<RemotePaper> createPaper({
    required PaperSource source,
    required PaperMarkingStatus markingStatus,
    required String device,
    required DateTime capturedAt,
  }) async {
    final response = await _jsonRequest(
      'POST',
      '',
      body: {
        'source': source.name,
        'marking_status': markingStatus.wireValue,
        'device': device,
        'captured_at': capturedAt.toUtc().toIso8601String(),
      },
    );
    return parseRemotePaper(_decodeJson(response));
  }

  @override
  Future<RemotePaper> uploadPage({
    required String paperId,
    required int pageNumber,
    required CaptureOrigin origin,
    required String contentType,
    required Uint8List bytes,
    required String device,
    required DateTime capturedAt,
  }) async {
    final base = this.origin.resolve(
      '/v1/papers/${Uri.encodeComponent(paperId)}/pages/$pageNumber',
    );
    final uri = base.replace(
      queryParameters: {
        'origin': origin.wireValue,
        'device': device,
        'captured_at': capturedAt.toUtc().toIso8601String(),
      },
    );
    final request = http.Request('PUT', uri)
      ..headers['Authorization'] = 'Bearer $accessToken'
      ..headers['Content-Type'] = contentType
      ..bodyBytes = bytes;
    final response = await _send(client, request, _modelTimeout);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return parseRemotePaper(_decodeJson(response));
    }
    _throwHttpError(response);
  }

  @override
  Future<RemotePaper> recognizePaper(String paperId) async {
    final response = await _jsonRequest(
      'POST',
      '/${Uri.encodeComponent(paperId)}/recognize',
      timeout: _modelTimeout,
    );
    return parseRemotePaper(_decodeJson(response));
  }

  @override
  Future<RemotePaper> updateMetadata({
    required String paperId,
    PaperSource? source,
    PaperMarkingStatus? markingStatus,
  }) async {
    final body = <String, Object?>{
      if (source != null) 'source': source.name,
      if (markingStatus != null) 'marking_status': markingStatus.wireValue,
    };
    final response = await _jsonRequest(
      'PATCH',
      '/${Uri.encodeComponent(paperId)}',
      body: body,
    );
    return parseRemotePaper(_decodeJson(response));
  }

  @override
  Future<RemotePaper> editCandidate({
    required String paperId,
    required String candidateId,
    String? printedText,
    String? formulaLatex,
    String? studentHandwritingLatex,
    Mark? teacherMark,
  }) async {
    final body = <String, Object?>{
      'printed_text': ?printedText,
      'formula_latex': ?formulaLatex,
      'student_handwriting_latex': ?studentHandwritingLatex,
      if (teacherMark != null)
        'teacher_mark': teacherMarkWireValue(teacherMark),
    };
    final response = await _jsonRequest(
      'PATCH',
      '/${Uri.encodeComponent(paperId)}/candidates/${Uri.encodeComponent(candidateId)}',
      body: body,
    );
    return parseRemotePaper(_decodeJson(response));
  }

  @override
  Future<RemotePaper> addCandidate({
    required String paperId,
    required String questionNumber,
    required int pageNumber,
    required String printedText,
    required String formulaLatex,
    required String studentHandwritingLatex,
    required Mark teacherMark,
  }) async {
    final response = await _jsonRequest(
      'POST',
      '/${Uri.encodeComponent(paperId)}/candidates',
      body: {
        'question_number': questionNumber,
        'page_number': pageNumber,
        'printed_text': printedText,
        'formula_latex': formulaLatex,
        'student_handwriting_latex': studentHandwritingLatex,
        'teacher_mark': teacherMarkWireValue(teacherMark),
      },
    );
    return parseRemotePaper(_decodeJson(response));
  }

  @override
  Future<RemotePaper> removeCandidate({
    required String paperId,
    required String candidateId,
  }) async {
    final response = await _jsonRequest(
      'DELETE',
      '/${Uri.encodeComponent(paperId)}/candidates/${Uri.encodeComponent(candidateId)}',
    );
    return parseRemotePaper(_decodeJson(response));
  }

  @override
  Future<RemotePaper> confirmPaper({
    required String paperId,
    required Set<String> reviewedCandidateIds,
    PaperSource? source,
  }) async {
    final response = await _jsonRequest(
      'POST',
      '/${Uri.encodeComponent(paperId)}/confirm',
      body: {
        'reviewed_candidate_ids': reviewedCandidateIds.toList(growable: false),
        if (source != null) 'source': source.name,
      },
    );
    return parseRemotePaper(_decodeJson(response));
  }

  @override
  Future<SignedPaperAsset> signAsset({
    required String paperId,
    required LogicalAsset asset,
  }) async {
    final response = await _jsonRequest(
      'GET',
      '/${Uri.encodeComponent(paperId)}/assets/sign',
      query: {'asset_key': asset.assetKey, 'version': asset.version.toString()},
    );
    return parseSignedAsset(_decodeJson(response));
  }
}

final class HttpAttemptDiagnosisPort implements AttemptDiagnosisPort {
  const HttpAttemptDiagnosisPort(this.client, this.origin, this.accessToken);

  final http.Client client;
  final Uri origin;
  final String accessToken;

  @override
  Future<AttemptDiagnosis> diagnoseAttempt({
    required String paperId,
    required String candidateId,
    required String questionLatex,
    required String studentStepLatex,
    required Mark teacherMark,
    required List<String> nodeIds,
  }) async {
    final uri = origin.replace(
      pathSegments: [
        'v1',
        'diagnosis',
        'papers',
        paperId,
        'candidates',
        candidateId,
      ],
    );
    final request = http.Request('POST', uri)
      ..headers['Authorization'] = 'Bearer $accessToken'
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({'node_ids': nodeIds});
    final response = await _send(client, request, _modelTimeout);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      final data = _decodeJson(response);
      if (data is! JsonMap ||
          data['paper_id'] != paperId ||
          data['candidate_id'] != candidateId ||
          data['item_id'] != '$paperId:$candidateId' ||
          data['question_latex'] != questionLatex ||
          data['student_step_latex'] != studentStepLatex ||
          data['teacher_mark'] != teacherMarkWireValue(teacherMark) ||
          !listEquals(
            data['node_ids'] is List ? data['node_ids'] as List<Object?> : null,
            nodeIds,
          )) {
        throw const PaperProtocolException(
          'invalid_response',
          'Diagnosis does not match the confirmed candidate',
        );
      }
      return parseAttemptDiagnosis(data);
    }
    _throwHttpError(response);
  }
}
