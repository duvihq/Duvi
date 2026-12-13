import 'quiz_models.dart';

abstract interface class QuizQuestionSource {
  List<QuizQuestion> questions(int sequence);
}

class DemoQuizQuestionSource implements QuizQuestionSource {
  const DemoQuizQuestionSource();

  static const bisectorNode = 'math.geometry.angle_bisector';
  static const vectorNode = 'math.vectors.operations';

  String _term(String value) => value.replaceAll(' ', '\u00a0');

  @override
  List<QuizQuestion> questions(int sequence) {
    if (sequence < 0) throw ArgumentError.value(sequence, 'sequence');
    final n = sequence + 2;
    final x = n + 2;
    final y = n - 1;
    final questions = [
      QuizQuestion(
        id: 'bisector-ratio-$sequence',
        nodeId: bisectorNode,
        topic: '角平分线',
        prompt:
            '在 △ABC 中，AD 平分 ∠BAC，D 在 BC 上。'
            '已知 ${_term('AB = $n')}，${_term('AC = ${n + 1}')}，${_term('BD : DC')} 是多少？',
        criteria: [
          QuizCriterion(
            id: 'ratio',
            label: '选择正确的比例',
            points: 4,
            expected: sequence % 3,
            explanation: '由内角平分线定理，BD : DC = AB : AC = $n : ${n + 1}。',
            choices: _rotate([
              '$n : ${n + 1}',
              '${n + 1} : $n',
              '1 : 1',
            ], sequence % 3),
          ),
        ],
      ),
      QuizQuestion(
        id: 'bisector-length-$sequence',
        nodeId: bisectorNode,
        topic: '角平分线',
        prompt:
            '在 △ABC 中，AD 为内角平分线，${_term('AB = $n')}，'
            '${_term('AC = ${n + 1}')}，${_term('BC = ${n + .5}')}。求 BD 的长度。',
        criteria: [
          QuizCriterion(
            id: 'parts',
            label: 'BC 一共分成多少份？',
            points: 2,
            expected: 2 * n + 1,
            explanation: 'BD : DC = $n : ${n + 1}，总份数为 ${2 * n + 1}。',
          ),
          QuizCriterion(
            id: 'length',
            label: 'BD 的长度',
            points: 2,
            expected: n / 2,
            explanation: 'BD = BC × $n / ${2 * n + 1} = ${n / 2}。',
          ),
        ],
      ),
      QuizQuestion(
        id: 'vector-subtraction-$sequence',
        nodeId: vectorNode,
        topic: '平面向量',
        prompt:
            '已知向量 ${_term('a = ($n, 1)')}，${_term('b = (1, 3)')}。${_term('a − b')} 等于什么？',
        criteria: [
          QuizCriterion(
            id: 'difference',
            label: '选择向量 a − b',
            points: 4,
            expected: (sequence + 1) % 3,
            explanation: '对应坐标相减：($n − 1, 1 − 3) = (${n - 1}, −2)。',
            choices: _rotate([
              '(${n - 1}, −2)',
              '(${n + 1}, 4)',
              '(${1 - n}, 2)',
            ], (sequence + 1) % 3),
          ),
        ],
      ),
      QuizQuestion(
        id: 'vector-dot-$sequence',
        nodeId: vectorNode,
        topic: '平面向量',
        prompt:
            '已知向量 ${_term('a = ($n, 1)')}，${_term('b = (1, −$n)')}。先求数量积，再判断两向量是否垂直。',
        criteria: [
          QuizCriterion(
            id: 'dot',
            label: 'a · b 的值',
            points: 2,
            expected: 0,
            explanation: 'a · b = $n × 1 + 1 × (−$n) = 0。',
          ),
          const QuizCriterion(
            id: 'perpendicular',
            label: '两向量的关系',
            points: 2,
            expected: 0,
            explanation: '两向量都非零且数量积为 0，所以互相垂直。',
            choices: ['互相垂直', '同向平行', '无法判断'],
          ),
        ],
      ),
      QuizQuestion(
        id: 'vector-norm-$sequence',
        nodeId: vectorNode,
        topic: '平面向量',
        prompt:
            '已知 ${_term('a = ($n, 1)')}，${_term('b = (2, ${n - 2})')}，令 ${_term('w = a + b')}。'
            '写出 w 的坐标，并求 |w|²。最后一步按你写出的坐标给方法分。',
        criteria: [
          QuizCriterion(
            id: 'x',
            label: 'w 的横坐标 x',
            points: 1,
            expected: x,
            explanation: '横坐标相加：$n + 2 = $x。',
          ),
          QuizCriterion(
            id: 'y',
            label: 'w 的纵坐标 y',
            points: 1,
            expected: y,
            explanation: '纵坐标相加：1 + ${n - 2} = $y。',
          ),
          QuizCriterion(
            id: 'norm',
            label: '|w|² = x² + y²',
            points: 2,
            expected: x * x + y * y,
            explanation:
                '|w|² = $x² + $y² = ${x * x + y * y}。'
                '若前面坐标有误，但正确使用自己坐标的平方和，仍得 2 分方法分。',
            followThroughFrom: const ['x', 'y'],
          ),
        ],
      ),
    ];
    _validate(questions);
    return List.unmodifiable(questions);
  }

  List<String> _rotate(List<String> values, int index) {
    final result = List<String>.of(values);
    final correct = result.removeAt(0);
    result.insert(index, correct);
    return List.unmodifiable(result);
  }

  void _validate(List<QuizQuestion> questions) {
    if (questions.length != 5 ||
        questions.map((q) => q.id).toSet().length != questions.length) {
      throw StateError('A quiz requires five unique questions.');
    }
    for (final question in questions) {
      if (question.nodeId.isEmpty ||
          question.maximum != 4 ||
          question.criteria.any(
            (c) =>
                !c.expected.isFinite ||
                c.points <= 0 ||
                (c.choices.isNotEmpty &&
                    (c.expected < 0 || c.expected >= c.choices.length)),
          )) {
        throw StateError('Invalid demo question: ${question.id}');
      }
    }
  }
}
