abstract final class InstantPaperZh {
  static const title = '拍试卷一键生成分析',
      badge = '免手动录入',
      subtitle = '用你选择的 BYOK 视觉模型识别试卷和作答。收到分析后，可逐题核对再更新计划。',
      analyzeAction = '发送照片并分析',
      sampleInstantAction = '体验样卷一键分析',
      analyzing = '正在识别试卷和作答…',
      cancel = '停止等待',
      cancelNote = '停止等待后保留本机照片并忽略结果，已发出的请求无法撤回。',
      clearDraft = '清空照片',
      modelChanged = '识图模型已更换，本次结果不会生效。请核对接收端后重试。',
      invalidPhoto = '请选择 PNG、JPEG 或 WebP 图片，每张不超过 8 MB。',
      failed = '未能完成识别。可以重试、更换照片或手动核对。',
      needByokTitle = '配置识图模型后可分析自己的照片',
      needByokBody = '可导入 WorkBuddy models.json 或填写多模态模型配置。也可以直接体验本地样卷。',
      configureByok = '接入 WorkBuddy / BYOK',
      reportTitle = '试卷智能分析报告',
      byokReportBadge = 'BYOK 识别 · 以老师批注为准',
      providerReminder = '这里只显示你确认保留的题目。重新查看不会再次发送照片。清除本机记录无法撤回已经发送的请求。',
      unavailable = '当前会话无法查看这份试卷。',
      sampleReportBadge = '样卷一键示例',
      weakNodesTitle = '本次保留的知识点',
      findingsTitle = '逐题核对',
      rootCauseLabel = '可能的错因',
      approachLabel = '解题思路',
      studentStepLabel = '识别到的作答步骤',
      wrongBadge = '建议核对',
      correctBadge = '未标为错题',
      sampleWrong = '样卷错题',
      sampleCorrect = '样卷正确',
      original = '对照原图',
      reviewHint = '对照原题和老师批注，逐题选择想复习的内容。未确认前不会修改计划。',
      keep = '保留练习',
      exclude = '忽略此题',
      kept = '已保留',
      excluded = '已忽略',
      noMatch = '还没有匹配这道题的课程。请和老师核对解法。',
      confirm = '确认本次核对',
      noChanges = '没有需要保留的错题，计划不变。',
      willRepair = '确认后，将按剩余时间安排角平分线专项和复测。其他内容可直接打开课程或练习。',
      noRepair = '确认后只保留本次核对记录，不新增专项。',
      recorded = '已保留在本次会话中，不计入测验成绩。可查看今日安排。',
      openPlan = '查看今日计划',
      openVideo = '观看对应教学视频',
      openPractice = '做本章练习',
      reanalyzeNew = '清除记录，重新拍卷',
      noVisionModel = '当前没有可用的识图模型，请检查 BYOK 配置后重试。',
      advancedToolsTitle = '更多方式：服务端同步或手动核对（可选）',
      advancedToolsSub = '需要核对公式或使用学校服务端时可展开。',
      sampleBisector = '内角平分线定理',
      sampleApproach = '内角平分线定理给出 BD : DC = AB : AC = 3 : 5，D 不是 BC 的中点。',
      sampleVector = '平面向量坐标运算',
      sampleVectorFinding = '两个坐标都加对了。',
      sampleVectorApproach = '横纵坐标分别相加，得到 (2 + 1, 1 + 3) = (3, 4)。';

  static String sampleSummary(int count) =>
      '本地样卷共 $count 道题。第 1 题把角平分线当成了中线，第 2 题向量加法正确。';
  static String keptSummary(int count) => '本次保留 $count 道题，匹配到课程的题目可以直接练习。';
  static String reviewProgress(int done, int total) => '错题核对 · $done / $total';
  static String route(String origin, int count) =>
      '点击发送后，$count 张照片将离开本机，直接发往 $origin。请确认已获授权，服务商可能收费。';
  static String localRoute(String origin, int count) =>
      '将向本机接口 $origin 发送 $count 张照片。请确认已获授权，并核实该服务是否转发照片或收费。';
  static String related(String title) => '对应课程 · $title';

  static const bisectorNodes = {
    sampleBisector,
    '角平分线',
    '角平分线定理',
    '内角平分线',
    '内角平分线定理与中线的辨析',
  };
  static const vectorNodes = {
    sampleVector,
    '平面向量',
    '向量',
    '平面向量线性运算',
    '平面向量数量积',
    '向量数量积',
    '向量的数量积',
    '平面向量的数量积',
    '向量坐标运算',
    '平面向量线性运算与数量积',
  };
  static const polynomialNodes = {'整式', '整式乘法', '多项式', '因式分解', '整式乘法与因式分解'};
  static const fractionNodes = {
    '分式',
    '分式化简',
    '分式方程',
    '分式增根检验',
    '分式方程增根',
    '分式方程验根',
  };

  static const bisectorClues = ['角平分线', '平分角', '平分∠', r'平分\angle'];
  static const externalAngleClues = ['外角', 'exteriorangle', 'externalangle'];
  static const vectorClues = ['向量', r'\vec', '数量积', '点乘'];
  static const unrelatedVectors = [
    '空间向量',
    '向量空间',
    '特征向量',
    '3dvector',
    'spatialvector',
    'eigenvector',
  ];
  static const polynomialClues = ['因式分解', '分解因式', '多项式', '整式', 'factorize'];
  static const fractionClues = ['分式', '分母', '增根', 'rationalequation'];
}
