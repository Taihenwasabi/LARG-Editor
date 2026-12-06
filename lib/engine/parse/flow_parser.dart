/// 剧情网格解析器。
library;

import 'dart:convert';

import '../engine_exception.dart';
import '../model/package_flow.dart';
import '../source/package_source.dart';

class FlowParser {
  FlowParser._();

  static const String flowDir = 'flow';
  static const String flowFile = 'flow/flow.json';

  static PackageFlow parse(PackageSource source, String packageName) {
    if (!source.fileExists(packageName, flowFile)) {
      return PackageFlow.empty;
    }
    final text = source.readText(packageName, flowFile);
    if (text.trim().isEmpty) return PackageFlow.empty;
    final dynamic decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException catch (e) {
      throw PackageFormatException(
        '剧情网格 JSON 非法: ${e.message}',
        source: flowFile,
      );
    }
    if (decoded is! Map<String, dynamic>) {
      throw PackageFormatException('剧情网格顶层应为对象', source: flowFile);
    }
    return PackageFlow.fromJson(decoded);
  }
}
