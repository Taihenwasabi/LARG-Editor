/// 游戏包来源抽象。
///
/// 引擎核心只认这个接口，不直接依赖 `dart:io` —— 这样同一份引擎可以跑在
/// 文件系统（桌面）、内存（编辑器/测试）、小程序文件系统（JS 端）。
///
/// 具体实现见：
/// - `memory_package_source.dart`（纯内存，可跨平台）
/// - `filesystem_package_source.dart`（`dart:io`，只用于原生平台）
///
/// 约定：所有相对路径统一使用 `/` 分隔符，且相对于"包根目录"。
library;

import 'dart:typed_data';

/// 游戏包来源抽象。
abstract class PackageSource {
  /// 根目录（其下每个含 `basicInfo.json` 的子目录即一个包）。
  String get root;

  /// 扫描根目录，返回所有可用包名（目录名）。
  List<String> scanPackages();

  /// 指定包是否存在。
  bool packageExists(String packageName);

  /// 递归列出包内某目录下的所有文件，返回相对包根的路径（`/` 分隔）。
  /// 目录不存在时返回空列表。
  List<String> listFiles(String packageName, String relativeDir);

  /// 包内某文件是否存在。
  bool fileExists(String packageName, String relativePath);

  /// 读取文本内容（UTF-8）。
  String readText(String packageName, String relativePath);

  /// 读取二进制内容。
  Uint8List readBytes(String packageName, String relativePath);

  /// 文件字节数。
  int fileSize(String packageName, String relativePath);
}
