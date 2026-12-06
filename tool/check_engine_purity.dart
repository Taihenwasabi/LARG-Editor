import 'dart:io';

const _allowedFiles = {
  'lib/engine/source/filesystem_package_source.dart',
};

const _forbidden = ['dart:io', 'package:flutter/'];

int main() {
  final dir = Directory('lib/engine');
  if (!dir.existsSync()) {
    stderr.writeln('找不到 lib/engine');
    return 2;
  }
  var bad = 0;
  final files = dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));
  for (final file in files) {
    final rel = file.path.replaceAll('\\', '/');
    if (_allowedFiles.contains(rel)) continue;
    final lines = file.readAsLinesSync();
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('import ') && !line.startsWith('export ')) continue;
      for (final token in _forbidden) {
        if (line.contains(token)) {
          stderr.writeln('$rel:${i + 1} 引擎不允许依赖 $token');
          bad++;
        }
      }
    }
  }
  if (bad == 0) {
    stdout.writeln('引擎纯度检查通过：${files.length} 个文件');
    return 0;
  }
  stderr.writeln('引擎纯度检查失败：$bad 处');
  return 1;
}
