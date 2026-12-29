import 'dart:convert';

import 'package:duvi_client/core/domain/study_plan.dart';
import 'package:duvi_client/features/byok/byok_client.dart';
import 'package:duvi_client/features/paper/instant_paper_report.dart';
import 'package:duvi_client/features/video/video_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

const _angle = <String, Object?>{
  'question_number': 1,
  'prompt': '在三角形 ABC 中，AD 平分 ∠BAC，求 BD : DC。',
  'student_step': '连接 BC 中点',
  'is_wrong': true,
  'root_cause': '误用中线',
  'correct_approach': '按邻边比分割对边',
  'knowledge_node': '内角平分线定理',
};

InstantPaperReport _report(List<Object?> items) =>
    InstantPaperReport.fromAnalysis(
      PaperSource.homework,
      AiPaperAnalysis.fromJson({
        'summary': '待核对',
        'weak_nodes': ['未经确认的标签'],
        'plan_advice': '已安排练习',
        'findings': items,
      }),
    );

void main() {
  test('known nodes require matching question evidence and real content', () {
    final catalog = initialVideoCatalog();
    final cases = [
      (StudyTask.repair.nodeId!, 'AD 是角平分线。', PaperLesson.bisector),
      ('angle-bisector-theorem', r'AD 平分 \angle BAC。', PaperLesson.bisector),
      ('内角平分线定理', 'AD 平分 ∠BAC。', PaperLesson.bisector),
      ('plane-vector-dot-product-and-unit', '求两个向量的数量积。', PaperLesson.vectors),
      (StudyTask.review.nodeId!, r'已知 \vec a=(1,2)。', PaperLesson.vectors),
      ('向量坐标运算', '已知向量 a、b，求 a + b。', PaperLesson.vectors),
      ('整式乘法', '多项式 (x+1)(x+2) 展开。', PaperLesson.polynomials),
      ('因式分解', '分解因式 x²-1。', PaperLesson.polynomials),
      ('分式方程', '求解分式方程 x/(x-1)=2。', PaperLesson.fractions),
      ('分式增根检验', '代入检验增根。', PaperLesson.fractions),
    ];
    for (final (node, prompt, lesson) in cases) {
      final draft = _report([
        {..._angle, 'knowledge_node': node, 'prompt': prompt},
      ]);
      final item = draft.findings.single;
      expect(item.lesson, lesson, reason: node);
      expect(
        catalog.singleWhere((entry) => entry.id == lesson.name).exercises,
        isNotEmpty,
      );
      expect(draft.needsRepair, isFalse);
      expect(draft.weakNodes, isEmpty);
      final reviewed = draft.review(item, PaperReviewDecision.keep);
      expect(reviewed.needsRepair, lesson == PaperLesson.bisector);
      expect(reviewed.weakNodes, [node]);
      final paper = reviewed.toStudyPaper();
      expect(paper.remoteNeedsRepair, lesson == PaperLesson.bisector);
      expect(paper.entries.single.mark, Mark.unknown);
    }
  });

  test('unsupported, ambiguous and conflicting topics never pick a lesson', () {
    for (final (node, prompt) in [
      ('内角平分线定理', '求向量 a 的模长。'),
      ('math.unknown', '已知角平分线 AD。'),
      ('内角平分线定理', '用平面向量证明角平分线定理。'),
      ('内角平分线定理', '外角平分线 AD 与 BC 的延长线交于 D。'),
      ('内角平分线定理', 'AD bisects line segment BC.'),
      ('向量', 'Find an eigenvector of A.'),
      ('平面向量坐标运算', '已知空间向量 a=(1,2,3)。'),
      ('无理分式', '判断分式是否有理。'),
      ('向量和角平分线', '向量的坐标相加。'),
      ('分式方程', '求三角形的面积。'),
      ('圆周角', '圆上一点 P。'),
    ]) {
      final draft = _report([
        {..._angle, 'knowledge_node': node, 'prompt': prompt},
      ]);
      final item = draft.findings.single;
      expect(item.lesson, isNull, reason: prompt);
      final report = draft.review(item, PaperReviewDecision.keep);
      expect(report.needsRepair, isFalse);
      expect(report.toStudyPaper().remoteNeedsRepair, isFalse);
    }
  });

  test('all correct or all excluded cannot change the study day', () {
    final correct = _report([
      {..._angle, 'is_wrong': false},
    ]);
    expect(correct.findings.single.lesson, isNull);
    expect(correct.canConfirm, isFalse);
    expect(
      () => correct.review(correct.findings.single, PaperReviewDecision.keep),
      throwsArgumentError,
    );
    final draft = _report([_angle]);
    final excluded = draft.review(
      draft.findings.single,
      PaperReviewDecision.exclude,
    );
    expect(excluded.pending, 0);
    expect(excluded.canConfirm, isFalse);
    expect(excluded.weakNodes, isEmpty);
    expect(() => excluded.toStudyPaper(), throwsStateError);
  });

  test(
    'decision changes recompute unique weak topics from the current list',
    () {
      final draft = _report([
        _angle,
        {..._angle, 'question_number': '2'},
      ]);
      final first = draft.review(
        draft.findings.first,
        PaperReviewDecision.keep,
      );
      expect(first.pending, 1);
      expect(first.canConfirm, isFalse);
      final both = first.review(draft.findings.last, PaperReviewDecision.keep);
      expect(both.weakNodes, ['内角平分线定理']);
      expect(both.canConfirm, isTrue);
      final edited = both.review(
        draft.findings.first,
        PaperReviewDecision.exclude,
      );
      expect(edited.retained.single.questionNumber, '2');
      expect(edited.forSession().findings.single.questionNumber, '2');
      expect(edited.forSession().summary, isNot(edited.summary));
      expect(edited.toStudyPaper().entries, hasLength(1));
      expect(draft.decisions, isEmpty);
    },
  );

  test('strict model boundary rejects duplicate numbers and unsafe shapes', () {
    for (final items in [
      [
        _angle,
        {..._angle, 'question_number': ' 1 '},
      ],
      [
        {..._angle, 'question_number': -1},
      ],
      [
        {..._angle, 'is_wrong': 'true'},
      ],
      [
        {..._angle, 'prompt': 'x' * 1501},
      ],
      [
        {..._angle, 'knowledge_node': 'x' * 121},
      ],
      [
        {..._angle, 'extra_field': 1},
      ],
      [
        for (var i = 1; i <= 41; i++) {..._angle, 'question_number': i},
      ],
    ]) {
      expect(() => _report(items), throwsFormatException);
    }
  });

  test('only a single complete model object can be reviewed', () {
    final raw = jsonEncode({
      'summary': '完成',
      'weak_nodes': <String>[],
      'plan_advice': '无需调整',
      'findings': [
        {
          ..._angle,
          'is_wrong': false,
          'root_cause': '',
          'correct_approach': '',
        },
      ],
    });
    expect(AiPaperAnalysis.parse(raw).findings.single.isWrong, isFalse);
    final fenced = '```json\n$raw\n```';
    expect(AiPaperAnalysis.parse(fenced).findings.single.isWrong, isFalse);
    for (final broken in [
      '[$raw]',
      '$raw$raw',
      '$fenced$fenced',
      'prose $raw',
      '{}',
    ]) {
      expect(() => AiPaperAnalysis.parse(broken), throwsFormatException);
    }
  });
}
