/// 无界面会话执行器：把「玩一局」这件事从 UI 里彻底摘出来。
///
/// ## 为什么要有它
///
/// 编辑器预览页里原本塞着推进逻辑（到选项、发奖、跳关）。这些逻辑同时被
/// 四个地方需要：预览、自动试玩、存档、将来的 AI 运行时。写在页面里就只能
/// 复制，复制必然分叉。所以规则唯一的家在这里，页面只是它的渲染器。
///
/// 纯 Dart，零 Flutter 依赖，可直接 `dart run` 或被测试驱动。
library;

import 'package:larg_editor/engine/model/check.dart';
import 'package:larg_editor/engine/model/game_package.dart';
import 'package:larg_editor/engine/model/stage.dart';

/// 条件表达式求值（`item>=1`、`a>=2 && b==1`）。
///
/// 语法见 PACK_FORMAT §3.3；解析失败一律判为**不成立**——
/// 条件写错时宁可选项不出现，也不能让玩家白走一趟。
class ConditionEvaluator {
  ConditionEvaluator._();

  static final RegExp _term = RegExp(
    r'^\s*([^\s<>=!]+)\s*(>=|<=|==|!=|>|<|=)?\s*(-?\d+)?\s*$',
  );

  /// 求值。[values] 为 item id → 数量。
  static bool evaluate(String? raw, Map<String, int> values) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) return true;
    for (final part in text.split('&&')) {
      if (!_evaluateTerm(part, values)) return false;
    }
    return true;
  }

  static bool _evaluateTerm(String term, Map<String, int> values) {
    final m = _term.firstMatch(term);
    if (m == null) return false;
    final item = m.group(1)!.trim();
    if (item.isEmpty) return false;
    final op = m.group(2) ?? '>=';
    final n = int.tryParse(m.group(3) ?? '') ?? 1;
    final v = values[item] ?? 0;
    return switch (op) {
      '>=' || '=' => v >= n,
      '<=' => v <= n,
      '==' => v == n,
      '!=' => v != n,
      '>' => v > n,
      '<' => v < n,
      _ => false,
    };
  }

  /// 条件里引用到的 item id（供自检判断是不是写了不存在的物品）。
  static List<String> referencedItems(String? raw) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) return const [];
    final out = <String>[];
    for (final part in text.split('&&')) {
      final m = _term.firstMatch(part);
      if (m == null) continue;
      final id = m.group(1)!.trim();
      if (id.isNotEmpty) out.add(id);
    }
    return out;
  }
}

/// 玩家在某一刻的位置与身家。
class SessionState {
  /// 当前关卡 id。
  String stageId;

  /// 当前台词下标；等于 `lines.length` 表示该关已读完、停在选项上。
  int lineIndex;

  /// 已到结局。
  bool ended;

  /// 数值（积分 / 物品）。
  final Map<String, int> values;

  /// 已通过的校验 id。
  final Set<String> passedChecks;

  /// 累计获得的积分数（节点 reward 之和）。
  int score;

  SessionState({
    required this.stageId,
    this.lineIndex = 0,
    this.ended = false,
    Map<String, int>? values,
    Set<String>? passedChecks,
    this.score = 0,
  }) : values = values ?? <String, int>{},
       passedChecks = passedChecks ?? <String>{};
}

/// 一次选择的执行结果。
class ChooseResult {
  final bool ok;
  final String? reason;

  const ChooseResult(this.ok, [this.reason]);

  static const ChooseResult success = ChooseResult(true);
}

/// 无界面会话。
class SessionRunner {
  final GamePackage pack;
  late SessionState state;

  SessionRunner(this.pack) {
    state = SessionState(
      stageId: pack.stages.isEmpty ? '' : pack.stages.first.id,
      values: {for (final item in pack.items.values) item.id: item.initial},
    );
  }

  Stage? get stage => pack.stageById(state.stageId);

  /// 当前是否停在选项上。
  bool get atChoices {
    final s = stage;
    if (s == null) return false;
    return state.lineIndex >= s.lines.length;
  }

  /// 推进一段话。已到选项或结局时返回 false。
  bool advance() {
    final s = stage;
    if (s == null || state.ended) return false;
    if (state.lineIndex < s.lines.length) {
      state.lineIndex++;
      return true;
    }
    return false;
  }

  /// 该选项当前是否可见（条件成立）。
  bool isVisible(Checkpoint cp) =>
      ConditionEvaluator.evaluate(cp.condition, state.values);

  /// 当前关卡可见的选项。
  List<Checkpoint> visibleCheckpoints() {
    final s = stage;
    if (s == null) return const [];
    return [for (final cp in s.checkpoints) if (isVisible(cp)) cp];
  }

  /// 执行一次选择。
  ///
  /// [alreadyPassed] 用于「同一题不重复发奖」：调用方把已通过集合传进来，
  /// 若该 check 已通过则不再累加 reward/grant。
  ChooseResult choose(Checkpoint cp) {
    if (!isVisible(cp)) {
      return const ChooseResult(false, '这个选项的条件还不满足');
    }
    final checkId = _checkIdOf(cp.check);
    if (checkId != null) {
      if (!pack.checks.containsKey(checkId)) {
        return ChooseResult(false, '引用了不存在的校验「$checkId」');
      }
      final fresh = state.passedChecks.add(checkId);
      if (fresh) {
        state.score += cp.reward;
        for (final e in cp.grant.entries) {
          state.values[e.key] = (state.values[e.key] ?? 0) + e.value;
        }
      }
    } else {
      state.score += cp.reward;
      for (final e in cp.grant.entries) {
        state.values[e.key] = (state.values[e.key] ?? 0) + e.value;
      }
    }
    final next = (cp.next ?? '').trim();
    if (next.isEmpty) {
      state.ended = true;
      return ChooseResult.success;
    }
    final target = pack.stageById(next);
    if (target == null) {
      return ChooseResult(false, '跳转目标「$next」不存在');
    }
    state
      ..stageId = target.id
      ..lineIndex = 0;
    return ChooseResult.success;
  }

  /// 把「check1.json」「check/check1.json」统一成 `check1`。
  static String? _checkIdOf(String? raw) {
    final v = (raw ?? '').trim();
    if (v.isEmpty) return null;
    var name = v;
    final slash = name.lastIndexOf('/');
    if (slash >= 0) name = name.substring(slash + 1);
    if (name.toLowerCase().endsWith('.json')) {
      name = name.substring(0, name.length - 5);
    }
    return name.isEmpty ? null : name;
  }

  /// 取校验声明（去扩展名后匹配）。
  Check? checkOf(String? raw) {
    final id = _checkIdOf(raw);
    return id == null ? null : pack.checks[id];
  }
}
