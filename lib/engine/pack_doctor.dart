/// 游戏包自检——引擎侧唯一实现（纯 Dart，零 flutter 依赖）。
///
/// 对应 [PACK_FORMAT.md] 的「导出前自检清单」。**CLI 与编辑器 UI 共用这一份**，
/// 不各写一套判定。
///
/// 自检做的是**引用完整性**检查：结构合法性由解析器负责（JSON 不合法会直接
/// 抛 [PackageFormatException]），自检查的是「引用了不存在的东西」这类
/// 解析器看不出来、但玩家一玩就断的问题。
library;

import 'model/game_package.dart';
import 'source/package_source.dart';

/// 自检问题的一条。
class PackIssue {
  /// 问题码（稳定标识，供 UI 做本地化与分类）。
  final String code;

  /// 出问题的文件相对路径（若可知）。
  final String? source;

  /// 说明（人话，直接可展示）。
  final String message;

  const PackIssue(this.code, this.message, {this.source});
}

/// 自检结果。
class PackReport {
  final List<PackIssue> issues;

  /// 是否有阻断性问题（引用缺失 / 素材缺失 —— 玩家会卡住）。
  bool get hasBlocking => issues.isNotEmpty;

  const PackReport(this.issues);

  /// 通过时返回 null，否则返回第一条问题的可读描述。
  String? get summary =>
      issues.isEmpty ? null : '${issues.length} 个问题：${issues.first.message}';
}

/// 游戏包自检器。
class PackDoctor {
  PackDoctor._();

  /// 检查一个已加载的游戏包。
  ///
  /// [source] 用于核对素材路径是否真实存在；为空时跳过素材存在性检查。
  static PackReport inspect(GamePackage pkg, {PackageSource? source}) {
    final issues = <PackIssue>[];

    _checkManifest(pkg, issues);
    _checkStageLinks(pkg, issues);
    _checkCheckLinks(pkg, issues);
    _checkItemLinks(pkg, issues);
    _checkFx(pkg, issues);
    _checkRoutes(pkg, issues);
    _checkMap(pkg, issues, source);
    _checkFlow(pkg, issues);
    if (source != null) {
      _checkAssets(pkg, source, issues);
    }

    return PackReport(issues);
  }

  /// 路线校验：节点存在、相邻两跳有选项相连。
  static void _checkRoutes(GamePackage pkg, List<PackIssue> issues) {
    if (pkg.routes.isEmpty) return;
    final stageIds = {for (final s in pkg.stages) s.id};
    final byId = {for (final s in pkg.stages) s.id: s};
    for (final route in pkg.routes.values) {
      if (route.nodes.isEmpty) {
        issues.add(
          PackIssue('route.empty', '路线「${route.id}」没有任何节点', source: null),
        );
        continue;
      }
      for (var i = 0; i < route.nodes.length; i++) {
        final id = route.nodes[i];
        if (!stageIds.contains(id)) {
          issues.add(
            PackIssue(
              'route.missingStage',
              '路线「${route.id}」第 ${i + 1} 跳的关卡「$id」不存在',
              source: null,
            ),
          );
          continue;
        }
        if (i + 1 < route.nodes.length) {
          final from = byId[id]!;
          final next = route.nodes[i + 1];
          final linked = from.checkpoints.any((cp) => (cp.next ?? '') == next);
          if (!linked) {
            issues.add(
              PackIssue(
                'route.brokenEdge',
                '路线「${route.id}」$id → $next 之间没有选项相连',
                source: null,
              ),
            );
          }
        }
      }
    }
  }

  static void _checkMap(
    GamePackage pkg,
    List<PackIssue> issues,
    PackageSource? source,
  ) {
    if (pkg.map.isEmpty) return;
    final image = pkg.map.image.trim();
    if (image.isNotEmpty) {
      final exists = source != null
          ? source.fileExists(pkg.name, image)
          : pkg.assets.any((a) => a.relativePath == image);
      if (!exists) {
        issues.add(
          PackIssue(
            'map.imagePath',
            '地图底图「$image」在包内不存在',
            source: 'map/map.json',
          ),
        );
      }
    }
    final stageIds = {for (final s in pkg.stages) s.id};
    final nodeIds = <String>{};
    for (final node in pkg.map.nodes) {
      if (node.id.isEmpty) {
        issues.add(
          const PackIssue('map.nodeId', '图片地图里有节点缺少 id', source: null),
        );
      } else if (!nodeIds.add(node.id)) {
        issues.add(
          PackIssue('map.nodeDup', '图片地图节点 id 重复：${node.id}', source: null),
        );
      }
      if (node.x < 0 ||
          node.x > pkg.map.width ||
          node.y < 0 ||
          node.y > pkg.map.height) {
        issues.add(
          PackIssue(
            'map.coordRange',
            '图片地图节点「${node.id}」像素坐标超出图片范围',
            source: 'map/map.json',
          ),
        );
      }
      if (node.stageId.isNotEmpty && !stageIds.contains(node.stageId)) {
        issues.add(
          PackIssue(
            'map.nodeStage',
            '图片地图节点「${node.id}」绑定了不存在的关卡「${node.stageId}」',
            source: 'map/map.json',
          ),
        );
      }
    }
    for (final path in pkg.map.paths) {
      if (path.id.isEmpty) {
        issues.add(
          const PackIssue('map.pathId', '图片地图里有连线缺少 id', source: 'map/map.json'),
        );
      }
      for (final nodeId in path.nodes) {
        if (!nodeIds.contains(nodeId)) {
          issues.add(
            PackIssue(
              'map.pathNode',
              '地图连线「${path.id}」引用了不存在的节点「$nodeId」',
              source: 'map/map.json',
            ),
          );
        }
      }
    }
  }

  static void _checkFlow(GamePackage pkg, List<PackIssue> issues) {
    if (pkg.flow.isEmpty) return;
    final stageIds = {for (final s in pkg.stages) s.id};
    final seen = <String>{};
    for (final node in pkg.flow.nodes) {
      if (node.id.isEmpty) {
        issues.add(
          const PackIssue('flow.nodeId', '剧情网格里有节点缺少 id', source: null),
        );
      } else if (!seen.add(node.id)) {
        issues.add(
          PackIssue('flow.nodeDup', '剧情网格节点 id 重复：${node.id}', source: null),
        );
      }
      if (node.stageId.isNotEmpty && !stageIds.contains(node.stageId)) {
        issues.add(
          PackIssue(
            'flow.nodeStage',
            '剧情网格节点「${node.id}」绑定了不存在的关卡「${node.stageId}」',
            source: 'flow/flow.json',
          ),
        );
      }
    }
  }

  /// 特效校验：未知取值 → 警告（前向兼容）；寻址落空 / 非法时长 → 错误。
  static void _checkFx(GamePackage pkg, List<PackIssue> issues) {
    for (final stage in pkg.stages) {
      for (final spec in [
        ...stage.transitionIn,
        ...stage.transitionOut,
        for (final line in stage.lines) ...line.fx,
      ]) {
        final where = 'stage/${stage.sourceFile}';
        if (spec.trigger == null || spec.type == null) {
          issues.add(
            PackIssue(
              'fx.unknown',
              '特效含未识别的触发或动作（已静默跳过，不影响游玩）',
              source: where,
            ),
          );
          continue;
        }
        if (spec.durationMs <= 0) {
          issues.add(
            PackIssue('fx.duration', '特效时长必须为正数', source: where),
          );
        }
        final slot = spec.target.spriteSlot;
        if (slot != null) {
          final found = stage.lines.any(
            (l) => l.sprites.any((s) => s.slot == slot),
          );
          if (!found) {
            issues.add(
              PackIssue(
                'fx.spriteMissing',
                '特效寻址的立绘槽「$slot」在本关没有对应立绘',
                source: where,
              ),
            );
          }
        }
      }
    }
  }

  static void _checkManifest(GamePackage pkg, List<PackIssue> issues) {
    final m = pkg.manifest;
    if (m.gameName.trim().isEmpty) {
      issues.add(const PackIssue('manifest.name', '包名（gameName）不能为空'));
    }
    if (m.id.trim().isEmpty) {
      issues.add(
        const PackIssue('manifest.id', '包 id（Id）为空，正式发布前建议补上'),
      );
    }
    if (m.allowReplay != 0 && m.allowReplay != 1) {
      issues.add(
        const PackIssue(
          'manifest.allowReplay',
          '回溯开关 allowReplay 只能是整数 0 或 1',
        ),
      );
    }
  }

  static void _checkStageLinks(GamePackage pkg, List<PackIssue> issues) {
    for (final stage in pkg.stages) {
      for (final cp in stage.checkpoints) {
        final next = cp.next;
        if (next == null || next.trim().isEmpty) continue;
        if (pkg.stageById(next) != null) continue;
        issues.add(
          PackIssue(
            'stage.nextMissing',
            '关卡「${stage.id}」的选项「${cp.text}」要跳到不存在的关卡「$next」',
            source: 'stage/${stage.sourceFile}',
          ),
        );
      }
    }
  }

  static void _checkCheckLinks(GamePackage pkg, List<PackIssue> issues) {
    for (final stage in pkg.stages) {
      for (final cp in stage.checkpoints) {
        final ref = cp.check;
        if (ref == null || ref.trim().isEmpty) continue;
        final id = _stripExt(ref);
        if (pkg.checks.containsKey(id)) continue;
        issues.add(
          PackIssue(
            'stage.checkMissing',
            '关卡「${stage.id}」的选项「${cp.text}」引用了不存在的校验「$ref」',
            source: 'stage/${stage.sourceFile}',
          ),
        );
      }
    }
  }

  static void _checkItemLinks(GamePackage pkg, List<PackIssue> issues) {
    for (final stage in pkg.stages) {
      for (final cp in stage.checkpoints) {
        if (cp.grant.isNotEmpty) {
          for (final itemId in cp.grant.keys) {
            if (pkg.items.containsKey(itemId)) continue;
            issues.add(
              PackIssue(
                'stage.grantMissing',
                '关卡「${stage.id}」要发放不存在的物品「$itemId」',
                source: 'stage/${stage.sourceFile}',
              ),
            );
          }
        }
        final cond = cp.condition;
        if (cond == null || cond.trim().isEmpty) continue;
        for (final itemId in _conditionItemIds(cond)) {
          if (pkg.items.containsKey(itemId)) continue;
          issues.add(
            PackIssue(
              'stage.conditionMissing',
              '关卡「${stage.id}」的条件引用了不存在的物品「$itemId」',
              source: 'stage/${stage.sourceFile}',
            ),
          );
        }
      }
    }
  }

  static void _checkAssets(
    GamePackage pkg,
    PackageSource source,
    List<PackIssue> issues,
  ) {
    final seen = <String>{};
    for (final stage in pkg.stages) {
      _checkAssetRef(
        pkg,
        source,
        issues,
        seen,
        stage.background,
        'stage/${stage.sourceFile}',
        '关卡背景',
      );
      _checkAssetRef(
        pkg,
        source,
        issues,
        seen,
        stage.bgm,
        'stage/${stage.sourceFile}',
        '关卡音乐',
      );
      for (final line in stage.lines) {
        final where = 'stage/${stage.sourceFile}';
        _checkAssetRef(pkg, source, issues, seen, line.background, where, '台词背景');
        _checkAssetRef(pkg, source, issues, seen, line.image, where, '台词图片');
        _checkAssetRef(pkg, source, issues, seen, line.audio, where, '台词音频');
        _checkAssetRef(pkg, source, issues, seen, line.video, where, '台词视频');
        for (final sprite in line.sprites) {
          _checkAssetRef(
            pkg,
            source,
            issues,
            seen,
            sprite.asset,
            where,
            '立绘',
          );
        }
      }
    }
    for (final item in pkg.items.values) {
      if (item.asset.isEmpty) continue;
      _checkAssetRef(
        pkg,
        source,
        issues,
        seen,
        item.asset,
        'item/${item.id}.json',
        '物品素材',
      );
    }
  }

  static void _checkAssetRef(
    GamePackage pkg,
    PackageSource source,
    List<PackIssue> issues,
    Set<String> seen,
    String? path,
    String sourceFile,
    String label,
  ) {
    final p = path?.trim() ?? '';
    if (p.isEmpty) return;
    if (!seen.add(p)) return;
    if (source.fileExists(pkg.name, p)) return;
    issues.add(
      PackIssue(
        'asset.missing',
        '$label 引用的素材「$p」不存在',
        source: sourceFile,
      ),
    );
  }

  static String _stripExt(String ref) {
    final slash = ref.lastIndexOf('/');
    var s = slash >= 0 ? ref.substring(slash + 1) : ref;
    final dot = s.lastIndexOf('.');
    if (dot > 0) s = s.substring(0, dot);
    return s;
  }

  /// 从条件表达式里取出物品 id（形如 `map>=1 && gem==2`）。
  static List<String> _conditionItemIds(String condition) {
    final out = <String>[];
    for (final part in condition.split('&&')) {
      final m = RegExp(r'^\s*([^\s<>=!]+)').firstMatch(part);
      if (m != null) out.add(m.group(1)!);
    }
    return out;
  }
}
