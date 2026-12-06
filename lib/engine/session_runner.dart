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
library;

import 'package:larg_editor/engine/ai/ai_prompt.dart';
import 'package:larg_editor/engine/model/check.dart';
import 'package:larg_editor/engine/model/game_package.dart';
import 'package:larg_editor/engine/model/route.dart';
import 'package:larg_editor/engine/model/save_state.dart';
import 'package:larg_editor/engine/model/stage.dart';

/// 条件表达式求值。
///
/// 两类条件用 `&&` 混写：
/// - **物品条件**：`map>=1`、`label==2`（原有语法，见 PACK_FORMAT §3.3）
/// - **时间条件**：`time.window:22:00-06:00`、`date.after:2026-12-01`、
///   `date.before:2026-12-31`、`weekday:sat,sun`
///
/// 时间条件需要宿主注入 [now]。**没注入时时间条件一律判不成立** ——
/// 宁可选项不出现，也不能在不知道时间的设备上乱放行。
class ConditionEvaluator {
  ConditionEvaluator._();

  static final RegExp _term = RegExp(
    r'^\s*([^\s<>=!]+)\s*(>=|<=|==|!=|>|<|=)?\s*(-?\d+)?\s*$',
  );
  static final RegExp _timeWindow = RegExp(
    r'^time\.window:\s*(\d{1,2}):(\d{2})\s*-\s*(\d{1,2}):(\d{2})\s*$',
  );
  static final RegExp _dateAfter = RegExp(
    r'^date\.after:\s*(\d{4})-(\d{1,2})-(\d{1,2})\s*$',
  );
  static final RegExp _dateBefore = RegExp(
    r'^date\.before:\s*(\d{4})-(\d{1,2})-(\d{1,2})\s*$',
  );
  static final RegExp _weekday = RegExp(r'^weekday:\s*(.+)$');

  static const Map<String, int> _weekdayNames = {
    'mon': 1,
    'tue': 2,
    'wed': 3,
    'thu': 4,
    'fri': 5,
    'sat': 6,
    'sun': 7,
    '一': 1,
    '二': 2,
    '三': 3,
    '四': 4,
    '五': 5,
    '六': 6,
    '日': 7,
    '天': 7,
  };

  /// [now] 为宿主注入的**本地时间**；为 null 时时间条件判不成立。
  ///
  /// [unknownTimeIsTrue] 供静态分析用：没时间也要把时间门当成「可能成立」，
  /// 否则自动试玩会把「只有夜里才出现的选项」误报成死路。
  static bool evaluate(
    String? raw,
    Map<String, int> values, {
    DateTime? now,
    bool unknownTimeIsTrue = false,
  }) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) return true;
    for (final part in text.split('&&')) {
      if (!_evaluateTerm(part, values, now, unknownTimeIsTrue)) return false;
    }
    return true;
  }

  static bool _evaluateTerm(
    String term,
    Map<String, int> values,
    DateTime? now,
    bool unknownTimeIsTrue,
  ) {
    final t = term.trim();
    if (t.isEmpty) return false;
    if (isTimePredicate(t)) {
      if (now == null && unknownTimeIsTrue) return true;
      return _evaluateTime(t, now);
    }

    final m = _term.firstMatch(t);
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

  /// 是否时间条件（供自检跳过「物品不存在」告警）。
  static bool isTimePredicate(String term) =>
      term.startsWith('time.') ||
      term.startsWith('date.') ||
      term.startsWith('weekday:');

  static bool _evaluateTime(String term, DateTime? now) {
    if (now == null) return false;

    final window = _timeWindow.firstMatch(term);
    if (window != null) {
      final sh = int.parse(window.group(1)!);
      final sm = int.parse(window.group(2)!);
      final eh = int.parse(window.group(3)!);
      final em = int.parse(window.group(4)!);
      final cur = now.hour * 60 + now.minute;
      final start = sh * 60 + sm;
      final end = eh * 60 + em;
      if (start == end) return true;
      return start < end
          ? cur >= start && cur < end
          : cur >= start || cur < end; // 跨夜
    }

    final after = _dateAfter.firstMatch(term);
    if (after != null) {
      final at = DateTime(
        int.parse(after.group(1)!),
        int.parse(after.group(2)!),
        int.parse(after.group(3)!),
      );
      return !now.isBefore(at);
    }

    final before = _dateBefore.firstMatch(term);
    if (before != null) {
      final at = DateTime(
        int.parse(before.group(1)!),
        int.parse(before.group(2)!),
        int.parse(before.group(3)!),
      );
      // 严格早于该日期零点；当天算「不早于」。
      return now.isBefore(at);
    }

    final weekday = _weekday.firstMatch(term);
    if (weekday != null) {
      final parts = weekday
          .group(1)!
          .split(',')
          .map((e) => e.trim().toLowerCase())
          .where((e) => e.isNotEmpty);
      for (final p in parts) {
        final n = int.tryParse(p) ?? _weekdayNames[p];
        if (n == now.weekday) return true;
      }
      return false;
    }

    return false;
  }

  /// 条件里引用到的 item id（跳过时间条件）。
  static List<String> referencedItems(String? raw) {
    final text = (raw ?? '').trim();
    if (text.isEmpty) return const [];
    final out = <String>[];
    for (final part in text.split('&&')) {
      final t = part.trim();
      if (t.isEmpty || isTimePredicate(t)) continue;
      final m = _term.firstMatch(t);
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
  final int rngState;
  final int drawCount;

  /// 当前跟随的路线与位置（无路线为空串）。
  final String routeId;
  final int routeIndex;

  /// 最后一次判定时间（毫秒时间戳，0 表示没用时间条件）。
  final int evalAt;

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
    this.routeId = '',
    this.routeIndex = 0,
    this.evalAt = 0,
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
    'routeId': routeId,
    'routeIndex': routeIndex,
    'evalAt': evalAt,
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
      routeId: (json['routeId'] ?? '').toString(),
      routeIndex: (json['routeIndex'] as num?)?.toInt() ?? 0,
      evalAt: (json['evalAt'] as num?)?.toInt() ?? 0,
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

  /// 宿主角色的「现在」。为 null 时时间条件判不成立。
  DateTime? now;

  /// 当前跟随的路线。
  Route? route;

  /// 路线内已走到的节点下标。
  int routeIndex = 0;

  /// 路线被走断了（当前位置没有能接上下一跳的选项）。
  bool routeBroken = false;

  SessionRunner(this.pack, {int seed = 0, this.now}) {
    state = SessionState(
      stageId: pack.stages.isEmpty ? '' : pack.stages.first.id,
      values: {for (final item in pack.items.values) item.id: item.initial},
      rngState: seed,
    );
    _random = EngineRandom(seed);
  }

  factory SessionRunner.fromSave(
    GamePackage pack,
    SaveState save, {
    DateTime? now,
  }) {
    final runner = SessionRunner(pack, seed: save.rngState, now: now);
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
        routeId: save.routeId,
        routeIndex: save.routeIndex,
        evalAt: save.evalAt,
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

  bool get routeActive => route != null;

  /// 开始按某条路线游玩：回到路线起点。
  void followRoute(Route r) {
    route = r;
    routeIndex = 0;
    routeBroken = false;
    if (r.nodes.isEmpty) {
      route = null;
      return;
    }
    final first = pack.stageById(r.nodes.first);
    if (first == null) {
      route = null;
      return;
    }
    state
      ..stageId = first.id
      ..lineIndex = 0
      ..ended = false;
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
      ConditionEvaluator.evaluate(cp.condition, state.values, now: now);

  /// 可见选项。跟随路线时只显示能接上下一跳的那个。
  List<Checkpoint> visibleCheckpoints() {
    final s = stage;
    if (s == null) return const [];
    final visible = [for (final cp in s.checkpoints) if (isVisible(cp)) cp];
    final r = route;
    if (r == null || routeIndex + 1 >= r.nodes.length) return visible;
    final nextId = r.nodes[routeIndex + 1];
    final matched = [
      for (final cp in visible)
        if ((cp.next ?? '') == nextId) cp,
    ];
    if (matched.isEmpty) {
      routeBroken = true;
      return visible;
    }
    routeBroken = false;
    return matched;
  }

  ChooseResult choose(Checkpoint cp, {bool? aiPassed}) {
    if (!isVisible(cp)) {
      return const ChooseResult(false, '这个选项的条件还不满足');
    }
    final checkId = _checkIdOf(cp.check);
    if (checkId != null) {
      if (!pack.checks.containsKey(checkId)) {
        return ChooseResult(false, '引用了不存在的校验「$checkId」');
      }
      final check = pack.checks[checkId]!;
      if (AiPromptBuilder.requiresAi(check) && aiPassed != true) {
        return const ChooseResult(false, '需要 AI 判定通过后才能继续');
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
    final r = route;
    if (r != null && routeIndex + 1 < r.nodes.length && next == r.nodes[routeIndex + 1]) {
      routeIndex++;
    }
    state
      ..stageId = target.id
      ..lineIndex = 0
      ..ended = false;
    return ChooseResult.success;
  }

  int randomInt(int max) => _random.nextInt(max);

  SessionSnapshot snapshot() {
    final s = stage;
    final lineId =
        s != null && state.lineIndex > 0 && state.lineIndex <= s.lines.length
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
      routeId: route?.id ?? '',
      routeIndex: routeIndex,
      evalAt: now?.millisecondsSinceEpoch ?? 0,
    );
  }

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
    route = snap.routeId.isEmpty ? null : pack.routes[snap.routeId];
    routeIndex = snap.routeIndex;
    if (snap.evalAt > 0 && now == null) {
      now = DateTime.fromMillisecondsSinceEpoch(snap.evalAt);
    }
  }

  SaveState toSave({
    required String packageId,
    required int savedAt,
    String slotId = '',
    String label = '',
  }) {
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
      label: label,
      routeId: snap.routeId,
      routeIndex: snap.routeIndex,
      evalAt: snap.evalAt,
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
