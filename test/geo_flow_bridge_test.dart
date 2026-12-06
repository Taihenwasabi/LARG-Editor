import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:larg_editor/engine/bridge_protocol.dart';
import 'package:larg_editor/engine/model/check.dart';
import 'package:larg_editor/engine/model/game_package.dart';
import 'package:larg_editor/engine/model/manifest.dart';
import 'package:larg_editor/engine/model/package_flow.dart';
import 'package:larg_editor/engine/model/package_map.dart';
import 'package:larg_editor/engine/pack_doctor.dart';
import 'package:larg_editor/engine/security/license_verifier.dart';

Map<String, dynamic> _call(Map<String, dynamic> input) =>
    jsonDecode(dispatch(jsonEncode(input))) as Map<String, dynamic>;

Map<String, dynamic> _load(Map<String, String> files) {
  final result = _call(
    jsonDecode(jsonEncode({
      'op': 'load',
      'packName': 'p',
      'files': {
        for (final e in files.entries)
          e.key: [for (final b in utf8.encode(e.value)) b],
      },
    })) as Map<String, dynamic>,
  );
  expect(result['ok'], isTrue, reason: jsonEncode(result));
  return result;
}

const _manifest = '{"gameName":"t","Id":"p"}';
const _stage = '{"id":"s1","lines":[{"type":"narration","text":"x"}]}';
const _geo = '''
{"city":"测试","zoom":10,"center":{"lat":1.5,"lng":2.5},
 "nodes":[{"id":"n1","lat":1.5,"lng":2.5,"label":"启程","stageId":"s1","address":"甲"}],
 "paths":[{"id":"walk","nodes":["n1"]}]}''';
const _flow =
    '{"background":"bg","nodes":[{"id":"f1","x":1,"y":2,"layer":3,"stageId":"s1"}]}';

GamePackage _package({PackageMap? map, PackageFlow? flow}) => GamePackage(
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
  stages: const [],
  checks: const <String, Check>{},
  map: map ?? PackageMap.empty,
  flow: flow ?? PackageFlow.empty,
  license: const LicenseResult(ok: false, status: 'FAILED', detail: ''),
  elapsedMs: 0,
);

void main() {
  test('PackDoctor 报出地理坐标越界', () {
    final report = PackDoctor.inspect(
      _package(
        map: PackageMap(
          nodes: [const MapNode(id: 'n1', lat: 91, lng: 0)],
        ),
      ),
    );
    expect(report.issues.map((e) => e.code), contains('geo.coordRange'));
  });

  test('桥 load 同时带出地理地图与剧情网格', () {
    final loaded = _load({
      'basicInfo.json': _manifest,
      'stage/1.json': _stage,
      'map/map.json': _geo,
      'flow/flow.json': _flow,
    });
    expect(loaded['map']['city'], '测试');
    expect(loaded['map']['paths'][0]['nodes'], ['n1']);
    expect(loaded['flow']['nodes'][0]['x'], 1);
    expect(loaded['flow']['nodes'][0]['layer'], 3);
  });

  test('桥 map op 返回地理地图', () {
    _load({
      'basicInfo.json': _manifest,
      'stage/1.json': _stage,
      'map/map.json': _geo,
      'flow/flow.json': _flow,
    });
    final mapped = _call({'op': 'map'});
    expect(mapped['ok'], isTrue);
    expect(mapped['map']['nodes'][0]['lat'], 1.5);
    expect(mapped['map']['center']['lng'], 2.5);
  });

  test('桥 flow op 返回网格剧情图', () {
    _load({
      'basicInfo.json': _manifest,
      'stage/1.json': _stage,
      'map/map.json': _geo,
      'flow/flow.json': _flow,
    });
    final flowed = _call({'op': 'flow'});
    expect(flowed['ok'], isTrue);
    expect(flowed['flow']['background'], 'bg');
    expect(flowed['flow']['nodes'][0]['y'], 2);
    expect(flowed['flow']['nodes'][0]['layer'], 3);
  });
}
