/// 地理地图解析器。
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
    for (final node in map.nodes) {
      if (node.lat < -90 || node.lat > 90 || node.lng < -180 || node.lng > 180) {
        throw PackageFormatException(
          '地图节点「${node.id}」经纬度超出范围',
          source: mapFile,
        );
      }
    }
    return map;
  }
}
