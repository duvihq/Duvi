import 'dart:convert';
import 'dart:io';

import 'package:duvi_client/features/concepts/concept_notes.dart';
import 'package:duvi_client/features/concepts/concept_search.dart';
import 'package:flutter_test/flutter_test.dart';

List<Map<String, Object?>> _fixture(String path) {
  final data = jsonDecode(File('../../$path').readAsStringSync());
  return (data as List<Object?>).cast<Map<String, Object?>>();
}

void main() {
  test('pin identities, versions, aliases and edges to the Chinese seed', () {
    final seed = _fixture('knowledge/wiki/zh-cn.seed.json');
    expect(conceptNotes, hasLength(seed.length));
    expect(conceptNotes.map((n) => n.nodeId).toSet(), hasLength(seed.length));
    for (final entry in seed) {
      final note = noteForSlug(entry['slug']! as String)!;
      expect(note.nodeId, entry['knowledge_node_id']);
      expect(noteForNode(note.nodeId), same(note));
      expect(note.version, entry['version']);
      expect(note.title, entry['title']);
      expect(note.aliases, entry['aliases']);
      expect(note.prerequisites, entry['prerequisites']);
      expect(note.path, '/concepts/${note.slug}');
      expect(note.choices.map((choice) => choice.label).toSet(), hasLength(3));
      expect(note.correct, inInclusiveRange(0, note.choices.length - 1));
      expect(
        note.choices.map((choice) => choice.feedback).toSet(),
        hasLength(3),
      );
      expect(note.example, isNotEmpty);
      expect(note.principle, isNotEmpty);
      expect(note.question, isNotEmpty);
      void checkGraph(ConceptNote current, Set<String> path) {
        expect(path, isNot(contains(current.nodeId)), reason: current.nodeId);
        for (final id in current.prerequisites) {
          checkGraph(noteForNode(id)!, {...path, current.nodeId});
        }
      }

      checkGraph(note, {});
    }
  });

  test(
    'titles, exact identities and every alias rank the right card first',
    () {
      for (final entry in conceptNotes) {
        for (final term in [
          entry.title,
          entry.slug,
          entry.nodeId,
          ...entry.aliases,
        ]) {
          final matches = searchConcepts('  ${term.toUpperCase()}  ');
          expect(matches.first.note, same(entry), reason: term);
          expect(matches.first.kind, isNot(MatchKind.related));
          expect(matches.map((m) => m.note).toSet(), hasLength(matches.length));
        }
      }
      expect(noteForNode('math.geometry.angle_bisector'), isNull);
      expect(noteForSlug('missing'), isNull);
    },
  );

  test(
    'known lexical recall examples keep every relevant card in the first three',
    () {
      final queries = _fixture('evals/wiki-recall.zh-cn.v1.json');
      for (final row in queries) {
        final query = row['query']! as String;
        final slugs = searchConcepts(query).map((r) => r.note.slug);
        final expected = (row['relevant']! as List<Object?>).cast<String>();
        expect(slugs.take(3), containsAll(expected), reason: query);
        expect(searchConcepts(query).map((r) => r.note.slug), slugs);
      }
    },
  );

  test(
    'explain lexical suggestions and leave unrelated questions unmatched',
    () {
      final typo = searchConcepts('一元一次方成').first;
      expect(typo.kind, MatchKind.related);
      expect(typo.note.slug, 'math-linear-equations');
      expect(typo.term, contains('一元'));
      expect(searchConcepts('移项时').first.kind, MatchKind.explanation);
      expect(searchConcepts('纵 截 距').first.kind, MatchKind.alias);
      expect(
        searchConcepts('角平分线').first.note.nodeId,
        'math.geometry.angle_bisectors',
      );
      expect(searchConcepts('  '), hasLength(conceptNotes.length));
      for (final query in [
        '？！',
        '圆锥体积怎么算',
        '英语过去完成时',
        '光合作用的原料',
        '火星探测器',
        'ax' * maxQueryLength,
        '1' * 100000,
      ]) {
        expect(searchConcepts(query), isEmpty);
      }
    },
  );

  test(
    'student wording connects to a matching lesson before a practice attempt',
    () {
      const queries = {
        '移项时为什么要变号': 'math-linear-equations',
        '负数减负数怎么算': 'math-signed-numbers',
        '括号外的数要乘里面每一项吗': 'math-distribution',
        '直线的斜率和截距': 'math-linear-functions',
        '两个未知数怎么用消元法解': 'math-equation-systems',
        '已知两条直角边求斜边': 'math-pythagorean-theorem',
        '角平分线上的点到两边的垂线段一样长吗': 'math-angle-bisectors',
        '两个三角形对应角相等，边长有什么关系': 'math-triangle-similarity',
        '有个特别大的数会把平均值拉高，能看中间那个数吗': 'math-mean-median',
        '掷一颗均匀骰子，点数大于4的可能性有多大': 'math-basic-probability',
      };
      for (final MapEntry(key: query, value: slug) in queries.entries) {
        expect(searchConcepts(query).first.note.slug, slug, reason: query);
      }
    },
  );
}
