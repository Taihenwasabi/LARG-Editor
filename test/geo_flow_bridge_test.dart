import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:larg_editor/engine/ai/ai_types.dart';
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
const _aiCheck = '{"type":"text_answer","ai_points":["要点"]}';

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

  test('AiFailure 到桥错误码映射固定', () {
    expect(aiFailureCode(AiFailure.notConfigured), 'AI_NOT_CONFIGURED');
    expect(aiFailureCode(AiFailure.timeout), 'AI_TIMEOUT');
    expect(aiFailureCode(AiFailure.rateLimited), 'AI_RATELIMITED');
    expect(aiFailureCode(AiFailure.authFailed), 'AI_AUTHFAILED');
    expect(aiFailureCode(AiFailure.serverError), 'AI_SERVERERROR');
    expect(aiFailureCode(AiFailure.malformedResponse), 'AI_MALFORMEDRESPONSE');
    expect(aiFailureCode(AiFailure.rejectedByPolicy), 'AI_REJECTEDBYPOLICY');
    expect(aiFailureCode(AiFailure.unknown), 'AI_UNKNOWN');
  });

  test('aiPrepare 未配置返回 AI_NOT_CONFIGURED', () {
    _load({
      'basicInfo.json': _manifest,
      'stage/1.json': _stage,
      'check/a1.json': _aiCheck,
    });
    final result = _call({
      'op': 'aiPrepare',
      'checkId': 'a1',
      'question': 'q',
      'answer': 'a',
      'now': 1,
      'config': {},
    });
    expect(result['ok'], isFalse);
    expect(result['code'], 'AI_NOT_CONFIGURED');
  });

  test('aiConsume 失败码与映射一致', () {
    _load({
      'basicInfo.json': _manifest,
      'stage/1.json': _stage,
      'check/a1.json': _aiCheck,
    });
    String token() {
      final prepared = _call({
        'op': 'aiPrepare',
        'checkId': 'a1',
        'question': 'q',
        'answer': 'a',
        'now': 1,
        'config': {
          'baseUrl': 'https://x',
          'model': 'm',
          'apiKey': 'k',
        },
      });
      expect(prepared['ok'], isTrue, reason: jsonEncode(prepared));
      return prepared['token'] as String;
    }

    for (final probe in [
      (401, 'AI_AUTHFAILED'),
      (429, 'AI_RATELIMITED'),
      (0, 'AI_TIMEOUT'),
      (500, 'AI_SERVERERROR'),
      (200, 'AI_MALFORMEDRESPONSE'),
    ]) {
      final result = _call({
        'op': 'aiConsume',
        'token': token(),
        'statusCode': probe.$1,
        'body': '{}',
      });
      expect(result['ok'], isFalse);
      expect(result['code'], probe.$2, reason: jsonEncode(result));
    }
    final unknown = _call({
      'op': 'aiConsume',
      'token': '不存在',
      'statusCode': 200,
      'body': '{}',
    });
    expect(unknown['code'], 'AI_UNKNOWN');
  });
}
