import 'package:flutter_test/flutter_test.dart';
import 'package:larg_editor/engine/engine_exception.dart';
import 'package:larg_editor/engine/package_io.dart';

void main() {
  group('路径清洗', () {
    test('正常路径保留', () {
      expect(sanitizeRelativePath('stage/1启程.json'), 'stage/1启程.json');
      expect(sanitizeRelativePath('assets/picture/a.png'), 'assets/picture/a.png');
    });

    test('拒绝穿越与绝对路径', () {
      expect(sanitizeRelativePath('../etc/passwd'), isNull);
      expect(sanitizeRelativePath('a/../../b'), isNull);
      expect(sanitizeRelativePath('/etc/passwd'), isNull);
      expect(sanitizeRelativePath(r'C:\Windows\x'), isNull);
    });

    test('拒绝控制字符（含 NUL）', () {
      expect(sanitizeRelativePath('a\u0000b.json'), isNull);
      expect(sanitizeRelativePath('a\u001Fb.json'), isNull);
    });

    test('拒绝 Windows 保留名', () {
      expect(sanitizeRelativePath('stage/CON.json'), isNull);
      expect(sanitizeRelativePath('NUL'), isNull);
      expect(sanitizeRelativePath('a/aux/b.json'), isNull);
    });

    test('拒绝超长段与超长总路径', () {
      expect(sanitizeRelativePath('a' * 200), isNull);
      final deep = List.filled(100, 'abcdefghij').join('/');
      expect(sanitizeRelativePath(deep), isNull);
    });

    test('点段被折叠', () {
      expect(sanitizeRelativePath('./a/./b.json'), 'a/b.json');
    });
  });

  group('打包侧拒绝非法键', () {
    test('含穿越的键直接抛错，不静默丢弃', () {
      expect(
        () => packToZipBytes({'../evil.json': [1, 2, 3]}),
        throwsA(isA<PackageFormatException>()),
      );
    });

    test('合法键能正常打包并回读', () {
      final zip = packToZipBytes({
        'basicInfo.json': [1, 2, 3],
        'stage/1.json': [4, 5],
      });
      final files = unpackZipBytes(zip);
      expect(files.keys, containsAll(['basicInfo.json', 'stage/1.json']));
    });
  });
}
