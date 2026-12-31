import '../features/paper/live_diagnosis_models.dart';
import '../features/paper/live_paper_models.dart';

abstract final class LivePaperZh {
  static const liveTitle = '在线拍卷识别与诊断',
      liveBadge = '在线学生路径',
      livePrivacyNote = '登录令牌仅保存在内存中，退出或关闭应用后自动清除；仅在你点击上传后才会发送试卷页。',
      manualSectionTitle = '本机手动录入（不上传）',
      manualBadge = '本机隐私模式 · 不上传',
      manualPrivacyNote = '此路径完全在本机完成，不会向服务器发送照片、题目或作答内容。',
      sampleBadge = '原创样卷 · 本地示例',
      signInPrompt = '登录学校配置的学生账号，完成数据处理授权后即可上传试卷页并获取逐题识别与诊断。',
      signInAction = '登录学生账号',
      signOutAction = '退出登录',
      openSettings = '前往账户与隐私设置',
      unconfiguredNotice =
          '当前版本未配置在线识别与登录服务（DUVI_API_ORIGIN / Keycloak）。你可以继续使用下方本机手动录入或原创样卷。',
      checkingConsent = '正在检查学生身份与数据处理授权…',
      consentBlockedTitle = '暂无法上传试卷',
      notStudentRole = '当前账号不是学生角色，无法使用学生拍卷诊断。',
      profileMissing = '尚未创建学生资料。请先前往账户与隐私设置填写资料并确认授权。',
      studentConsentNeeded = '上传试卷前需要你确认当前版本的试卷处理同意。同意可随时撤回。',
      guardianConsentNeeded = '根据年龄规则，需要已绑定的监护人在账户与隐私设置中授予当前版本的试卷处理同意。',
      identityCheckFailed = '暂时无法验证账户与授权状态，请稍后重试。',
      grantConsentAction = '同意试卷处理并继续',
      recheckConsentAction = '重新检查授权',
      sessionExpired = '登录已过期，访问令牌已清除，请重新登录。',
      markingStatusTitle = '试卷批改状态',
      markingMarked = '已批改',
      markingPartial = '部分批改',
      markingUnmarked = '未批改',
      originCamera = '相机拍摄',
      originGallery = '相册导入',
      moveUp = '上移一页',
      moveDown = '下移一页',
      uploadAndRecognize = '上传并识别试卷',
      uploadHint = '支持拍摄或导入多页试卷（建议按第 1 页、第 2 页顺序添加），确认页面无误后再上传。',
      creatingPaper = '正在创建试卷记录…',
      recognizingPaper = '正在识别题目公式、图形与手写作答…',
      reviewTitle = '在线识别核对',
      reviewSubtitle = '请逐题核对公式、配图与手写作答，标记项需明确确认后才会进入诊断。',
      degradedRecognitionTitle = '识别服务暂不可用（已安全降级）',
      degradedRecognitionBody = '系统未凭空猜测题目内容。你可以重试识别，或对照原卷手动添加题目后再确认诊断。',
      retryRecognition = '重试识别',
      addManualCandidate = '手动添加一题',
      confirmAndDiagnose = '确认无误并开始诊断',
      confirming = '正在确认试卷…',
      needsReviewBadge = '需人工核对',
      reviewedBadge = '已核对',
      readyBadge = '待确认',
      editedBadge = '已修改',
      originalFormula = '识别原公式',
      printedTextLabel = '题干文本',
      formulaLatexLabel = '题目公式（LaTeX）',
      handwritingLabel = '我的手写作答与步骤',
      questionNumberLabel = '题号',
      pageNumberLabel = '页码',
      saveCandidate = '保存本题修改',
      savingCandidate = '保存中…',
      removeCandidate = '删除此题',
      confirmCandidateCheckbox = '我已对照原卷核对本题内容与配图',
      figureCorrupted = '配图模糊或识别受损，请对照原卷人工核对本题。',
      figureMissingCrop = '配图暂无法裁剪显示，请对照原卷核对。',
      figureLoadFailed = '暂无法加载裁剪配图，请对照原卷查看。',
      figureLoading = '正在加载裁剪配图…',
      confirmBlockedReview = '请对照原卷检查标记的题目。保存修改后若仍有标记，请核对配图并勾选确认。',
      confirmBlockedEmpty = '当前没有可确认的题目，请重试识别或先手动添加至少一道题。',
      diagnosingTitle = '正在逐题诊断',
      completedBanner = '已完成在线确认诊断',
      viewDiagnosis = '查看诊断结果',
      startNewPaper = '拍摄新试卷',
      retryAction = '重试',
      returnToEdit = '返回核对',
      returnToPages = '返回调整页面',
      liveResultBadge = '在线确认诊断',
      quotedEvidenceTitle = '原文作答证据',
      diagnosisUnavailableTitle = '本题在线诊断暂不可用（已安全降级）',
      diagnosisUnavailableBody = '未生成无证据的错误结论。已保留老师批注与你的原步骤，可点击下方按钮重试。',
      diagnosisRejectedBody = '返回的诊断未通过证据或批注校验，已安全拦截，不会展示未经证实的结论。',
      retryCandidateDiagnosis = '重试本题诊断',
      retryingDiagnosis = '正在重新诊断…',
      noCauseFound = '未检出明确错误原因，已保留原批注。',
      blankStepSkipped = '本题未填写手写作答步骤，已跳过诊断。',
      teacherCorrectPreserved = '以老师批改为准，系统不会改判正确题目。',
      depthTitle = '讲解深度建议',
      nodesTitle = '关联知识点',
      storageUnavailable = '后端尚未启用持久化试卷存储服务，请联系管理员或改用本机手动录入。',
      unsupportedImage = '仅支持 PNG、JPEG 或 WebP 格式的试卷照片。',
      imageTooLarge = '单页照片不能超过 8 MB，请压缩后重试。',
      networkError = '网络连接失败，未提交或未确认的内容已保留在当前页面，请重试。';

  static String uploadingPage(int done, int total) =>
      '正在上传试卷页（$done / $total）…';

  static String diagnosingProgress(int done, int total) =>
      '正在逐题诊断（$done / $total）…';

  static String diagnosisTrace(String traceId) => '诊断追踪号：$traceId';
  static String traceIdLabel(String traceId) => '识别追踪号：$traceId';

  static String consentVersionLabel(String version) => '当前协议版本：v$version';

  static String reviewSummary(int total, int needsReview) => needsReview == 0
      ? '共 $total 题 · 已可确认诊断'
      : '共 $total 题 · 还有 $needsReview 题需人工核对';

  static String pageSummary(int count) => '已添加 $count / $maxPaperPages 页';

  static String confidencePercent(double value) =>
      '识别置信度 ${(value * 100).round()}%';

  static String markingLabel(PaperMarkingStatus status) => switch (status) {
    PaperMarkingStatus.marked => markingMarked,
    PaperMarkingStatus.partial => markingPartial,
    PaperMarkingStatus.unmarked => markingUnmarked,
  };

  static String originLabel(CaptureOrigin origin) => switch (origin) {
    CaptureOrigin.camera => originCamera,
    CaptureOrigin.gallery => originGallery,
  };

  static String reviewReasonLabel(String reason) => switch (reason) {
    'low_confidence' => '整体识别置信度偏低',
    'corrupted_figure' => '配图模糊或受损',
    'figure_crop_unavailable' => '配图未能自动裁剪',
    'low_figure_confidence' => '配图识别置信度偏低',
    _ => '需要人工确认',
  };

  static String causeLabel(DiagnosisErrorCause cause) => switch (cause) {
    DiagnosisErrorCause.conceptGap => '基础概念薄弱',
    DiagnosisErrorCause.modelNotAcquired => '解题模型未掌握',
    DiagnosisErrorCause.computationSlip => '计算过程失误',
    DiagnosisErrorCause.misreading => '审题条件偏差',
    DiagnosisErrorCause.stepOmission => '关键步骤遗漏',
    DiagnosisErrorCause.timePressure => '作答时间紧张',
  };

  static String depthLabel(ExplanationDepth depth) => switch (depth) {
    ExplanationDepth.conceptRepair => '概念修复',
    ExplanationDepth.modelApplication => '模型应用',
    ExplanationDepth.competitionMethod => '综合提升',
  };

  static String errorMessageForCode(String code) => switch (code) {
    'pages_required' => '请先添加至少一页试卷照片。',
    'page_limit_exceeded' => '每次最多上传 $maxPaperPages 页试卷。',
    'payload_too_large' => imageTooLarge,
    'unsupported_media_type' => unsupportedImage,
    'confirmation_review_required' => confirmBlockedReview,
    'candidates_required' => confirmBlockedEmpty,
    'paper_storage_unavailable' => storageUnavailable,
    'duplicate_question_number' => '该题号已存在，请使用其他题号。',
    'timeout' => '请求超时，当前内容已保留，请重试。',
    'authentication_required' => sessionExpired,
    'paper_consent_required' => studentConsentNeeded,
    'pick_failed' => '未能读取所选照片，请检查权限或重试。',
    _ => networkError,
  };
}
