import '../byok_models.dart';

abstract final class ByokZh {
  static const title = 'BYOK 模型接入',
      subtitle = '使用你自己的 WorkBuddy 或第三方大模型 Key 驱动学习规划、AI 教学视频与拍卷分析',
      badge = 'BYOK · 本地直连',
      statusUnconfigured = '未接 AI',
      statusConnected = 'AI 已就绪',
      statusVisionReady = '识图可用',
      badgeReasoning = '深度推理',
      badgeToolCall = '工具调用',
      errorUnknown = '未知连接错误',
      errorInvalidEndpoint = '接口地址不合法',
      errorTimeout = '请求超时，请检查网络或模型响应速度',
      errorNetwork = '网络请求失败，请检查端点地址或 CORS 设置',
      errorAuth = '认证失败（401/403），请检查 API Key',
      errorRateLimit = '触发限流（429），请稍后再试',
      errorInvalidJson = '模型返回了无法解析的响应',
      errorInvalidSchema = '模型未按预期结构返回结果',
      fallbackPlanSummary = '已结合你的掌握情况完成年度与月度进度校准。',
      fallbackPlanMethod = '建议先用费曼复述梳理核心定义，再做 3 道同类变式题巩固。',
      fallbackPlanPace = '已掌握章节自动提速，薄弱环节预留缓冲。',
      fallbackVideoSummary = '已根据你的追问反馈重构视频讲解深度与例题梯度。',
      privacyNote = '密钥仅保存在本机，不会上传到 Duvi 服务器；请求将直接发送到你配置的 WorkBuddy 或模型网关。',
      profilesTitle = '已配置的模型配置',
      emptyProfiles = '还没有配置模型。可直接导入 WorkBuddy 的 models.json，或点击下方新增常用服务商。',
      addProfile = '新增模型配置',
      editProfile = '编辑模型配置',
      importWorkBuddy = '导入 WorkBuddy models.json',
      importFile = '选择 models.json 文件',
      importPasteHint = '粘贴 ~/.workbuddy/models.json 内容（支持单个对象或数组）',
      importAction = '解析并导入',
      importSuccessPrefix = '已导入配置：',
      importFailed = '未识别到有效的 WorkBuddy models.json 配置，请检查 url 和 model 字段。',
      presetLabel = '选择服务商预设',
      nameLabel = '配置名称',
      nameHint = '例如：我的 WorkBuddy（视觉版）',
      protocolLabel = '协议类型',
      endpointLabel = '接口地址（Endpoint / Base URL）',
      endpointHint = 'https://.../v1/chat/completions 或 http://127.0.0.1:...',
      apiKeyLabel = 'API Key（本地加密保存，不上传 Duvi）',
      apiKeyOptionalHint = '本地 Ollama / 网关可留空，云端服务请填入密钥',
      modelLabel = '模型名称（Model ID）',
      modelHint = '例如：gpt-4o、qwen-vl-max、claude-sonnet-4-20250514',
      capabilitiesLabel = '模型能力标记（参考 WorkBuddy / T3 Code）',
      supportsImages = '视觉识图（拍卷诊断必需）',
      supportsReasoning = '深度推理（规划与压轴题推荐）',
      supportsToolCall = '工具调用（Agent 工作流）',
      save = '保存配置',
      cancel = '取消',
      delete = '删除',
      setActive = '设为默认模型',
      activeBadge = '当前默认',
      setVision = '设为拍卷识图模型',
      visionBadge = '识图路由',
      routingTitle = '模型路由策略（参考 T3 Code / Orca）',
      routingHint = '可为“学习规划/视频生成”和“拍卷视觉识别”指定同一多模态模型，或分别路由到不同模型。',
      defaultRouteLabel = '规划与教学视频模型',
      visionRouteLabel = '拍卷识图专用模型',
      followDefault = '跟随默认模型',
      testConnection = '测试连通性',
      testing = '正在测试连接…',
      clearAll = '清除全部本地密钥',
      clearConfirmTitle = '确认清除全部本地 BYOK 密钥？',
      clearConfirmBody = '这会删除本机保存的所有模型配置与 API Key，不影响你的本地测验和学习进度。',
      clearDone = '已清除所有本地模型配置',
      invalidEndpoint = '请填写安全的 https:// 地址，或本机 http://localhost / 127.0.0.1 端点。',
      invalidModel = '请填写有效的模型名称（Model ID）。',
      missingKey = '云端服务商需要填写 API Key（本地 localhost/Ollama 可留空）。',
      workBuddyGuideTitle = 'WorkBuddy 快速接入说明',
      workBuddyGuideBody =
          'WorkBuddy 支持标准 OpenAI 兼容 Chat Completions 协议。'
          '你可以直接导入 ~/.workbuddy/models.json，或填入你在 WorkBuddy 中使用的接口地址、密钥与模型 ID。',
      configureNow = '配置 BYOK / WorkBuddy';

  static String presetName(ByokPreset preset) => switch (preset) {
    ByokPreset.workbuddy => 'WorkBuddy（腾讯工作搭子）',
    ByokPreset.openai => 'OpenAI',
    ByokPreset.bailian => '通义千问 / 阿里云百炼',
    ByokPreset.deepseek => 'DeepSeek',
    ByokPreset.anthropic => 'Anthropic Claude',
    ByokPreset.gemini => 'Google Gemini',
    ByokPreset.ollama => 'Ollama（本地模型）',
    ByokPreset.custom => '自定义 OpenAI 兼容网关',
  };

  static String protocolName(ByokProtocol protocol) => switch (protocol) {
    ByokProtocol.openAiCompatible => 'OpenAI / WorkBuddy 兼容协议',
    ByokProtocol.anthropic => 'Anthropic Messages 协议',
  };

  static String connectedSummary(int latencyMs, String model) =>
      '连接成功 · $model · ${latencyMs}ms';

  static String failedSummary(String message) => '连接失败：$message';

  static String importSuccess(int count) => '$importSuccessPrefix$count 个模型';
}
