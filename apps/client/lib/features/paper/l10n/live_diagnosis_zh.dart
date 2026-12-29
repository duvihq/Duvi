abstract final class LiveDiagnosisZh {
  static const unmatched = '已保留原题、作答和老师批注。没有足够的题干信息来确定知识点，本题未请求诊断，也不改变计划。',
      unmatchedBadge = '知识点待核对',
      noLesson = '已保留分析证据，这些知识点暂无对应的本机课程。',
      practice = '做本章练习',
      watch = '观看对应课程',
      repair = '诊断证据指向角平分线，将按今日剩余时间安排专项与复测。',
      noRepair = '本题未触发角平分线专项。';

  static String related(String title) => '对应课程 · $title';
  static const bisector = ['角平分线', '平分角', '平分∠', r'平分\angle'];
  static const exterior = ['外角', 'exteriorangle', 'externalangle'];
  static const vector = ['向量', r'\vec', '数量积', '点乘'];
  static const unrelatedVector = [
    '空间向量',
    '向量空间',
    '特征向量',
    '3dvector',
    'spatialvector',
    'eigenvector',
  ];
  static const inequalities = ['不等式', 'inequality', 'inequalities'];
  static const functions = ['函数', 'function'];
  static const exponents = ['指数', '对数', r'\log', r'\ln'];
  static const trigonometry = [
    '三角函数',
    '弧度',
    '正弦',
    '余弦',
    '正切',
    r'\sin',
    r'\cos',
    r'\tan',
  ];
  static const complex = ['复数', 'complexnumber'];
  static const solids = ['立体几何', '棱柱', '棱锥', '几何体', 'solidgeometry'];
  static const probability = ['概率', 'probability'];
  static const statistics = ['统计', '样本', 'statistics'];
  static const sets = ['集合'];
}
