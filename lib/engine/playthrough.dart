/// 全路径自动试玩：让引擎替作者把所有分支走一遍。
///
/// 这是「可验收定义」的物化——不再由人盯着看，而是机器穷举后给出结论：
/// 哪些关卡进不去、哪里是死路、哪条选项的条件永远不成立、哪个校验永远过不了。
///
/// 纯 Dart，零 Flutter 依赖。
library;

import 'package:larg_editor/engine/judge.dart';
import 'package:larg_editor/engine/model/game_package.dart';
import 'package:larg_editor/engine/model/stage.dart';
import 'package:larg_editor/engine/session_runner.dart';

/// 问题种类。
enum PlayIssueKind {
  /// 包里一关都没有。
  noStage,

  /// 从第一关出发走不到。
  unreachableStage,

  /// 读完台词后没有任何可选项，也没到结局。
  deadEnd,

  /// 选项引用了不存在的校验。
  missingCheck,

  /// 跳转目标不存在。
  unknownJump,

  /// 条件里引用了包里不存在的物品，且全包没有任何地方发放它。
  conditionNeverTrue,

  /// 文本题没写答案、也没配 AI，永远判不过。
  checkNeverPassable,

  /// 同一关被反复绕回来（疑似循环）。
  suspectedLoop,

  /// 关卡没有任何台词。
  emptyStage,
}

/// 一条自动试玩发现的问题。
class PlayIssue {
  final PlayIssueKind kind;
  final String stageId;
  final String detail;

  const PlayIssue(this.kind, this.stageId, this.detail);

  @override
  String toString() => '${kind.name} @$stageId: $detail';
}

/// 自动试玩报告。
class PlaythroughReport {
  final List<PlayIssue> issues;

  /// 走到的关卡 id（去重，按首次到达顺序）。
  final List<String> reachableStageIds;

  /// 实际枚举的路径数量（受上限约束）。
  final int pathCount;

  /// 是否因为上限而提前停止。
  final bool truncated;

  const PlaythroughReport({
    required this.issues,
    required this.reachableStageIds,
    required this.pathCount,
    required this.truncated,
  });

  bool get ok => issues.isEmpty;

  /// 供界面分组展示：关卡 → 该关的问题。
  Map<String, List<PlayIssue>> get byStage {
    final out = <String, List<PlayIssue>>{};
    for (final issue in issues) {
      out.putIfAbsent(issue.stageId, () => []).add(issue);
    }
    return out;
  }
}

/// 一次枚举中的行走状态。
class _Walk {
  final String stageId;
  final int lineIndex;
  final Map<String, int> values;
  final Set<String> passed;

  /// 本路径上各关卡进入次数，用于循环检测。
  final Map<String, int> visits;

  _Walk(this.stageId, this.lineIndex, this.values, this.passed, this.visits);

  _Walk clone() => _Walk(
    stageId,
    lineIndex,
    Map<String, int>.from(values),
    Set<String>.from(passed),
    Map<String, int>.from(visits),
  );
}

/// 自动试玩分析器。
class PlaythroughAnalyzer {
  PlaythroughAnalyzer._();

  /// 单条路径最多走多少步（防死循环）。
  static const int defaultMaxSteps = 400;

  /// 最多枚举多少条路径。
  static const int defaultMaxPaths = 300;

  /// 同一关卡允许被重复进入的次数上限，超过即判为疑似循环。
  static const int maxRevisit = 3;

  static PlaythroughReport analyze(
    GamePackage pack, {
    int maxPaths = defaultMaxPaths,
    int maxSteps = defaultMaxSteps,
  }) {
    final issues = <PlayIssue>[];
    final reachable = <String>[];
    final reachableSet = <String>{};

    if (pack.stages.isEmpty) {
      return const PlaythroughReport(
        issues: [PlayIssue(PlayIssueKind.noStage, '', '包里没有任何关卡')],
        reachableStageIds: [],
        pathCount: 0,
        truncated: false,
      );
    }

    // 静态检查：与可达性无关的硬错误，先扫一遍。
    _staticChecks(pack, issues);

    final allIds = {for (final s in pack.stages) s.id};
    var pathCount = 0;
    var truncated = false;

    final start = pack.stages.first;
    final initValues = <String, int>{
      for (final item in pack.items.values) item.id: item.initial,
    };
    final stack = <_Walk>[
      _Walk(start.id, 0, initValues, <String>{}, {start.id: 1}),
    ];

    while (stack.isNotEmpty) {
      if (pathCount >= maxPaths) {
        truncated = true;
        break;
      }
      var walk = stack.removeLast();
      var steps = 0;
      var completed = false;

      while (steps++ < maxSteps) {
        final stage = pack.stageById(walk.stageId);
        if (stage == null) {
          completed = true;
          break;
        }
        if (reachableSet.add(stage.id)) reachable.add(stage.id);

        // 先读完台词。
        if (walk.lineIndex < stage.lines.length) {
          walk = walk.clone();
          walk = _Walk(
            walk.stageId,
            walk.lineIndex + 1,
            walk.values,
            walk.passed,
            walk.visits,
          );
          continue;
        }

        // 停在选项上：枚举可见分支。
        final visible = <Checkpoint>[
          for (final cp in stage.checkpoints)
            if (ConditionEvaluator.evaluate(
            cp.condition,
            walk.values,
            unknownTimeIsTrue: true,
          ))
            cp,
        ];

        if (visible.isEmpty) {
          if (stage.checkpoints.isEmpty) {
            // 没有选项 = 结局（合法）。
            completed = true;
          } else {
            _addOnce(
              issues,
              PlayIssue(
                PlayIssueKind.deadEnd,
                stage.id,
                '有 ${stage.checkpoints.length} 个选项但条件全不满足，玩家会卡死',
              ),
            );
            completed = true;
          }
          break;
        }

        for (final cp in visible) {
          final nextId = (cp.next ?? '').trim();
          if (nextId.isEmpty) continue; // 该选项通向结局
          if (!allIds.contains(nextId)) continue; // 静态检查已报
          final nextVisits = (walk.visits[nextId] ?? 0) + 1;
          if (nextVisits > maxRevisit) {
            _addOnce(
              issues,
              PlayIssue(
                PlayIssueKind.suspectedLoop,
                nextId,
                '沿这条路已进入 $maxRevisit 次，疑似绕圈',
              ),
            );
            continue;
          }
          final values = Map<String, int>.from(walk.values);
          final passed = Set<String>.from(walk.passed);
          _applyGrants(cp, passed, values);
          final visits = Map<String, int>.from(walk.visits)..[nextId] = nextVisits;
          stack.add(_Walk(nextId, 0, values, passed, visits));
        }
        completed = true;
        break;
      }

      if (!completed) {
        pathCount++;
        truncated = true;
      } else {
        pathCount++;
      }
    }

    for (final s in pack.stages) {
      if (!reachableSet.contains(s.id)) {
        _addOnce(
          issues,
          PlayIssue(
            PlayIssueKind.unreachableStage,
            s.id,
            '从第一关出发走不到这一关（没有任何选项 next 指向它）',
          ),
        );
      }
    }

    return PlaythroughReport(
      issues: issues,
      reachableStageIds: reachable,
      pathCount: pathCount,
      truncated: truncated,
    );
  }

  static void _applyGrants(
    Checkpoint cp,
    Set<String> passed,
    Map<String, int> values,
  ) {
    final checkId = cp.check?.trim();
    if (checkId != null && checkId.isNotEmpty) {
      if (!passed.add(checkId)) return; // 同一题不重复发奖
    }
    for (final e in cp.grant.entries) {
      values[e.key] = (values[e.key] ?? 0) + e.value;
    }
  }

  static void _staticChecks(GamePackage pack, List<PlayIssue> issues) {
    final stageIds = {for (final s in pack.stages) s.id};
    final grantedItems = <String>{};
    for (final s in pack.stages) {
      for (final cp in s.checkpoints) {
        grantedItems.addAll(cp.grant.keys);
      }
    }
    // 初始数量 > 0 的物品也算「能拿到」。
    for (final item in pack.items.values) {
      if (item.initial > 0) grantedItems.add(item.id);
    }

    for (final stage in pack.stages) {
      if (stage.lines.isEmpty) {
        _addOnce(
          issues,
          PlayIssue(
            PlayIssueKind.emptyStage,
            stage.id,
            '这一关没有任何台词',
          ),
        );
      }
      if (stage.checkpoints.isEmpty && pack.stages.length > 1) {
        _addOnce(
          issues,
          PlayIssue(
            PlayIssueKind.deadEnd,
            stage.id,
            '没有任何选项，玩家读到这里就结束了',
          ),
        );
      }
      for (final cp in stage.checkpoints) {
        final nextId = (cp.next ?? '').trim();
        if (nextId.isNotEmpty && !stageIds.contains(nextId)) {
          _addOnce(
            issues,
            PlayIssue(
              PlayIssueKind.unknownJump,
              stage.id,
              '选项「${cp.text}」跳到不存在的关卡「$nextId」',
            ),
          );
        }

        final checkId = cp.check?.trim();
        if (checkId != null && checkId.isNotEmpty && !pack.checks.containsKey(checkId)) {
          _addOnce(
            issues,
            PlayIssue(
              PlayIssueKind.missingCheck,
              stage.id,
              '选项「${cp.text}」引用了不存在的校验「$checkId」',
            ),
          );
        }

        for (final item in ConditionEvaluator.referencedItems(cp.condition)) {
          if (!grantedItems.contains(item)) {
            _addOnce(
              issues,
              PlayIssue(
                PlayIssueKind.conditionNeverTrue,
                stage.id,
                '条件引用了物品「$item」，但全包没有任何地方发放它',
              ),
            );
          }
        }
      }
    }

    // 永远过不了的校验。
    for (final entry in pack.checks.entries) {
      final check = entry.value;
      final answer = (check.params['answer'] ?? '').toString().trim();
      if (check.type == 'text_answer' &&
          answer.isEmpty &&
          !LocalJudge.requiresAi(check)) {
        _addOnce(
          issues,
          PlayIssue(
            PlayIssueKind.checkNeverPassable,
            '',
            '校验「${entry.key}」是文本题但没写答案，也没配 AI 要点，永远判不过',
          ),
        );
      }
    }
  }

  static void _addOnce(List<PlayIssue> issues, PlayIssue issue) {
    for (final existing in issues) {
      if (existing.kind == issue.kind &&
          existing.stageId == issue.stageId &&
          existing.detail == issue.detail) {
        return;
      }
    }
    issues.add(issue);
  }
}
