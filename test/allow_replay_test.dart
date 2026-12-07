import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:larg_editor/engine/bridge_protocol.dart';
import 'package:larg_editor/engine/engine_exception.dart';
import 'package:larg_editor/engine/model/check.dart';
import 'package:larg_editor/engine/model/game_package.dart';
import 'package:larg_editor/engine/model/manifest.dart';
import 'package:larg_editor/engine/pack_doctor.dart';
import 'package:larg_editor/engine/package_loader.dart';
import 'package:larg_editor/engine/security/license_verifier.dart';
import 'package:larg_editor/engine/source/memory_package_source.dart';
import 'package:larg_editor/page/editor/editor_models.dart';

Uint8List _b(String s) => Uint8List.fromList(utf8.encode(s));

MemoryPackageSource _src(String manifest) => MemoryPackageSource(
  root: 'memory',
  files: {
    'p': {
      'basicInfo.json': _b(manifest),
      'stage/1.json': _b('{"id":"s1","lines":[{"type":"narration","text":"x"}]}'),
    },
  },
);

Map<String, dynamic> _call(Map<String, dynamic> input) =>
    jsonDecode(dispatch(jsonEncode(input))) as Map<String, dynamic>;

Map<String, dynamic> _load(String manifest) {
  final result = _call({
    'op': 'load',
    'packName': 'p',
    'files': {
      'basicInfo.json': [for (final b in utf8.encode(manifest)) b],
      'stage/1.json': [
        for (final b in utf8.encode(
          '{"id":"s1","lines":[{"type":"narration","text":"x"}]}',
        ))
          b,
      ],
    },
  });
  expect(result['ok'], isTrue, reason: jsonEncode(result));
  return result;
}

void main() {
  group('allowReplay 解析', () {
    test('缺字段按 1', () {
      final pkg = PackageLoader(source: _src('{"gameName":"t","Id":"p"}')).load('p');
      expect(pkg.manifest.allowReplay, 1);
    });

    test('显式 1 与 0 原样解析', () {
      for (final value in [1, 0]) {
        final pkg = PackageLoader(
          source: _src('{"gameName":"t","Id":"p","allowReplay":$value}'),
        ).load('p');
        expect(pkg.manifest.allowReplay, value);
      }
    });

    test('非法值报包错误，不静默吞', () {
      for (final raw in ['2', '-1', '1.5', '"1"', 'true', '{}', '[]']) {
        expect(
          () => PackageLoader(
            source: _src(
              '{"gameName":"t","Id":"p","allowReplay":$raw}',
            ),
          ).load('p'),
          throwsA(
            isA<PackageFormatException>().having(
              (e) => e.message,
              'message',
              contains('allowReplay'),
            ),
          ),
          reason: 'raw=$raw',
        );
      }
    });

    test('自检报出非法值', () {
      final pkg = GamePackage(
        name: 'p',
        rootPath: '',
        manifest: const Manifest(
          gameName: 't',
          introduction: '',
          buttonCoordinates: [],
          price: '',
          createTime: '',
          ageAppropriateness: '',
          publicKey: '',
          artStyle: '',
          allowReplay: 7,
        ),
        stages: const [],
        checks: const <String, Check>{},
        license: const LicenseResult(ok: false, status: 'FAILED', detail: ''),
        elapsedMs: 0,
      );
      expect(
        PackDoctor.inspect(pkg).issues.map((i) => i.code),
        contains('manifest.allowReplay'),
      );
    });
  });

  group('allowReplay 桥返回', () {
    test('load 返回数字 1 / 0', () {
      expect(_load('{"gameName":"t","Id":"p"}')['allowReplay'], 1);
      final off = _load('{"gameName":"t","Id":"p","allowReplay":0}');
      expect(off['allowReplay'], isA<int>());
      expect(off['allowReplay'], 0);
    });

    test('非法值经桥报 PACK_INVALID', () {
      final result = _call({
        'op': 'load',
        'packName': 'p',
        'files': {
          'basicInfo.json': [
            for (final b in utf8.encode(
              '{"gameName":"t","Id":"p","allowReplay":2}',
            ))
              b,
          ],
        },
      });
      expect(result['ok'], isFalse);
      expect(result['code'], 'PACK_INVALID');
    });
  });

  group('allowReplay 编辑器持久化', () {
    test('缺字段补 1，显式 0 原样导出', () {
      expect(EditableManifest.fromJson({'gameName': 't'}).allowReplay, 1);
      final m = EditableManifest.fromJson({'allowReplay': 0});
      expect(m.allowReplay, 0);
      expect(m.toJson()['allowReplay'], 0);
      expect(EditableManifest().toJson()['allowReplay'], 1);
    });

    test('往返保留未知字段', () {
      final m = EditableManifest.fromJson({
        'gameName': 't',
        'allowReplay': 0,
        'customThing': 'keep',
      });
      expect(m.toJson()['customThing'], 'keep');
      expect(m.clone().allowReplay, 0);
    });
  });
}
