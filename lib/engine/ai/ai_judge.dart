/// AI 裁判编排：两段式。
///
/// 宿主只做两件事：把 [AiJudge.prepare] 给的请求发出去、把响应交回
/// [AiJudge.consume]。引擎负责提示词、解析、守卫与失败分层。
///
/// 待处理的上下文按 token 暂存（上限 16 条，先入先出），避免宿主反复传大对象；
/// 每次 consume 后即销毁，防止重放。
library;

import 'package:larg_editor/engine/ai/ai_prompt.dart';
import 'package:larg_editor/engine/ai/ai_types.dart';
import 'package:larg_editor/engine/ai/verdict_guard.dart';
import 'package:larg_editor/engine/model/check.dart';

/// 待消费的一次请求上下文。
class _Pending {
  final Check check;
  final VerdictPolicy policy;
  final int createdAt;

  _Pending(this.check, this.policy, this.createdAt);
}

/// 准备结果。
class AiPrepareResult {
  final String token;
  final AiHttpSpec request;

  const AiPrepareResult(this.token, this.request);
}

/// 消费结果。
class AiConsumeResult {
  final AiVerdict? verdict;
  final AiFailure? failure;
  final String? reason;

  const AiConsumeResult.success(this.verdict)
    : failure = null,
      reason = null;
  const AiConsumeResult.fail(this.failure, this.reason) : verdict = null;

  bool get ok => verdict != null;
}

class AiJudge {
  AiJudge._();

  /// 最多同时挂 16 个待消费请求。
  static const int maxPending = 16;

  /// 待消费请求的存活时间。
  static const int pendingTtlMs = 120000;

  static final Map<String, _Pending> _pending = {};
  static int _seq = 0;

  /// 构造请求。返回 null 表示该检查点不需要 AI。
  static AiPrepareResult? prepare({
    required Check check,
    required AiProviderConfig config,
    required String question,
    required String answer,
    List<AiEvidence> evidence = const [],
    VerdictPolicy policy = const VerdictPolicy(),
    required int nowMs,
    Set<String> allowedBranchIds = const {},
  }) {
    if (!AiPromptBuilder.requiresAi(check)) return null;
    if (!config.ready) {
      // 不抛异常：返回一个必然失败的请求描述由上层处理更绕，这里直接抛可读错。
      throw const AiFormatException('AI 未配置：缺接口地址、模型或密钥');
    }
    _evict(nowMs);
    final token = 'ai${(_seq++).toString()}_${nowMs.toRadixString(16)}';
    if (_pending.length >= maxPending) {
      _pending.remove(_pending.keys.first);
    }
    _pending[token] = _Pending(
      check,
      VerdictPolicy(
        minConfidence: policy.minConfidence,
        allowedBranchIds: allowedBranchIds,
        forbiddenActions: policy.forbiddenActions,
      ),
      nowMs,
    );
    final spec = AiPromptBuilder.buildRequest(
      config: config,
      check: check,
      question: question,
      answer: answer,
      evidence: evidence,
    );
    return AiPrepareResult(token, spec);
  }

  /// 用宿主拿到的 HTTP 响应完成判定。
  static AiConsumeResult consume({
    required String token,
    required int statusCode,
    required String body,
  }) {
    final pending = _pending.remove(token);
    if (pending == null) {
      return const AiConsumeResult.fail(
        AiFailure.unknown,
        '请求已过期或已被消费',
      );
    }
    if (statusCode == 401 || statusCode == 403) {
      return const AiConsumeResult.fail(AiFailure.authFailed, '鉴权失败，检查密钥');
    }
    if (statusCode == 429) {
      return const AiConsumeResult.fail(AiFailure.rateLimited, '被限流或额度耗尽');
    }
    if (statusCode >= 500) {
      return AiConsumeResult.fail(
        AiFailure.serverError,
        '服务端错误（HTTP $statusCode）',
      );
    }
    if (statusCode == 0) {
      return const AiConsumeResult.fail(AiFailure.timeout, '请求超时或网络不可用');
    }
    if (statusCode < 200 || statusCode >= 300) {
      return AiConsumeResult.fail(
        AiFailure.unknown,
        '请求失败（HTTP $statusCode）',
      );
    }
    try {
      final content = VerdictGuard.extractContent(body);
      final raw = VerdictGuard.parse(content);
      final guarded = VerdictGuard.guard(raw, pending.policy);
      return AiConsumeResult.success(guarded);
    } on AiFormatException catch (e) {
      return AiConsumeResult.fail(AiFailure.malformedResponse, e.message);
    } catch (e) {
      return AiConsumeResult.fail(AiFailure.malformedResponse, e.toString());
    }
  }

  /// 清空挂起请求（切包/退出时调用）。
  static void reset() => _pending.clear();

  static int get pendingCount => _pending.length;

  static void _evict(int nowMs) {
    final expired = [
      for (final e in _pending.entries)
        if (nowMs - e.value.createdAt > pendingTtlMs) e.key,
    ];
    for (final k in expired) {
      _pending.remove(k);
    }
  }
}
