import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../../l10n/guide_format_zh.dart';

typedef Criterion = ({String text, int points});
typedef Problem = ({
  String prompt,
  String key,
  int maximum,
  List<Criterion> rubric,
});

const paperPoints = [
  5,
  5,
  5,
  5,
  5,
  5,
  5,
  5,
  6,
  6,
  6,
  5,
  5,
  5,
  13,
  15,
  15,
  17,
  17,
];
const byteLimit = 4 * 1024 * 1024;

List<Problem> decodeGuide(Uint8List bytes) {
  if (bytes.length > byteLimit) throw const FormatException();
  final archive = ZipDecoder().decodeBytes(bytes);
  final doc = archive.findFile('word/document.xml');
  if (doc == null || doc.size > byteLimit || archive.length > 200) {
    throw const FormatException();
  }
  final xml = utf8.decode(doc.content);
  if (xml.length > byteLimit || xml.contains('<!DOCTYPE')) {
    throw const FormatException();
  }
  final paragraphs = XmlDocument.parse(xml)
      .findAllElements('w:p')
      .map(
        (p) => p.findAllElements('w:t').map((s) => s.innerText).join().trim(),
      )
      .where((s) => s.isNotEmpty)
      .toList();
  return parseGuide(paragraphs);
}

List<Problem> parseGuide(List<String> paragraphs) {
  final starts = <int>[];
  for (final (i, p) in paragraphs.indexed) {
    if (p.startsWith('${starts.length + 1}.')) starts.add(i);
    if (starts.length == 19) break;
  }
  if (starts.length != 19) throw const FormatException();
  final answers = paragraphs.indexWhere(
    (p) => p.contains('2025'),
    starts.last + 1,
  );
  if (answers < 0) throw const FormatException();
  starts.add(answers);
  final prompts = List.generate(
    19,
    (i) => paragraphs
        .sublist(starts[i], starts[i + 1])
        .takeWhile((p) => !RegExp(GuideFormat.section).hasMatch(p))
        .join('\n'),
  );
  final keys = <String>[];
  var cursor = answers;
  for (final n in [8, 3, 3]) {
    final start = paragraphs.indexOf(GuideFormat.answer, cursor);
    if (start < 0 || start + n >= paragraphs.length) {
      throw const FormatException();
    }
    keys.addAll(paragraphs.sublist(start + 1, start + n + 1));
    cursor = start + n + 1;
  }
  if (keys.take(11).any((k) => !RegExp(r'^[A-D]{1,4}$').hasMatch(k))) {
    throw const FormatException();
  }
  final blocks = <int>[];
  for (int i = 15; i <= 19; i++) {
    final start = paragraphs.indexWhere(
      (p) => p.startsWith('${GuideFormat.block}$i '),
      cursor,
    );
    if (start < 0) throw const FormatException();
    blocks.add(start);
    cursor = start + 1;
  }
  final end = paragraphs.indexWhere(
    (p) => p.startsWith(GuideFormat.rubric),
    cursor,
  );
  if (end < 0) throw const FormatException();
  blocks.add(end);
  final rubrics = <List<Criterion>>[for (var i = 0; i < 14; i++) []];
  cursor = end;
  for (var i = 0; i < 5; i++) {
    keys.add(paragraphs.sublist(blocks[i] + 1, blocks[i + 1]).join('\n'));
    final header = paragraphs.indexWhere(
      (p) => p.startsWith('${15 + i} '),
      cursor,
    );
    if (header < 0) throw const FormatException();
    cursor = header + 4;
    final rubric = <Criterion>[];
    var sum = 0;
    while (sum < paperPoints[14 + i] && cursor + 2 < paragraphs.length) {
      final m = RegExp(GuideFormat.points).firstMatch(paragraphs[cursor + 2]);
      if (m == null) throw const FormatException();
      final points = int.parse(m[1]!);
      sum += points;
      rubric.add((
        text: '${paragraphs[cursor]}  ${paragraphs[cursor + 1]}',
        points: points,
      ));
      cursor += 3;
    }
    if (sum != paperPoints[14 + i]) throw const FormatException();
    rubrics.add(rubric);
  }
  return List.generate(
    19,
    (i) => (
      prompt: prompts[i],
      key: keys[i],
      maximum: paperPoints[i],
      rubric: rubrics[i],
    ),
  );
}

String normalize(String value) =>
    value.toUpperCase().replaceAll(RegExp(GuideFormat.separator), '');
int objective(String input, Problem problem) {
  if (problem.rubric.isNotEmpty || input.trim().isEmpty) return 0;
  final value = normalize(input);
  final key = normalize(problem.key);
  if (key == value) return problem.maximum;
  if (problem.maximum == 6 &&
      value.length == key.length &&
      value.split('').toSet().containsAll(key.split(''))) {
    return 6;
  }
  return 0;
}

bool partial(String input, Problem p) {
  final s = normalize(input);
  return p.maximum == 6 &&
      s.isNotEmpty &&
      s.length < p.key.length &&
      s.split('').toSet().length == s.length &&
      s.split('').every(p.key.contains);
}
