/// 地图节点（可选扩展节）：给小程序画 2.5D 地图用。
///
/// 引擎只校验「节点引用的关卡存在」，**不解释坐标**——怎么投影、怎么点击，
/// 完全由渲染端决定。这样 3DS 等不能画 2.5D 的端可以直接忽略本节。
///
/// 坐标制：整数网格 + 层（layer）。选网格而不是归一坐标，是因为玩家
/// 点击命中在小程序里按格子算最稳，也最省事。
library;

/// 一个地图节点。
class MapNode {
  final String id;

  /// 网格坐标。
  final int x;
  final int y;

  /// 层（高度），用于 2.5D 等距投影时错位。
  final int layer;

  /// 绑定的关卡 id（可空；空表示纯装饰节点）。
  final String stageId;

  /// 节点名（可空，用于地图上短标签）。
  final String label;

  const MapNode({
    required this.id,
    required this.x,
    required this.y,
    this.layer = 0,
    this.stageId = '',
    this.label = '',
  });

  factory MapNode.fromJson(Map<String, dynamic> json) => MapNode(
    id: (json['id'] ?? '').toString(),
    x: (json['x'] as num?)?.toInt() ?? 0,
    y: (json['y'] as num?)?.toInt() ?? 0,
    layer: (json['layer'] as num?)?.toInt() ?? 0,
    stageId: (json['stageId'] ?? '').toString(),
    label: (json['label'] ?? '').toString(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'x': x,
    'y': y,
    'layer': layer,
    if (stageId.isNotEmpty) 'stageId': stageId,
    if (label.isNotEmpty) 'label': label,
  };
}

/// 一个包的地图（可选）。
class PackageMap {
  final List<MapNode> nodes;
  final String background;

  const PackageMap({this.nodes = const [], this.background = ''});

  static const PackageMap empty = PackageMap();

  bool get isEmpty => nodes.isEmpty;

  factory PackageMap.fromJson(Map<String, dynamic> json) {
    final raw = json['nodes'];
    return PackageMap(
      nodes: [
        if (raw is List)
          for (final e in raw)
            if (e is Map) MapNode.fromJson(Map<String, dynamic>.from(e)),
      ],
      background: (json['background'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
    'nodes': [for (final n in nodes) n.toJson()],
    if (background.isNotEmpty) 'background': background,
  };
}
