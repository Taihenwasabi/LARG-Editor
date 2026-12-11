/// 图片地图解析器（底图 + 图上像素坐标）。
library;

import 'dart:convert';

import '../engine_exception.dart';
import '../model/package_map.dart';
import '../source/package_source.dart';

class MapParser {
  MapParser._();

  static const String mapDir = 'map';
  static const String mapFile = 'map/map.json';

  static PackageMap parse(PackageSource source, String packageName) {
    if (!source.fileExists(packageName, mapFile)) {
      return PackageMap.empty;
    }
    final text = source.readText(packageName, mapFile);
    if (text.trim().isEmpty) return PackageMap.empty;
    final dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      throw PackageFormatException(
        '地图 JSON 非法: ${e.message}',
        source: mapFile,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw PackageFormatException('地图顶层应为对象', source: mapFile);
    }
    final map = PackageMap.fromJson(decoded);
    if (map.image.trim().isEmpty) {
      throw PackageFormatException('地图缺少底图 image 路径', source: mapFile);
    }
    if (map.width <= 0 || map.height <= 0) {
      throw PackageFormatException(
        '地图 width 与 height 必须大于 0（当前 ${map.width}×${map.height}）',
        source: mapFile,
      );
    }
    final nodeIds = <String>{};
    for (final node in map.nodes) {
      if (node.id.isEmpty) {
        throw PackageFormatException('地图节点缺少 id', source: mapFile);
      }
      if (!nodeIds.add(node.id)) {
        throw PackageFormatException(
          '地图节点 id 重复：${node.id}',
          source: mapFile,
        );
      }
      if (node.x < 0 || node.x > map.width || node.y < 0 || node.y > map.height) {
        throw PackageFormatException(
          '地图节点 ${node.id} 像素坐标超出图片范围',
          source: mapFile,
        );
      }
    }
    for (final path in map.paths) {
      if (path.id.isEmpty) {
        throw PackageFormatException('地图连线缺少 id', source: mapFile);
      }
      for (final nodeId in path.nodes) {
        if (!nodeIds.contains(nodeId)) {
          throw PackageFormatException(
            '地图连线 ${path.id} 引用了不存在的节点 $nodeId',
            source: mapFile,
          );
        }
      }
    }
    return map;
  }
}
