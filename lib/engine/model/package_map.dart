/// 图片地图模型（底图 + 图上像素坐标）。
library;

class MapNode {
  final String id;
  final String label;
  final double x;
  final double y;
  final String stageId;
  final String address;

  const MapNode({
    required this.id,
    required this.x,
    required this.y,
    this.label = '',
    this.stageId = '',
    this.address = '',
  });

  factory MapNode.fromJson(Map<String, dynamic> json) => MapNode(
    id: (json['id'] ?? '').toString(),
    label: (json['label'] ?? '').toString(),
    x: (json['x'] as num?)?.toDouble() ?? 0,
    y: (json['y'] as num?)?.toDouble() ?? 0,
    stageId: (json['stageId'] ?? '').toString(),
    address: (json['address'] ?? '').toString(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'x': x,
    'y': y,
    'stageId': stageId,
    if (address.isNotEmpty) 'address': address,
  };
}

class MapPath {
  final String id;
  final String name;
  final List<String> nodes;

  const MapPath({required this.id, this.name = '', this.nodes = const []});

  factory MapPath.fromJson(Map<String, dynamic> json) => MapPath(
    id: (json['id'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    nodes: [
      if (json['nodes'] is List)
        for (final e in json['nodes'] as List)
          if (e != null) e.toString(),
    ],
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    if (name.isNotEmpty) 'name': name,
    'nodes': nodes,
  };
}

class PackageMap {
  final String image;
  final double width;
  final double height;
  final List<MapNode> nodes;
  final List<MapPath> paths;

  const PackageMap({
    this.image = '',
    this.width = 0,
    this.height = 0,
    this.nodes = const [],
    this.paths = const [],
  });

  static const PackageMap empty = PackageMap();

  bool get isEmpty => nodes.isEmpty && paths.isEmpty;

  factory PackageMap.fromJson(Map<String, dynamic> json) {
    final rawNodes = json['nodes'];
    final rawPaths = json['paths'];
    return PackageMap(
      image: (json['image'] ?? '').toString(),
      width: (json['width'] as num?)?.toDouble() ?? 0,
      height: (json['height'] as num?)?.toDouble() ?? 0,
      nodes: [
        if (rawNodes is List)
          for (final e in rawNodes)
            if (e is Map) MapNode.fromJson(Map<String, dynamic>.from(e)),
      ],
      paths: [
        if (rawPaths is List)
          for (final e in rawPaths)
            if (e is Map) MapPath.fromJson(Map<String, dynamic>.from(e)),
      ],
    );
  }

  Map<String, dynamic> toJson() => {
    'image': image,
    'width': width,
    'height': height,
    'nodes': [for (final n in nodes) n.toJson()],
    'paths': [for (final p in paths) p.toJson()],
  };
}
