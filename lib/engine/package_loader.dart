/// 游戏包加载编排者（PackageLoader）。
///
/// 分步调用：来源扫描 → manifest → license → stage → check → assets → 组装
/// [GamePackage]。每步一个小方法（非巨函数），并在关键节点打日志，便于观察。
library;

import 'engine_exception.dart';
import 'engine_log.dart';
import 'model/check.dart';
import 'model/game_package.dart';
import 'model/manifest.dart';
import 'model/asset_ref.dart';
import 'model/package_flow.dart';
import 'model/package_map.dart';
import 'model/route.dart';
import 'model/stage.dart';
import 'model/story_item.dart';
import 'parse/asset_resolver.dart';
import 'parse/check_parser.dart';
import 'parse/flow_parser.dart';
import 'parse/item_parser.dart';
import 'parse/manifest_parser.dart';
import 'parse/map_parser.dart';
import 'parse/route_parser.dart';
import 'parse/stage_parser.dart';
import 'security/license_verifier.dart';
import 'source/package_source.dart';

/// 编排一次完整的游戏包加载。
class PackageLoader {
  final PackageSource source;
  final LicenseVerifier licenseVerifier;
  final TokenProvider? tokenProvider;

  PackageLoader({
    required this.source,
    this.licenseVerifier = const DemoLicenseVerifier(),
    this.tokenProvider,
  });

  /// 列出根目录下所有可用包名。
  List<String> listPackages() {
    final names = source.scanPackages();
    EngineLog.log('扫描包... 发现 ${names.length} 个'
        '${names.isEmpty ? '' : ': ${names.join(', ')}'}');
    return names;
  }

  /// 加载指定包，返回完整的 [GamePackage]。
  GamePackage load(String packageName) {
    final sw = Stopwatch()..start();
    EngineLog.section('加载 $packageName');

    if (!source.packageExists(packageName)) {
      throw PackageNotFoundException(packageName, '包目录不存在: $packageName');
    }

    final manifest = _parseManifest(packageName);
    final license = _verifyLicense(packageName, manifest);
    final stages = _parseStages(packageName);
    final checks = _parseChecks(packageName);
    final items = ItemParser.parse(source, packageName);
    final routes = RouteParser.parse(source, packageName);
    final map = MapParser.parse(source, packageName);
    final flow = FlowParser.parse(source, packageName);
    final assets = _resolveAssets(packageName);
    _validateReferences(packageName, stages, checks, items);
    _validateRoutes(stages, routes);
    _validateMap(stages, map);
    _validateFlow(stages, flow);

    sw.stop();
    final pkg = GamePackage(
      name: packageName,
      rootPath: source.root,
      manifest: manifest,
      stages: stages,
      checks: checks,
      items: items,
      routes: routes,
      map: map,
      flow: flow,
      assets: assets,
      license: license,
      elapsedMs: sw.elapsedMilliseconds,
    );
    EngineLog.log(pkg.summary().toString());
    return pkg;
  }

  // ---- 每一步一个小方法 ----

  Manifest _parseManifest(String packageName) =>
      ManifestParser.parse(source, packageName);

  LicenseResult _verifyLicense(String packageName, Manifest manifest) {
    final result = licenseVerifier.verify(
      packageName: packageName,
      publicKey: manifest.publicKey,
      tokenProvider: tokenProvider,
    );
    EngineLog.log('License: ${result.detail}');
    return result;
  }

  List<Stage> _parseStages(String packageName) =>
      StageParser.parse(source, packageName);

  Map<String, Check> _parseChecks(String packageName) =>
      CheckParser.parse(source, packageName);

  List<AssetRef> _resolveAssets(String packageName) =>
      AssetResolver.resolve(source, packageName);

  /// 交叉校验：关卡引用的 check 是否都存在（仅告警，不阻断）。
  void _validateReferences(
    String packageName,
    List<Stage> stages,
    Map<String, Check> checks,
    Map<String, StoryItem> items,
  ) {
    for (final stage in stages) {
      for (final cp in stage.checkpoints) {
        final ref = cp.check;
        if (ref != null) {
          final id = normalizeCheckId(ref);
          if (!checks.containsKey(id)) {
            EngineLog.warn('${stage.id} 引用的 check "$ref" 未在 check/ 中找到');
          }
        }
        for (final id in cp.grant.keys) {
          if (!items.containsKey(id)) {
            EngineLog.warn(
              '${stage.id} 的发放项 "$id" 未在 item/ 中定义，将被忽略',
            );
          }
        }
        for (final id in _conditionItemIds(cp.condition)) {
          if (!items.containsKey(id)) {
            EngineLog.warn(
              '${stage.id} 的条件引用了未定义的物品 "$id"，该选项永远不会出现',
            );
          }
        }
      }
    }
  }

  /// 取出条件表达式里引用的物品 id（供交叉校验告警）。
  static List<String> _conditionItemIds(String? condition) {
    final text = condition?.trim() ?? '';
    if (text.isEmpty) return const [];
    return [
      for (final part in text.split('&&'))
        part.split(RegExp(r'(>=|<=|==|!=|>|<)')).first.trim(),
    ].where((e) => e.isNotEmpty).toList();
  }

  /// 归一化 check 引用：去掉可能的 `.json` 扩展名。
  static String normalizeCheckId(String ref) {
    final lower = ref.toLowerCase();
    return lower.endsWith('.json') ? ref.substring(0, ref.length - 5) : ref;
  }

  /// 路线校验：节点必须存在；相邻两跳之间必须有真实选项连着。
  /// 只告警不阻断——路线坏了顶多播放时走不通，不该让整包打不开。
  void _validateRoutes(List<Stage> stages, Map<String, Route> routes) {
    if (routes.isEmpty) return;
    final byId = {for (final s in stages) s.id: s};
    for (final route in routes.values) {
      if (route.nodes.isEmpty) {
        EngineLog.warn('路线「${route.id}」没有任何节点');
        continue;
      }
      for (final id in route.nodes) {
        if (!byId.containsKey(id)) {
          EngineLog.warn('路线「${route.id}」引用了不存在的关卡「$id」');
        }
      }
      for (var i = 0; i + 1 < route.nodes.length; i++) {
        final from = byId[route.nodes[i]];
        final to = route.nodes[i + 1];
        if (from == null) continue;
        final linked = from.checkpoints.any((cp) => (cp.next ?? '') == to);
        if (!linked) {
          EngineLog.warn(
            '路线「${route.id}」第 ${i + 1} 跳 ${route.nodes[i]} → $to 之间没有选项相连',
          );
        }
      }
    }
  }

  void _validateMap(List<Stage> stages, PackageMap map) {
    if (map.isEmpty) return;
    final stageIds = {for (final s in stages) s.id};
    final nodeIds = <String>{};
    for (final node in map.nodes) {
      if (node.id.isEmpty) {
        EngineLog.warn('地理地图里有节点缺少 id');
      } else if (!nodeIds.add(node.id)) {
        EngineLog.warn('地理地图节点 id 重复：${node.id}');
      }
      if (node.stageId.isNotEmpty && !stageIds.contains(node.stageId)) {
        EngineLog.warn(
          '地理地图节点「${node.id}」绑定了不存在的关卡「${node.stageId}」',
        );
      }
    }
    for (final path in map.paths) {
      if (path.id.isEmpty) {
        EngineLog.warn('地理地图里有线路缺少 id');
      }
      for (final nodeId in path.nodes) {
        if (!nodeIds.contains(nodeId)) {
          EngineLog.warn('地理线路「${path.id}」引用了不存在的节点「$nodeId」');
        }
      }
    }
  }

  void _validateFlow(List<Stage> stages, PackageFlow flow) {
    if (flow.isEmpty) return;
    final stageIds = {for (final s in stages) s.id};
    for (final node in flow.nodes) {
      if (node.stageId.isNotEmpty && !stageIds.contains(node.stageId)) {
        EngineLog.warn(
          '剧情网格节点「${node.id}」绑定了不存在的关卡「${node.stageId}」',
        );
      }
    }
  }
}
