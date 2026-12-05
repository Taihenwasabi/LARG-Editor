/// 基于本地文件系统的包来源（仅原生平台）。
///
/// 这里才允许出现 `dart:io`。小程序/Web 端不要引用本文件。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:larg_editor/engine/source/package_source.dart';

/// 基于本地文件系统的来源实现。
class FilesystemPackageSource implements PackageSource {
  /// 判定一个目录是否为游戏包的标志文件名。
  static const String manifestFileName = 'basicInfo.json';

  @override
  final String root;

  FilesystemPackageSource(this.root);

  String _abs(String packageName, String relativePath) {
    final normalized = relativePath.replaceAll('/', Platform.pathSeparator);
    return '$root${Platform.pathSeparator}$packageName'
        '${Platform.pathSeparator}$normalized';
  }

  /// 包根目录绝对路径。
  String packageRoot(String packageName) =>
      '$root${Platform.pathSeparator}$packageName';

  @override
  List<String> scanPackages() {
    final rootDir = Directory(root);
    if (!rootDir.existsSync()) return const [];
    final result = <String>[];
    for (final entity in rootDir.listSync()) {
      if (entity is! Directory) continue;
      final name = entity.path.split(Platform.pathSeparator).last;
      final manifest = File(
        '${entity.path}${Platform.pathSeparator}$manifestFileName',
      );
      if (manifest.existsSync()) result.add(name);
    }
    result.sort();
    return result;
  }

  @override
  bool packageExists(String packageName) =>
      Directory(packageRoot(packageName)).existsSync();

  @override
  List<String> listFiles(String packageName, String relativeDir) {
    final pkgRoot = packageRoot(packageName);
    final dirPath = relativeDir.isEmpty
        ? pkgRoot
        : '$pkgRoot${Platform.pathSeparator}'
              '${relativeDir.replaceAll('/', Platform.pathSeparator)}';
    final dir = Directory(dirPath);
    if (!dir.existsSync()) return const [];
    final result = <String>[];
    for (final entity in dir.listSync(recursive: true)) {
      if (entity is! File) continue;
      var rel = entity.path.substring(pkgRoot.length);
      while (rel.startsWith(Platform.pathSeparator)) {
        rel = rel.substring(1);
      }
      result.add(rel.replaceAll(Platform.pathSeparator, '/'));
    }
    result.sort();
    return result;
  }

  @override
  bool fileExists(String packageName, String relativePath) =>
      File(_abs(packageName, relativePath)).existsSync();

  @override
  String readText(String packageName, String relativePath) =>
      File(_abs(packageName, relativePath)).readAsStringSync();

  @override
  Uint8List readBytes(String packageName, String relativePath) =>
      File(_abs(packageName, relativePath)).readAsBytesSync();

  @override
  int fileSize(String packageName, String relativePath) =>
      File(_abs(packageName, relativePath)).lengthSync();
}
