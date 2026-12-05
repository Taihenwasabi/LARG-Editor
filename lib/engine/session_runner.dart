/// 无界面会话执行器：把「玩一局」这件事从 UI 里彻底摘出来。
///
/// 编辑器预览、自动试玩、存档、小程序桥、将来的 AI 运行时都共用这一份规则。
/// 纯 Dart，零 Flutter 依赖。
///
/// ## 对外只认三个入口
///
/// - [SessionRunner.snapshot] 导出位置（给存档/桥）
/// - [SessionRunner.restore] 恢复位置（内部校验关卡/台词是否存在）
/// - [SessionRunner.fromSave] 从存档直接构造
///
/// 桥与页面**不允许**再直接改 `state.*` 字段——那样等于把内部结构当成 API。
library;

import 'package:larg_editor/engine/model/check.dart';
import 'package:larg_editor/engine/model/game_package.dart';
import 'package:larg_editor/engine/model/save_state.dart';
import 'package:larg_editor/engine/model/stage.dart';

/// 条件表达式求值（`item>=1`、`a>=2 && b==1`）。
///
/// 语法见 PACK_FORMAT §3.3；解析失败一律判为**不成立**。
class ConditionEvaluator {
  ConditionEvaluator._();

  static final RegExp _term = RegExp(
    r'^\s*([^\s<>=!]+)\s*(>=|<=|==|!=|>|<|=)?\s*(-?\d+)?\s*$',
  );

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

/// 会话位置的完整快照：存档与桥都只认它。
class SessionSnapshot {
  final String stageId;
  final String lineId;
  final int lineIndex;
  final bool ended;
  final Map<String, int> values;
  final Set<String> passedChecks;
  final int score;

  /// 随机数生成器状态（0 表示未启用随机）。
  final int rngState;

  /// 已抽取次数，用于恢复后继续同一序列。
  final int drawCount;

  const SessionSnapshot({
    required this.stageId,
    required this.lineId,
    required this.lineIndex,
    required this.ended,
    required this.values,
    required this.passedChecks,
    required this.score,
    this.rngState = 0,
    this.drawCount = 0,
  });

  Map<String, dynamic> toJson() => {
    'stageId': stageId,
    'lineId': lineId,
    'lineIndex': lineIndex,
    'ended': ended,
    'values': values,
    'passedChecks': passedChecks.toList(),
    'score': score,
    'rngState': rngState,
    'drawCount': drawCount,
  };

  factory SessionSnapshot.fromJson(Map<String, dynamic> json) {
    final rawValues = json['values'];
    final values = <String, int>{};
    if (rawValues is Map) {
      rawValues.forEach((k, v) {
        if (v is num) values[k.toString()] = v.toInt();
      });
    }
    final rawPassed = json['passedChecks'];
    return SessionSnapshot(
      stageId: (json['stageId'] ?? '').toString(),
      lineId: (json['lineId'] ?? '').toString(),
      lineIndex: (json['lineIndex'] as num?)?.toInt() ?? 0,
      ended: json['ended'] == true,
      values: values,
      passedChecks: {
        if (rawPassed is List) for (final e in rawPassed) e.toString(),
      },
      score: (json['score'] as num?)?.toInt() ?? 0,
      rngState: (json['rngState'] as num?)?.toInt() ?? 0,
      drawCount: (json['drawCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// 玩家在某一刻的位置与身家（内部可变状态）。
class SessionState {
  String stageId;
  int lineIndex;
  bool ended;
  final Map<String, int> values;
  final Set<String> passedChecks;
  int score;
  int rngState;
  int drawCount;

  SessionState({
    required this.stageId,
    this.lineIndex = 0,
    this.ended = false,
    Map<String, int>? values,
    Set<String>? passedChecks,
    this.score = 0,
    this.rngState = 0,
    this.drawCount = 0,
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

/// 可复现的伪随机：xorshift32，状态可序列化。
class EngineRandom {
  int _state;
  int _draws;

  EngineRandom(int seed, {int draws = 0})
    : _state = seed == 0 ? 0x9E3779B9 : seed,
      _draws = draws;

  int get state => _state;
  int get drawCount => _draws;

  /// 返回 `[0, max)` 的整数；`max <= 0` 时返回 0。
  int nextInt(int max) {
    if (max <= 0) return 0;
    var x = _state;
    x ^= (x << 13) & 0xFFFFFFFF;
    x ^= x >> 17;
    x ^= (x << 5) & 0xFFFFFFFF;
    _state = x & 0xFFFFFFFF;
    _draws++;
    return _state % max;
  }
}

/// 无界面会话。
class SessionRunner {
  final GamePackage pack;
  late SessionState state;
  late EngineRandom _random;

  SessionRunner(this.pack, {int seed = 0}) {
    state = SessionState(
      stageId: pack.stages.isEmpty ? '' : pack.stages.first.id,
      values: {for (final item in pack.items.values) item.id: item.initial},
      rngState: seed,
    );
    _random = EngineRandom(seed);
  }

  /// 从存档恢复一个新会话。
  factory SessionRunner.fromSave(GamePackage pack, SaveState save) {
    final runner = SessionRunner(pack, seed: save.rngState);
    runner.restore(
      SessionSnapshot(
        stageId: save.stageId,
        lineId: save.lineId,
        lineIndex: 0,
        ended: save.ended,
        values: Map<String, int>.from(save.values),
        passedChecks: save.passedChecks.toSet(),
        score: save.score,
        rngState: save.rngState,
        drawCount: save.drawCount,
      ),
    );
    return runner;
  }

  Stage? get stage => pack.stageById(state.stageId);

  /// 读完台词且本关没有任何选项 = 结局（PACK_FORMAT §3.2）。
  bool get atEnding {
    final s = stage;
    return s != null &&
        state.lineIndex >= s.lines.length &&
        s.checkpoints.isEmpty;
  }

  /// 当前是否停在选项上（无选项的关卡不算）。
  bool get atChoices {
    final s = stage;
    if (s == null) return false;
    return state.lineIndex >= s.lines.length && s.checkpoints.isNotEmpty;
  }

  /// 推进一段话。终点/选项/结局时返回 false。
  bool advance() {
    final s = stage;
    if (s == null || state.ended) return false;
    if (state.lineIndex < s.lines.length) {
      state.lineIndex++;
      if (atEnding) state.ended = true;
      return true;
    }
    if (atEnding) {
      state.ended = true;
      return false;
    }
    return false;
  }

  bool isVisible(Checkpoint cp) =>
      ConditionEvaluator.evaluate(cp.condition, state.values);

  List<Checkpoint> visibleCheckpoints() {
    final s = stage;
    if (s == null) return const [];
    return [for (final cp in s.checkpoints) if (isVisible(cp)) cp];
  }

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
      ..lineIndex = 0
      ..ended = false;
    return ChooseResult.success;
  }

  /// 取一个可复现的随机整数。
  int randomInt(int max) => _random.nextInt(max);

  /// 导出当前位置。桥/存档只应通过它拿状态。
  SessionSnapshot snapshot() {
    final s = stage;
    final lineId = s != null && state.lineIndex > 0 && state.lineIndex <= s.lines.length
        ? s.lines[state.lineIndex - 1].id
        : '';
    return SessionSnapshot(
      stageId: state.stageId,
      lineId: lineId,
      lineIndex: state.lineIndex,
      ended: state.ended,
      values: Map<String, int>.from(state.values),
      passedChecks: Set<String>.from(state.passedChecks),
      score: state.score,
      rngState: _random.state,
      drawCount: _random.drawCount,
    );
  }

  /// 恢复位置。关卡或台词不存在时抛 [StateError]，调用方据此给出可读提示。
  void restore(SessionSnapshot snap) {
    final target = pack.stageById(snap.stageId);
    if (target == null) {
      throw StateError('存档里的关卡「${snap.stageId}」在包里不存在');
    }
    var lineIndex = snap.lineIndex;
    if (snap.lineId.isNotEmpty) {
      final byId = target.lineIndexOf(snap.lineId);
      if (byId >= 0) lineIndex = byId + 1;
    }
    if (lineIndex < 0) lineIndex = 0;
    if (lineIndex > target.lines.length) lineIndex = target.lines.length;
    state
      ..stageId = target.id
      ..lineIndex = lineIndex
      ..ended = snap.ended
      ..score = snap.score
      ..rngState = snap.rngState
      ..drawCount = snap.drawCount;
    state.values
      ..clear()
      ..addAll({
        for (final item in pack.items.values) item.id: item.initial,
        ...snap.values,
      });
    state.passedChecks
      ..clear()
      ..addAll(snap.passedChecks);
    _random = EngineRandom(snap.rngState, draws: snap.drawCount);
  }

  /// 转成存档。存档与快照共用同一份字段，不重复维护。
  SaveState toSave({required String packageId, required int savedAt, String slotId = ''}) {
    final snap = snapshot();
    return SaveState(
      packageId: packageId,
      stageId: snap.stageId,
      lineId: snap.lineId,
      ended: snap.ended,
      values: snap.values,
      passedChecks: snap.passedChecks.toList(),
      score: snap.score,
      rngState: snap.rngState,
      drawCount: snap.drawCount,
      slotId: slotId,
      savedAt: savedAt,
    );
  }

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

  Check? checkOf(String? raw) {
    final id = _checkIdOf(raw);
    return id == null ? null : pack.checks[id];
  }
}
