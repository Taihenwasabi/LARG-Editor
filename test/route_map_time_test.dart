import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:larg_editor/engine/engine_exception.dart';
import 'package:larg_editor/engine/model/check.dart';
import 'package:larg_editor/engine/model/game_package.dart';
import 'package:larg_editor/engine/model/manifest.dart';
import 'package:larg_editor/engine/model/route.dart';
import 'package:larg_editor/engine/model/save_state.dart';
import 'package:larg_editor/engine/model/stage.dart';
import 'package:larg_editor/engine/package_loader.dart';
import 'package:larg_editor/engine/pack_doctor.dart';
import 'package:larg_editor/engine/security/license_verifier.dart';
import 'package:larg_editor/engine/session_runner.dart';
import 'package:larg_editor/engine/source/memory_package_source.dart';

Uint8List _b(String s) => Uint8List.fromList(utf8.encode(s));

MemoryPackageSource _src(Map<String, String> files) => MemoryPackageSource(
  root: 'memory',
  files: {
    'p': {for (final e in files.entries) e.key: _b(e.value)},
  },
);

const _manifest = '{"gameName":"t","Id":"p"}';

String _stage(String id, {String cps = '[]'}) =>
    '{"id":"$id","lines":[{"type":"narration","text":"x","lineId":"l1"}],"checkpoint":$cps}';

void main() {
  group('路线解析与校验', () {
    test('解析 routes/*.json', () {
      final source = _src({
        'basicInfo.json': _manifest,
        'stage/1.json': _stage('s1'),
        'routes/main.json': '{"id":"main","name":"主线","nodes":["s1"]}',
      });
      final pkg = PackageLoader(source: source).load('p');
      expect(pkg.routes.keys, ['main']);
      expect(pkg.routes['main']!.nodes, ['s1']);
    });

    test('路线指向不存在关卡会被自检报出', () {
      final source = _src({
        'basicInfo.json': _manifest,
        'stage/1.json': _stage('s1'),
        'routes/bad.json': '{"id":"bad","name":"坏","nodes":["s1","ghost"]}',
      });
      final pkg = PackageLoader(source: source).load('p');
      final report = PackDoctor.inspect(pkg);
      expect(
        report.issues.map((i) => i.code),
        contains('route.missingStage'),
      );
    });

    test('相邻两跳无选项相连会被报出', () {
      final source = _src({
        'basicInfo.json': _manifest,
        'stage/1.json': _stage('s1'),
        'stage/2.json': _stage('s2'),
        'routes/bad.json': '{"id":"bad","name":"断","nodes":["s1","s2"]}',
      });
      final pkg = PackageLoader(source: source).load('p');
      final report = PackDoctor.inspect(pkg);
      expect(
        report.issues.map((i) => i.code),
        contains('route.brokenEdge'),
      );
    });

    test('坏的路线 JSON 抛格式错误', () {
      final source = _src({
        'basicInfo.json': _manifest,
        'stage/1.json': _stage('s1'),
        'routes/x.json': '{bad',
      });
      expect(
        () => PackageLoader(source: source).load('p'),
        throwsA(isA<PackageFormatException>()),
      );
    });
  });

  group('图片地图解析与校验', () {
    test('解析 map/map.json', () {
      final source = _src({
        'basicInfo.json': _manifest,
        'stage/1.json': _stage('s1'),
        'map/map.json': '''
{"image":"assets/picture/map.png","width":800,"height":600,
 "nodes":[{"id":"n1","label":"启程","x":120,"y":240,"stageId":"s1","address":"外滩"}],
 "paths":[{"id":"walk","name":"主路","nodes":["n1"]}]}''',
      });
      final pkg = PackageLoader(source: source).load('p');
      expect(pkg.map.image, 'assets/picture/map.png');
      expect(pkg.map.width, 800);
      expect(pkg.map.height, 600);
      expect(pkg.map.nodes.single.x, 120);
      expect(pkg.map.nodes.single.y, 240);
      expect(pkg.map.nodes.single.address, '外滩');
      expect(pkg.map.paths.single.name, '主路');
      expect(pkg.map.paths.single.nodes, ['n1']);
    });

    test('没有地图不报错', () {
      final source = _src({
        'basicInfo.json': _manifest,
        'stage/1.json': _stage('s1'),
      });
      final pkg = PackageLoader(source: source).load('p');
      expect(pkg.map.isEmpty, isTrue);
    });

    test('节点绑定不存在的关卡会被自检报出', () {
      final source = _src({
        'basicInfo.json': _manifest,
        'stage/1.json': _stage('s1'),
        'map/map.json':
            '{"image":"assets/picture/map.png","width":800,"height":600,'
            '"nodes":[{"id":"n1","x":10,"y":20,"stageId":"ghost"}]}',
      });
      final pkg = PackageLoader(source: source).load('p');
      expect(
        PackDoctor.inspect(pkg).issues.map((i) => i.code),
        contains('map.nodeStage'),
      );
    });

    test('缺 image 或尺寸非法抛格式错误', () {
      for (final bad in [
        '{"width":800,"height":600,"nodes":[]}',
        '{"image":"assets/picture/map.png","width":0,"height":600,"nodes":[]}',
        '{"image":"assets/picture/map.png","width":800,"height":0,"nodes":[]}',
      ]) {
        final source = _src({
          'basicInfo.json': _manifest,
          'stage/1.json': _stage('s1'),
          'map/map.json': bad,
        });
        expect(
          () => PackageLoader(source: source).load('p'),
          throwsA(isA<PackageFormatException>()),
          reason: bad,
        );
      }
    });

    test('像素坐标越界抛格式错误', () {
      for (final bad in [
        '{"image":"a.png","width":800,"height":600,'
            '"nodes":[{"id":"n1","x":801,"y":10}]}',
        '{"image":"a.png","width":800,"height":600,'
            '"nodes":[{"id":"n1","x":10,"y":601}]}',
        '{"image":"a.png","width":800,"height":600,'
            '"nodes":[{"id":"n1","x":-1,"y":10}]}',
      ]) {
        final source = _src({
          'basicInfo.json': _manifest,
          'stage/1.json': _stage('s1'),
          'map/map.json': bad,
        });
        expect(
          () => PackageLoader(source: source).load('p'),
          throwsA(isA<PackageFormatException>()),
          reason: bad,
        );
      }
    });

    test('重复 id 与断链连线抛格式错误', () {
      for (final bad in [
        '{"image":"a.png","width":800,"height":600,'
            '"nodes":[{"id":"n1","x":10,"y":10},{"id":"n1","x":20,"y":20}]}',
        '{"image":"a.png","width":800,"height":600,"nodes":[{"id":"n1","x":10,"y":10}],'
            '"paths":[{"id":"walk","nodes":["ghost"]}]}',
      ]) {
        final source = _src({
          'basicInfo.json': _manifest,
          'stage/1.json': _stage('s1'),
          'map/map.json': bad,
        });
        expect(
          () => PackageLoader(source: source).load('p'),
          throwsA(isA<PackageFormatException>()),
          reason: bad,
        );
      }
    });

    test('底图文件不存在会被自检报出', () {
      final source = _src({
        'basicInfo.json': _manifest,
        'stage/1.json': _stage('s1'),
        'map/map.json':
            '{"image":"assets/picture/ghost.png","width":800,"height":600,'
            '"nodes":[{"id":"n1","x":10,"y":20,"stageId":"s1"}]}',
      });
      final pkg = PackageLoader(source: source).load('p');
      expect(
        PackDoctor.inspect(pkg).issues.map((i) => i.code),
        contains('map.imagePath'),
      );
    });
  });

  group('剧情网格解析与校验', () {
    test('解析 flow/flow.json', () {
      final source = _src({
        'basicInfo.json': _manifest,
        'stage/1.json': _stage('s1'),
        'flow/flow.json': '''
{"background":"","nodes":[
  {"id":"f1","x":1,"y":2,"layer":3,"stageId":"s1","label":"启程"}]}''',
      });
      final pkg = PackageLoader(source: source).load('p');
      expect(pkg.flow.nodes.single.x, 1);
      expect(pkg.flow.nodes.single.y, 2);
      expect(pkg.flow.nodes.single.layer, 3);
      expect(pkg.flow.isEmpty, isFalse);
    });

    test('没有 flow 不报错', () {
      final source = _src({
        'basicInfo.json': _manifest,
        'stage/1.json': _stage('s1'),
      });
      expect(PackageLoader(source: source).load('p').flow.isEmpty, isTrue);
    });

    test('flow 节点绑定不存在的关卡会被自检报出', () {
      final source = _src({
        'basicInfo.json': _manifest,
        'stage/1.json': _stage('s1'),
        'flow/flow.json':
            '{"nodes":[{"id":"f1","x":0,"y":0,"stageId":"ghost"}]}',
      });
      expect(
        PackDoctor.inspect(
          PackageLoader(source: source).load('p'),
        ).issues.map((i) => i.code),
        contains('flow.nodeStage'),
      );
    });
  });

  group('时间条件', () {
    final night = DateTime(2026, 12, 5, 23, 30);
    final noon = DateTime(2026, 12, 5, 12, 0);

    test('时段（不跨夜）', () {
      expect(
        ConditionEvaluator.evaluate('time.window:09:00-18:00', {}, now: noon),
        isTrue,
      );
      expect(
        ConditionEvaluator.evaluate('time.window:09:00-18:00', {}, now: night),
        isFalse,
      );
    });

    test('时段跨夜', () {
      expect(
        ConditionEvaluator.evaluate('time.window:22:00-06:00', {}, now: night),
        isTrue,
      );
      expect(
        ConditionEvaluator.evaluate('time.window:22:00-06:00', {}, now: noon),
        isFalse,
      );
    });

    test('日期前后', () {
      expect(
        ConditionEvaluator.evaluate('date.after:2026-12-01', {}, now: night),
        isTrue,
      );
      expect(
        ConditionEvaluator.evaluate('date.before:2026-12-05', {}, now: night),
        isFalse,
      );
    });

    test('星期', () {
      expect(
        ConditionEvaluator.evaluate('weekday:sat,sun', {}, now: night),
        isTrue,
        reason: '2026-12-05 是周六',
      );
      expect(
        ConditionEvaluator.evaluate('weekday:mon', {}, now: night),
        isFalse,
      );
    });

    test('没注入时间时时间条件不成立', () {
      expect(
        ConditionEvaluator.evaluate('time.window:00:00-23:59', {}),
        isFalse,
      );
    });

    test('时间条件与物品条件混写', () {
      expect(
        ConditionEvaluator.evaluate(
          'map>=1 && time.window:22:00-06:00',
          {'map': 1},
          now: night,
        ),
        isTrue,
      );
    });

    test('时间条件不会被当成物品引用', () {
      expect(
        ConditionEvaluator.referencedItems('time.window:22:00-06:00 && map>=1'),
        ['map'],
      );
    });
  });

  group('跟随路线', () {
    GamePackage packWithRoute({
      required List<String> nodes,
      required List<Stage> stages,
    }) => GamePackage(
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
      ),
      stages: stages,
      checks: const <String, Check>{},
      items: const {},
      routes: {'r': Route(id: 'r', name: 'r', nodes: nodes)},
      assets: const [],
      license: const LicenseResult(ok: false, status: 'FAILED', detail: ''),
      elapsedMs: 0,
    );

    Stage st(String id, List<Checkpoint> cps) => Stage(
      id: id,
      order: 0,
      sourceFile: '$id.json',
      lines: [const StageLine(type: 'narration', text: 'x', id: 'l1')],
      checkpoints: cps,
    );

    test('跟随路线时只显示能接上下一跳的选项', () {
      final pack = packWithRoute(
        nodes: ['s1', 's2'],
        stages: [
          st('s1', [
            const Checkpoint(text: '主线', next: 's2'),
            const Checkpoint(text: '岔开', next: 's3'),
          ]),
          st('s2', []),
          st('s3', []),
        ],
      );
      final runner = SessionRunner(pack);
      runner.followRoute(pack.routes['r']!);
      while (runner.advance()) {}
      final visible = runner.visibleCheckpoints();
      expect(visible.length, 1);
      expect(visible.single.next, 's2');
    });

    test('选完主线后 routeIndex 前进', () {
      final pack = packWithRoute(
        nodes: ['s1', 's2'],
        stages: [
          st('s1', [const Checkpoint(text: '走', next: 's2')]),
          st('s2', []),
        ],
      );
      final runner = SessionRunner(pack);
      runner.followRoute(pack.routes['r']!);
      while (runner.advance()) {}
      runner.choose(runner.visibleCheckpoints().single);
      expect(runner.routeIndex, 1);
      expect(runner.state.stageId, 's2');
    });

    test('路线与位置随存档往返', () {
      final pack = packWithRoute(
        nodes: ['s1', 's2'],
        stages: [
          st('s1', [const Checkpoint(text: '走', next: 's2')]),
          st('s2', []),
        ],
      );
      final runner = SessionRunner(pack);
      runner.followRoute(pack.routes['r']!);
      while (runner.advance()) {}
      runner.choose(runner.visibleCheckpoints().single);
      final save = runner.toSave(packageId: 'p', savedAt: 1);
      final back = SessionRunner.fromSave(pack, save);
      expect(back.route?.id, 'r');
      expect(back.routeIndex, 1);
    });

    test('路线走断时标记 routeBroken 并回退到全部选项', () {
      final pack = packWithRoute(
        nodes: ['s1', 's2'],
        stages: [
          st('s1', [const Checkpoint(text: '只有另一条', next: 's3')]),
          st('s2', []),
          st('s3', []),
        ],
      );
      final runner = SessionRunner(pack);
      runner.followRoute(pack.routes['r']!);
      while (runner.advance()) {}
      expect(runner.visibleCheckpoints().length, 1);
      expect(runner.routeBroken, isTrue);
    });
  });

  group('存档携带路线与时间', () {
    test('往返保留 routeId / evalAt', () {
      final save = SaveState(
        packageId: 'p',
        stageId: 's1',
        routeId: 'main',
        routeIndex: 2,
        evalAt: 123456,
        savedAt: 1,
      );
      final back = SaveState.fromJson(save.toJson());
      expect(back.routeId, 'main');
      expect(back.routeIndex, 2);
      expect(back.evalAt, 123456);
    });
  });
}
