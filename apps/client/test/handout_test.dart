import 'dart:typed_data';

import 'package:duvi_client/features/reference/handout.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final paragraphs = [
    for (var i = 1; i <= 19; i++) '$i. Sample',
    '2025',
    for (final count in [8, 3, 3]) ...[
      '答案',
      for (var i = 0; i < count; i++) 'A',
    ],
    for (var i = 15; i <= 19; i++) ...['【$i reference】', 'Answer'],
    '四、',
    for (var i = 15; i <= 19; i++) ...[
      '$i rubric',
      'step',
      'description',
      'points',
      'A',
      'first',
      '约 3 分',
      'B',
      'second',
      '约 ${paperPoints[i - 1] - 3} 分',
    ],
  ];
  test('handout requires all 19 questions and matching rubric totals', () {
    final items = parseGuide(paragraphs);
    expect(items.length, 19);
    expect(items.fold<int>(0, (sum, item) => sum + item.maximum), 150);
    expect(items.last.rubric.length, 2);
    expect(
      () => parseGuide(paragraphs.sublist(0, paragraphs.length - 1)),
      throwsFormatException,
    );
    expect(() => decodeGuide(Uint8List(byteLimit + 1)), throwsFormatException);
    expect(objective(items.last.key, items.last), 0);
  });
  test(
    'multi-select is order independent, with no credit for wrong options',
    () {
      const p = (
        prompt: 'Select',
        key: 'ACD',
        maximum: 6,
        rubric: <Criterion>[],
      );
      expect(objective('d, c, a', p), 6);
      expect(objective('ABC', p), 0);
      expect(partial('AB', p), isFalse);
      expect(partial('AA', p), isFalse);
      expect(partial('AD', p), isTrue);
      expect(partial('', p), isFalse);
    },
  );
}
