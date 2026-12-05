/// Route 解析器：`routes/*.json` → `Map<id, Route>`。
///
/// 目录不存在时返回空表（老包没有路线是合法的）。
library;

import 'dart:convert';

import '../engine_exception.dart';
import '../engine_log.dart';
import '../model/route.dart';
import '../source/package_source.dart';

class RouteParser {
  RouteParser._();

  static const String routeDir = 'routes';

  static Map<String, Route> parse(PackageSource source, String packageName) {
    final files = source
        .listFiles(packageName, routeDir)
        .where((p) => p.toLowerCase().endsWith('.json'))
        .toList()
      ..sort();
    if (files.isEmpty) return const {};

    final routes = <String, Route>{};
    for (final path in files) {
      final fileName = path.split('/').last;
      final text = source.readText(packageName, path);
      if (text.trim().isEmpty) {
        EngineLog.warn('routes/$fileName 为空文件，跳过');
        continue;
      }
      final dynamic decoded;
      try {
        decoded = jsonDecode(text);
      } on FormatException catch (e) {
        throw PackageFormatException(
          'route JSON 非法: ${e.message}',
          source: path,
        );
      }
      if (decoded is! Map<String, dynamic>) {
        throw PackageFormatException('route 顶层应为对象', source: path);
      }
      final baseName = _baseName(fileName);
      routes[baseName] = Route.fromJson(baseName, decoded);
    }
    EngineLog.log(
      'route x${routes.length}: '
      '${routes.values.map((r) => '${r.id}(${r.nodes.length})').join(' ')}',
    );
    return routes;
  }

  static String _baseName(String fileName) {
    final dot = fileName.lastIndexOf('.');
    return dot > 0 ? fileName.substring(0, dot) : fileName;
  }
}
