/// 本地判定的**唯一权威实现**（纯 Dart，零 Flutter 依赖）。
///
/// ## 为什么要有这个文件
///
/// 同一个 `check/*.json` 会被多个地方判定：编辑器试玩、导出网页版、
/// 玩家端、3DS 端。历史上这些地方各写一遍规则，导致行为分叉
/// （例如 `text_answer` 一处大小写敏感、一处不敏感；`requireCount` 缺省值
/// 一处算 0 一处算 1）。本文件把规则定死在这里，其它实现只允许**照抄**
/// 或**调用**，不允许自创。
///
/// ## 规则（与 PACK_FORMAT.md §7 一一对应）
///
/// - `text_answer`：答案做 trim 后**忽略大小写**比较；`need_text` 缺省为真；
///   空答案（`answer` 未填）视为**包错误**，判为不通过，不能当自动放行。
/// - `photo_submit`：需要 N 张图片；N 取 `submit_need`，否则取
///   `requireCount`，两者都没填或为 0 时按 1 张。
/// - `media_submit`：同上，但允许图片 / 音频 / 视频。
/// - `condition`：由条件表达式（积分/物品）决定，不走本判定。
/// - 需要 AI 判定（`ai_criteria` 或 `ai_points` 非空）但当前端不支持 AI 时，
///   返回 [JudgeVerdict.unsupported]，**不得**当成通过。
library;

import 'package:larg_editor/engine/model/check.dart';

/// 判定结论。
enum JudgeVerdict {
  /// 通过。
  pass,

  /// 不通过（含答案错误、素材不足）。
  fail,

  /// 需要 AI 判定，当前端不支持（如离线网页版）。
  unsupported,
}

/// 一次判定的结果。
class JudgeResult {
  final JudgeVerdict verdict;

  /// 给玩家看的说明（未通过原因 / 不支持说明）。通过时为空。
  final String reason;

  const JudgeResult(this.verdict, [this.reason = '']);

  bool get passed => verdict == JudgeVerdict.pass;

  static const JudgeResult pass = JudgeResult(JudgeVerdict.pass);
  static const JudgeResult aiUnsupported = JudgeResult(
    JudgeVerdict.unsupported,
    '这道题需要 AI 判定，当前版本不支持',
  );

  @override
  String toString() => '${verdict.name}${reason.isEmpty ? '' : ':$reason'}';
}

/// 本地判定的规则常量。改这里即改全端，UI 与导出都读同一份。
class JudgeRules {
  JudgeRules._();

  /// 文本答案是否忽略大小写。
  static const bool textAnswerIgnoreCase = true;

  /// `requireCount` / `submit_need` 都缺省时的最少素材数。
  static const int defaultRequiredMedia = 1;

  /// `photo_submit` 允许的素材类型。
  static const List<String> photoKinds = ['image'];

  /// `media_submit` 允许的素材类型。
  static const List<String> mediaKinds = ['image', 'audio', 'video'];

  /// 答案归一化：去首尾空白；按配置忽略大小写。
  static String normalizeText(String raw) {
    final trimmed = raw.trim();
    return textAnswerIgnoreCase ? trimmed.toLowerCase() : trimmed;
  }
}

/// 玩家提交的内容。
class JudgeInput {
  /// 玩家填写的文本（可为空）。
  final String text;

  /// 已提交素材的类型（`image` / `audio` / `video`），一个素材一项。
  final List<String> mediaKinds;

  const JudgeInput({this.text = '', this.mediaKinds = const []});

  int countOf(Iterable<String> allowed) =>
      mediaKinds.where(allowed.contains).length;
}

/// 本地判定入口。
class LocalJudge {
  LocalJudge._();

  /// 该检查点是否需要 AI 判定。
  static bool requiresAi(Check check) {
    final criteria = (check.params['ai_criteria'] ?? '').toString().trim();
    final rawPoints = check.params['ai_points'];
    final hasPoints = rawPoints is List && rawPoints.isNotEmpty;
    return criteria.isNotEmpty || hasPoints;
  }

  /// 需要的素材数量（0 表示不需要素材）。
  static int requiredMedia(Check check) {
    final rawNeed = check.params['submit_need'];
    if (rawNeed is num) return rawNeed.toInt().clamp(0, 99);
    final rawCount = check.params['requireCount'];
    if (rawCount is num) {
      final n = rawCount.toInt().clamp(0, 99);
      if (n > 0) return n;
    }
    return JudgeRules.defaultRequiredMedia;
  }

  /// 是否需要玩家填写文本。
  static bool requiresText(Check check) {
    final raw = check.params['need_text'];
    if (raw is bool) return raw;
    return check.type == 'text_answer';
  }

  /// 该类型允许的素材种类。
  static List<String> allowedKinds(Check check) => switch (check.type) {
    'photo_submit' => JudgeRules.photoKinds,
    'media_submit' => JudgeRules.mediaKinds,
    _ => const [],
  };

  /// 执行本地判定。
  ///
  /// 需要 AI 的检查点不会被本函数判通过 —— 调用方必须先处理 AI 分支，
  /// 本函数遇到 AI 检查点时返回 [JudgeVerdict.unsupported]。
  static JudgeResult evaluate(Check check, {required JudgeInput input}) {
    if (requiresAi(check)) {
      return const JudgeResult(
        JudgeVerdict.unsupported,
        '这道题需要 AI 判定',
      );
    }

    switch (check.type) {
      case 'text_answer':
        return _judgeText(check, input);
      case 'photo_submit':
      case 'media_submit':
        return _judgeMedia(check, input);
      case 'condition':
        return const JudgeResult(
          JudgeVerdict.unsupported,
          '这道题由剧情条件决定，不需要提交',
        );
      default:
        // 未知类型：不通过，避免"未知即放行"。
        return const JudgeResult(JudgeVerdict.fail, '未知的校验类型');
    }
  }

  static JudgeResult _judgeText(Check check, JudgeInput input) {
    final expected = (check.params['answer'] ?? '').toString().trim();
    if (expected.isEmpty) {
      // 包错误：text_answer 没有答案。按「缺失不等于自动通过」处理。
      return const JudgeResult(JudgeVerdict.fail, '这个校验没有设置标准答案');
    }
    final needText = requiresText(check);
    final got = input.text.trim();
    if (needText && got.isEmpty) {
      return const JudgeResult(JudgeVerdict.fail, '先写点什么再提交');
    }
    if (JudgeRules.normalizeText(got) == JudgeRules.normalizeText(expected)) {
      return JudgeResult.pass;
    }
    final failText = (check.params['fail_text'] ?? '').toString().trim();
    return JudgeResult(
      JudgeVerdict.fail,
      failText.isNotEmpty ? failText : '答案不对，再想想',
    );
  }

  static JudgeResult _judgeMedia(Check check, JudgeInput input) {
    final need = requiredMedia(check);
    final allowed = allowedKinds(check);
    final have = input.countOf(allowed);
    if (need > 0 && have < need) {
      return JudgeResult(
        JudgeVerdict.fail,
        '需要提交 $need 个素材，当前有 $have 个',
      );
    }
    return JudgeResult.pass;
  }
}
