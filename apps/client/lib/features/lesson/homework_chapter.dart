import '../../core/domain/study_plan.dart';

/// Row numbers refer to the current local record. The evidence holds no
/// question text, answers, marks, account IDs or inferred mastery.
final class HomeworkEvidence {
  const HomeworkEvidence._(this.distinctPrompts, this.rows);

  final int distinctPrompts;
  final Map<Chapter, List<int>> rows;

  Chapter? get suggestion {
    for (final entry in rows.entries) {
      if (entry.value.length >= 2 && entry.value.length * 2 > distinctPrompts) {
        return entry.key;
      }
    }
    return null;
  }
}

final _spaces = RegExp(r'\s+');
final _rowNumber = RegExp(
  r'^(?:第\d{1,4}题[：:、.]?|[（(]\d{1,4}[)）]|\d{1,4}(?:[、\uFF0E]|\.(?!\d)))',
);
final _punctuation = RegExp(r'[。?？]+$');

HomeworkEvidence? chapterEvidence(Paper? paper) {
  if (paper == null || paper.isSample || paper.source != PaperSource.homework) {
    return null;
  }
  final prompts = <String>{};
  final rows = <Chapter, List<int>>{};
  for (final (index, entry) in paper.indexed) {
    final prompt = entry.prompt
        .toLowerCase()
        .replaceAll(_spaces, '')
        .replaceFirst(_rowNumber, '')
        .replaceFirst(_punctuation, '');
    if (prompt.isEmpty || !prompts.add(prompt)) continue;
    final chapter = _uniqueTopic(prompt);
    if (chapter != null) (rows[chapter] ??= []).add(index + 1);
  }
  return HomeworkEvidence._(
    prompts.length,
    Map.unmodifiable({
      for (final chapter in Chapter.values)
        if (rows[chapter] case final matches?)
          chapter: List<int>.unmodifiable(matches),
    }),
  );
}

// Chapter numbers and topics follow the same ten-chapter local curriculum as
// ChapterCard. Generic words such as "function" never outvote a specific unit.
const _topics = {
  Chapter.sets: ['集合', '子集', '交集', '并集', '补集', '空集', '充分条件', '必要条件', '充要条件'],
  Chapter.logicAndInequalities: ['不等式', '二次函数', '一元二次方程', '等式性质'],
  Chapter.exponents: ['指数函数', '对数', '指数幂', '指数运算', '指数方程'],
  Chapter.trigonometry: ['三角函数', '正弦', '余弦', '正切', '弧度', '诱导公式', '单位圆'],
  Chapter.vectors: ['向量', '数量积', '点积', '平行四边形法则'],
  Chapter.complex: ['复数', '虚数', '实部', '虚部', '复平面'],
  Chapter.solids: [
    '立体几何',
    '几何体',
    '棱柱',
    '棱锥',
    '圆柱',
    '圆锥',
    '球体',
    '异面直线',
    '二面角',
    '线面垂直',
  ],
  Chapter.statistics: [
    '抽样',
    '样本均值',
    '样本方差',
    '标准差',
    '中位数',
    '频率分布',
    '百分位数',
    '分层随机',
  ],
  Chapter.probability: ['概率', '古典概型', '随机事件', '对立事件', '互斥事件', '等可能事件'],
};

const _functions = ['函数', '定义域', '值域', '单调区间'];
final _trig = RegExp(r'(?:^|[^a-z])(?:sin|cos|tan)x?(?:[^a-z]|$)');
final _log = RegExp(r'(?:^|[^a-z])(?:log|ln|lg)x?(?:[^a-z]|$)');

Chapter? _uniqueTopic(String text) {
  if (text.contains('空间向量') || text.contains('随机变量')) return null;
  final matches = <Chapter>{
    for (final entry in _topics.entries)
      if (entry.value.any(text.contains)) entry.key,
    if (_trig.hasMatch(text)) Chapter.trigonometry,
    if (_log.hasMatch(text)) Chapter.exponents,
  };
  if (!matches.contains(Chapter.exponents) &&
      !matches.contains(Chapter.trigonometry) &&
      !text.contains('二次函数') &&
      _functions.any(text.contains)) {
    matches.add(Chapter.functions);
  }
  return matches.singleOrNull;
}
