/// 剧情网格模型。
library;

class FlowNode {
  final String id;
  final int x;
  final int y;
  final int layer;
  final String stageId;
  final String label;

  const FlowNode({
    required this.id,
    required this.x,
    required this.y,
    this.layer = 0,
    this.stageId = '',
    this.label = '',
  });

  factory FlowNode.fromJson(Map<String, dynamic> json) => FlowNode(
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

class PackageFlow {
  final String background;
  final List<FlowNode> nodes;

  const PackageFlow({this.background = '', this.nodes = const []});

  static const PackageFlow empty = PackageFlow();

  bool get isEmpty => nodes.isEmpty;

  factory PackageFlow.fromJson(Map<String, dynamic> json) {
    final raw = json['nodes'];
    return PackageFlow(
      background: (json['background'] ?? '').toString(),
      nodes: [
        if (raw is List)
          for (final e in raw)
            if (e is Map) FlowNode.fromJson(Map<String, dynamic>.from(e)),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'nodes': [for (final n in nodes) n.toJson()],
    if (background.isNotEmpty) 'background': background,
  };
}
