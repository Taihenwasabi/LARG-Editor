/// AI 裁判的类型与失败分层（引擎侧，不含网络实现）。
///
/// 设计：**两段式**。
/// 1. 引擎产出「请求」（url / headers / body），宿主用自己的 HTTP 发出去；
/// 2. 宿主把响应交回引擎，引擎解析 + 校验 + 决定是否允许改状态。
///
/// 这样引擎不碰 `dart:io`、不碰平台网络 API，却能在所有端跑同一套规则。
library;

/// AI 配置（由宿主从设置里读出后传进来）。
class AiProviderConfig {
  final String baseUrl;
  final String model;
  final String apiKey;
  final int timeoutMs;
  final int maxTokens;

  const AiProviderConfig({
    required this.baseUrl,
    required this.model,
    required this.apiKey,
    this.timeoutMs = 60000,
    this.maxTokens = 800,
  });

  bool get ready =>
      baseUrl.trim().isNotEmpty &&
      model.trim().isNotEmpty &&
      apiKey.trim().isNotEmpty;

  /// 聊天补全地址：兼容填了 `/v1` 与没填两种写法。
  String get chatEndpoint {
    var base = baseUrl.trim();
    while (base.endsWith('/')) {
      base = base.substring(0, base.length - 1);
    }
    if (base.endsWith('/chat/completions')) return base;
    return '$base/chat/completions';
  }

  /// 脱敏描述，供日志使用（绝不打印 key）。
  String get safeLabel => '$baseUrl#$model';
}

/// 调用失败的分类。宿主据此决定「重试 / 换 key / 提示稍后再试」。
enum AiFailure {
  /// 还没配置（缺地址/模型/key）。
  notConfigured,

  /// 网络超时。
  timeout,

  /// 限流或额度耗尽（HTTP 429）。
  rateLimited,

  /// 鉴权失败（HTTP 401/403）。
  authFailed,

  /// 服务端错误（HTTP 5xx）。
  serverError,

  /// 返回体不是合法 JSON / 结构不对。
  malformedResponse,

  /// 结果合法但被规则拒绝（越权分支、置信度不足等）。
  rejectedByPolicy,

  /// 其他。
  unknown,
}

/// 一次 HTTP 请求的描述（宿主负责真正发出去）。
class AiHttpSpec {
  final String method;
  final String url;
  final Map<String, String> headers;
  final String body;
  final int timeoutMs;

  const AiHttpSpec({
    required this.method,
    required this.url,
    required this.headers,
    required this.body,
    required this.timeoutMs,
  });

  /// 给宿主（JS 桥）用的 JSON 形态。**headers 里含 key，宿主不得写日志。**
  Map<String, dynamic> toJson() => {
    'method': method,
    'url': url,
    'headers': headers,
    'body': body,
    'timeoutMs': timeoutMs,
  };
}

/// 判定结论。
enum AiDecision { pass, fail, needsMoreEvidence, unsupported }

/// 下一步建议。
enum AiNextAction { next, retry, chooseBranch, waitHumanReview }

/// 解析后的判定结果。
class AiVerdict {
  final AiDecision decision;
  final double confidence;
  final List<String> matchedPoints;
  final List<String> missingPoints;
  final List<String> reasons;
  final AiNextAction nextAction;
  final List<String> candidateBranchIds;
  final List<String> safetyFlags;

  /// 原始响应哈希（存档里留痕，便于复现争议）。
  final String responseHash;

  const AiVerdict({
    required this.decision,
    required this.confidence,
    this.matchedPoints = const [],
    this.missingPoints = const [],
    this.reasons = const [],
    this.nextAction = AiNextAction.retry,
    this.candidateBranchIds = const [],
    this.safetyFlags = const [],
    this.responseHash = '',
  });

  bool get passed => decision == AiDecision.pass;

  Map<String, dynamic> toJson() => {
    'decision': decision.name,
    'confidence': confidence,
    'matchedPoints': matchedPoints,
    'missingPoints': missingPoints,
    'reasons': reasons,
    'nextAction': nextAction.name,
    'candidateBranchIds': candidateBranchIds,
    'safetyFlags': safetyFlags,
    'responseHash': responseHash,
  };

  factory AiVerdict.fromJson(Map<String, dynamic> json) => AiVerdict(
    decision: AiDecision.values.firstWhere(
      (e) => e.name == json['decision'],
      orElse: () => AiDecision.unsupported,
    ),
    confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
    matchedPoints: _strings(json['matchedPoints']),
    missingPoints: _strings(json['missingPoints']),
    reasons: _strings(json['reasons']),
    nextAction: AiNextAction.values.firstWhere(
      (e) => e.name == json['nextAction'],
      orElse: () => AiNextAction.retry,
    ),
    candidateBranchIds: _strings(json['candidateBranchIds']),
    safetyFlags: _strings(json['safetyFlags']),
    responseHash: (json['responseHash'] ?? '').toString(),
  );

  static List<String> _strings(Object? raw) => [
    if (raw is List)
      for (final e in raw)
        if (e.toString().trim().isNotEmpty) e.toString(),
  ];
}

/// 结构不合法（区别于网络失败）。
class AiFormatException implements Exception {
  final String message;
  const AiFormatException(this.message);

  @override
  String toString() => message;
}
