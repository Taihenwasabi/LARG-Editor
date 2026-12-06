/// 地理地图模型。
library;

class MapCenter {
  final double lat;
  final double lng;

  const MapCenter({this.lat = 0, this.lng = 0});

  factory MapCenter.fromJson(Map<String, dynamic> json) => MapCenter(
    lat: (json['lat'] as num?)?.toDouble() ?? 0,
    lng: (json['lng'] as num?)?.toDouble() ?? 0,
  );

  Map<String, dynamic> toJson() => {'lat': lat, 'lng': lng};
}

class MapNode {
  final String id;
  final double lat;
  final double lng;
  final String label;
  final String stageId;
  final String address;

  const MapNode({
    required this.id,
    required this.lat,
    required this.lng,
    this.label = '',
    this.stageId = '',
    this.address = '',
  });

  factory MapNode.fromJson(Map<String, dynamic> json) => MapNode(
    id: (json['id'] ?? '').toString(),
    lat: (json['lat'] as num?)?.toDouble() ?? 0,
    lng: (json['lng'] as num?)?.toDouble() ?? 0,
    label: (json['label'] ?? '').toString(),
    stageId: (json['stageId'] ?? '').toString(),
    address: (json['address'] ?? '').toString(),
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'lat': lat,
    'lng': lng,
    'label': label,
    'stageId': stageId,
    if (address.isNotEmpty) 'address': address,
  };
}

class MapPath {
  final String id;
  final List<String> nodes;

  const MapPath({required this.id, this.nodes = const []});

  factory MapPath.fromJson(Map<String, dynamic> json) => MapPath(
    id: (json['id'] ?? '').toString(),
    nodes: [
      if (json['nodes'] is List)
        for (final e in json['nodes'] as List)
          if (e != null) e.toString(),
    ],
  );

  Map<String, dynamic> toJson() => {'id': id, 'nodes': nodes};
}

class PackageMap {
  final String city;
  final double zoom;
  final MapCenter center;
  final List<MapNode> nodes;
  final List<MapPath> paths;

  const PackageMap({
    this.city = '',
    this.zoom = 0,
    this.center = const MapCenter(),
    this.nodes = const [],
    this.paths = const [],
  });

  static const PackageMap empty = PackageMap();

  bool get isEmpty => nodes.isEmpty && paths.isEmpty;

  factory PackageMap.fromJson(Map<String, dynamic> json) {
    final rawNodes = json['nodes'];
    final rawPaths = json['paths'];
    final rawCenter = json['center'];
    return PackageMap(
      city: (json['city'] ?? '').toString(),
      zoom: (json['zoom'] as num?)?.toDouble() ?? 0,
      center: rawCenter is Map
          ? MapCenter.fromJson(Map<String, dynamic>.from(rawCenter))
          : const MapCenter(),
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
    'city': city,
    'zoom': zoom,
    'center': center.toJson(),
    'nodes': [for (final n in nodes) n.toJson()],
    'paths': [for (final p in paths) p.toJson()],
  };
}
