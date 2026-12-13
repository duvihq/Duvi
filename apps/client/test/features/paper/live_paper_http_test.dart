import 'dart:convert';
import 'dart:typed_data';

import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/paper/live_diagnosis_models.dart';
import 'package:duvi_client/features/paper/live_paper_http.dart';
import 'package:duvi_client/features/paper/live_paper_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

final _now = DateTime.utc(2026, 12, 13, 9, 15);
final _png = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x01,
  0x02,
]);

http.Response _jsonResponse(Object body, [int status = 200]) =>
    http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: const {'content-type': 'application/json; charset=utf-8'},
    );

Map<String, Object?> _paperJson({
  String status = 'capturing',
  bool ready = false,
  List<Map<String, Object?>> pages = const [],
  List<Map<String, Object?>> candidates = const [],
  Map<String, Object?>? recognition,
}) => {
  'paper_id': 'paper-42',
  'version': 1,
  'source': 'homework',
  'marking_status': 'marked',
  'device': 'ios',
  'captured_at': _now.toIso8601String(),
  'status': status,
  'is_ready_for_diagnosis': ready,
  'pages': pages,
  'candidates': candidates,
  'recognition': recognition,
  'confirmed_at': ready ? _now.toIso8601String() : null,
  'updated_at': _now.toIso8601String(),
};

Map<String, Object?> _candidateJson({
  String id = 'cand-1',
  String reviewState = 'needs_review',
}) => {
  'candidate_id': id,
  'question_number': '1',
  'page_number': 1,
  'printed_text': '三角形 ABC 中 AD 平分角 BAC',
  'formula_latex': r'AB=3, AC=5',
  'student_handwriting_latex': '取中点 D，BD:DC=1:1',
  'teacher_mark': 'incorrect',
  'figures': [
    {
      'figure_id': 'fig-1',
      'page_number': 1,
      'asset': {'asset_key': 'papers/paper-42/fig-1.png', 'version': 1},
      'bbox': {'x': 0.1, 'y': 0.2, 'width': 0.4, 'height': 0.4},
      'description': 'Triangle ABC',
      'status': 'ok',
      'confidence': 0.92,
    },
  ],
  'figure_asset_keys': [
    {'asset_key': 'papers/paper-42/fig-1.png', 'version': 1},
  ],
  'confidence': 0.72,
  'formula_confidence': 0.90,
  'handwriting_confidence': 0.72,
  'review_state': reviewState,
  'review_reasons': reviewState == 'needs_review' ? ['low_confidence'] : [],
  'original_formula_latex': r'AB=3, AC=5',
  'original_student_handwriting_latex': '取中点 D，BD:DC=1:1',
  'is_edited': false,
};

void main() {
  test(
    'HttpPaperCapturePort speaks exact #29/#30 /v1/papers wire contracts',
    () async {
      final seen = <String>[];
      final client = MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer secret-token');
        expect(request.followRedirects, isFalse);
        seen.add('${request.method} ${request.url.path}');
        switch ((request.method, request.url.path)) {
          case ('POST', '/v1/papers'):
            expect(jsonDecode(request.body), {
              'source': 'homework',
              'marking_status': 'marked',
              'device': 'ios',
              'captured_at': _now.toIso8601String(),
            });
            return _jsonResponse(_paperJson(), 201);
          case ('PUT', '/v1/papers/paper-42/pages/1'):
            expect(request.headers['content-type'], 'image/png');
            expect(request.url.queryParameters['origin'], 'camera');
            expect(request.url.queryParameters['device'], 'ios');
            expect(request.bodyBytes, _png);
            return _jsonResponse(_paperJson());
          case ('POST', '/v1/papers/paper-42/recognize'):
            return _jsonResponse(
              _paperJson(
                status: 'needs_confirmation',
                candidates: [_candidateJson()],
                recognition: {
                  'available': true,
                  'degraded': false,
                  'trace_id': 'trace-xyz',
                  'provider': 'bailian',
                  'model': 'qwen-vl',
                  'prompt_version': 'paper-recognition.v1',
                  'confidence_threshold': 0.85,
                  'recognized_at': _now.toIso8601String(),
                  'failure_kind': null,
                  'warnings': const <String>[],
                },
              ),
            );
          case ('PATCH', '/v1/papers/paper-42/candidates/cand-1'):
            expect(jsonDecode(request.body), {
              'student_handwriting_latex': '修正后步骤',
              'teacher_mark': 'incorrect',
            });
            return _jsonResponse(
              _paperJson(
                status: 'needs_confirmation',
                candidates: [_candidateJson(reviewState: 'reviewed')],
              ),
            );
          case ('POST', '/v1/papers/paper-42/confirm'):
            expect(jsonDecode(request.body), {
              'reviewed_candidate_ids': ['cand-1'],
              'source': 'exam',
            });
            return _jsonResponse(
              _paperJson(
                status: 'confirmed',
                ready: true,
                candidates: [_candidateJson(reviewState: 'reviewed')],
              ),
            );
          case ('GET', '/v1/papers/paper-42/assets/sign'):
            expect(
              request.url.queryParameters['asset_key'],
              'papers/paper-42/fig-1.png',
            );
            expect(request.url.queryParameters['version'], '1');
            return _jsonResponse({
              'asset_key': 'papers/paper-42/fig-1.png',
              'version': 1,
              'read_url': 'https://cdn.example.org/fig-1.png?sig=abc',
              'expires_in_seconds': 180,
            });
          default:
            fail('Unexpected request ${request.method} ${request.url}');
        }
      });

      final port = HttpPaperCapturePort(
        client,
        Uri.https('api.example.org'),
        'secret-token',
      );
      final created = await port.createPaper(
        source: PaperSource.homework,
        markingStatus: PaperMarkingStatus.marked,
        device: 'ios',
        capturedAt: _now,
      );
      expect(created.paperId, 'paper-42');

      await port.uploadPage(
        paperId: 'paper-42',
        pageNumber: 1,
        origin: CaptureOrigin.camera,
        contentType: 'image/png',
        bytes: _png,
        device: 'ios',
        capturedAt: _now,
      );

      final recognized = await port.recognizePaper('paper-42');
      expect(recognized.status, RemotePaperStatus.needsConfirmation);
      expect(recognized.recognition?.traceId, 'trace-xyz');

      final edited = await port.editCandidate(
        paperId: 'paper-42',
        candidateId: 'cand-1',
        studentHandwritingLatex: '修正后步骤',
        teacherMark: Mark.wrong,
      );
      expect(
        edited.candidates.single.reviewState,
        CandidateReviewState.reviewed,
      );

      final confirmed = await port.confirmPaper(
        paperId: 'paper-42',
        reviewedCandidateIds: const {'cand-1'},
        source: PaperSource.exam,
      );
      expect(confirmed.isReadyForDiagnosis, isTrue);

      final signed = await port.signAsset(
        paperId: 'paper-42',
        asset: const LogicalAsset(
          assetKey: 'papers/paper-42/fig-1.png',
          version: 1,
        ),
      );
      expect(signed.readUrl.host, 'cdn.example.org');
      expect(seen.length, 6);
    },
  );

  test(
    'HttpAttemptDiagnosisPort posts /v1/diagnosis/attempts and maps errors',
    () async {
      final client = MockClient((request) async {
        expect(request.headers['authorization'], 'Bearer token-1');
        if (request.url.path == '/v1/diagnosis/attempts') {
          final body = jsonDecode(request.body) as Map<String, Object?>;
          if (body['item_id'] == 'unauthorized') {
            return http.Response('{"detail":"authentication_required"}', 401);
          }
          if (body['item_id'] == 'no-consent') {
            return http.Response('{"detail":"paper_consent_required"}', 403);
          }
          expect(body['teacher_mark'], 'incorrect');
          expect(body['node_ids'], ['math.geometry.angle_bisector']);
          return _jsonResponse({
            'available': true,
            'causes': [
              {
                'cause': 'model_not_acquired',
                'confidence': 0.91,
                'evidence': '取 BC 中点 D',
                'node_ids': ['math.geometry.angle_bisector'],
              },
            ],
            'depth': 'model_application',
            'depth_reason': 'Prerequisites hold.',
          });
        }
        fail('Unexpected path ${request.url.path}');
      });

      final port = HttpAttemptDiagnosisPort(
        client,
        Uri.https('api.example.org'),
        'token-1',
      );
      final result = await port.diagnoseAttempt(
        itemId: 'paper-42:cand-1',
        questionLatex: 'AD 平分角 BAC',
        studentStepLatex: '取 BC 中点 D',
        teacherMark: Mark.wrong,
        nodeIds: const ['math.geometry.angle_bisector'],
      );
      expect(result.available, isTrue);
      expect(result.causes.single.cause, DiagnosisErrorCause.modelNotAcquired);
      expect(result.depth, ExplanationDepth.modelApplication);

      await expectLater(
        port.diagnoseAttempt(
          itemId: 'unauthorized',
          questionLatex: 'q',
          studentStepLatex: 's',
          teacherMark: Mark.wrong,
          nodeIds: const ['math.geometry.angle_bisector'],
        ),
        throwsA(
          isA<PaperProtocolException>().having(
            (e) => e.code,
            'code',
            'authentication_required',
          ),
        ),
      );
      await expectLater(
        port.diagnoseAttempt(
          itemId: 'no-consent',
          questionLatex: 'q',
          studentStepLatex: 's',
          teacherMark: Mark.wrong,
          nodeIds: const ['math.geometry.angle_bisector'],
        ),
        throwsA(
          isA<PaperProtocolException>().having(
            (e) => e.code,
            'code',
            'paper_consent_required',
          ),
        ),
      );
    },
  );

  test(
    'HttpPaperCapturePort preserves 409 unreviewed IDs and 503 storage code',
    () async {
      final client = MockClient((request) async {
        if (request.url.path.endsWith('/confirm')) {
          return http.Response(
            jsonEncode({
              'detail': {
                'code': 'confirmation_review_required',
                'message': 'Review required',
                'unreviewed_candidate_ids': ['cand-18'],
              },
            }),
            409,
          );
        }
        return http.Response(
          jsonEncode({
            'detail': {
              'code': 'paper_storage_unavailable',
              'message': 'Storage not configured',
            },
          }),
          503,
        );
      });
      final port = HttpPaperCapturePort(
        client,
        Uri.https('api.example.org'),
        'token-1',
      );
      await expectLater(
        port.confirmPaper(paperId: 'p1', reviewedCandidateIds: const {}),
        throwsA(
          isA<PaperProtocolException>()
              .having((e) => e.code, 'code', 'confirmation_review_required')
              .having((e) => e.unreviewedCandidateIds, 'ids', ['cand-18']),
        ),
      );
      await expectLater(
        port.recognizePaper('p1'),
        throwsA(
          isA<PaperProtocolException>().having(
            (e) => e.code,
            'code',
            'paper_storage_unavailable',
          ),
        ),
      );
    },
  );
}
