/// 判定结果的解析与守卫：AI 说什么，必须过这一关才准改游戏状态。
library;

import 'dart:convert';

import 'package:larg_editor/engine/ai/ai_types.dart';

/// 守卫规则（可调）。
class VerdictPolicy {
  /// 低于该置信度不判通过，转为「需要补证据」。
  final double minConfidence;

  /// 允许的候选分支集合（作者声明的），空集表示不允许选分支。
  final Set<String> allowedBranchIds;

  /// 不允许出现的动作（越权）。
  final Set<AiNextAction> forbiddenActions;

  const VerdictPolicy({
    this.minConfidence = 0.6,
    this.allowedBranchIds = const {},
    this.forbiddenActions = const {},
  });
}

class VerdictGuard {
  VerdictGuard._();

  /// 从 OpenAI 兼容响应里取出 message.content。
  static String extractContent(String rawBody) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(rawBody);
    } on FormatException {
      throw const AiFormatException('返回体不是 JSON');
    }
    if (decoded is! Map) throw const AiFormatException('返回体不是对象');
    final choices = decoded['choices'];
    if (choices is! List || choices.isEmpty) {
      throw const AiFormatException('缺少 choices');
    }
    final first = choices.first;
    final message = first is Map ? first['message'] : null;
    final content = message is Map ? message['content'] : null;
    if (content is String && content.trim().isNotEmpty) return content;
    if (content is List) {
      final buf = StringBuffer();
      for (final part in content) {
        if (part is Map && part['text'] is String) buf.write(part['text']);
      }
      if (buf.isNotEmpty) return buf.toString();
    }
    throw const AiFormatException('返回内容为空');
  }

  /// 解析 content 为判定 JSON（允许 ```json 包裹）。
  static AiVerdict parse(String content) {
    var text = content.trim();
    if (text.startsWith('```')) {
      final i = text.indexOf('\n');
      if (i > 0) text = text.substring(i + 1);
      if (text.endsWith('```')) {
        text = text.substring(0, text.length - 3);
      }
      text = text.trim();
    }
    final dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const AiFormatException('判定内容不是 JSON');
    }
    if (decoded is! Map) throw const AiFormatException('判定内容不是对象');

    final rawDecision = decoded['decision']?.toString() ?? '';
    final decision = _decisionOf(rawDecision);
    final confidence = (decoded['confidence'] as num?)?.toDouble() ?? 0.0;
    return AiVerdict(
      decision: decision,
      confidence: confidence.clamp(0.0, 1.0),
      matchedPoints: _strings(decoded['matchedPoints'] ?? decoded['matched_points']),
      missingPoints: _strings(decoded['missingPoints'] ?? decoded['missing_points']),
      reasons: _strings(decoded['reasons']),
      nextAction: _actionOf(decoded['nextAction'] ?? decoded['next_action']),
      candidateBranchIds: _strings(
        decoded['candidateBranchIds'] ?? decoded['candidate_branch_ids'],
      ),
      safetyFlags: _strings(decoded['safetyFlags'] ?? decoded['safety_flags']),
      responseHash: fnv1a(text),
    );
  }

  /// 对已解析的结果施加策略。返回可能被降级的结果。
  static AiVerdict guard(AiVerdict verdict, VerdictPolicy policy) {
    // 越权动作直接拒绝。
    if (policy.forbiddenActions.contains(verdict.nextAction)) {
      return _downgrade(
        verdict,
        AiDecision.unsupported,
        '动作被策略禁止：${verdict.nextAction.name}',
      );
    }

    // 分支必须来自作者允许的集合。
    if (verdict.nextAction == AiNextAction.chooseBranch) {
      final bad = verdict.candidateBranchIds.where(
        (id) => !policy.allowedBranchIds.contains(id),
      );
      if (bad.isNotEmpty) {
        return _downgrade(
          verdict,
          AiDecision.unsupported,
          '候选分支越权：${bad.join('、')}',
        );
      }
      if (verdict.candidateBranchIds.isEmpty) {
        return _downgrade(verdict, AiDecision.needsMoreEvidence, '要求选分支但没给候选');
      }
    }

    // 置信度不足不判通过。
    if (verdict.decision == AiDecision.pass &&
        verdict.confidence < policy.minConfidence) {
      return _downgrade(
        verdict,
        AiDecision.needsMoreEvidence,
        '置信度不足（${verdict.confidence.toStringAsFixed(2)}）',
      );
    }

    // 安全标记非空时不许直接通过。
    if (verdict.decision == AiDecision.pass && verdict.safetyFlags.isNotEmpty) {
      return _downgrade(verdict, AiDecision.needsMoreEvidence, '触发安全标记');
    }

    return verdict;
  }

  static AiVerdict _downgrade(AiVerdict v, AiDecision decision, String reason) {
    return AiVerdict(
      decision: decision,
      confidence: v.confidence,
      matchedPoints: v.matchedPoints,
      missingPoints: v.missingPoints,
      reasons: [reason, ...v.reasons],
      nextAction: AiNextAction.retry,
      candidateBranchIds: v.candidateBranchIds,
      safetyFlags: v.safetyFlags,
      responseHash: v.responseHash,
    );
  }

  static AiDecision _decisionOf(String raw) {
    final v = raw.trim().toLowerCase().replaceAll('_', '');
    return switch (v) {
      'pass' || 'yes' => AiDecision.pass,
      'fail' || 'no' => AiDecision.fail,
      'needsmoreevidence' || 'needmore' => AiDecision.needsMoreEvidence,
      _ => AiDecision.unsupported,
    };
  }

  static AiNextAction _actionOf(Object? raw) {
    final v = (raw ?? '').toString().trim().toLowerCase().replaceAll('_', '');
    return switch (v) {
      'next' || 'continue' => AiNextAction.next,
      'choosebranch' => AiNextAction.chooseBranch,
      'waithumanreview' => AiNextAction.waitHumanReview,
      _ => AiNextAction.retry,
    };
  }

  static List<String> _strings(Object? raw) => [
    if (raw is List)
      for (final e in raw)
        if (e.toString().trim().isNotEmpty)
          e.toString().trim().length > 200
              ? e.toString().trim().substring(0, 200)
              : e.toString().trim(),
  ];

  /// 稳定哈希（FNV-1a 32 位），只用于留痕，不用于安全。
  static String fnv1a(String text) {
    var hash = 0x811C9DC5;
    for (final code in text.codeUnits) {
      hash ^= code;
      hash = (hash * 0x01000193) & 0xFFFFFFFF;
    }
    return hash.toRadixString(16).padLeft(8, '0');
  }
}
