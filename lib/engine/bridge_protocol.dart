/// 小程序桥协议：JSON 进、JSON 出。
library;

import 'dart:convert';
import 'dart:typed_data';

import 'ai/ai_judge.dart';
import 'ai/ai_prompt.dart';
import 'ai/ai_types.dart';
import 'model/save_state.dart';
import 'package_loader.dart';
import 'save_sync.dart';
import 'session_runner.dart';
import 'source/memory_package_source.dart';

class BridgeError {
  static const String packInvalid = 'PACK_INVALID';
  static const String notLoaded = 'NOT_LOADED';
  static const String badOp = 'BAD_OP';
  static const String optionGone = 'OPTION_GONE';
  static const String saveStageMissing = 'SAVE_STAGE_MISSING';
  static const String internal = 'INTERNAL';
}

String _ok(Map<String, dynamic> extra) => jsonEncode({'ok': true, ...extra});

String _fail(String code, String reason) =>
    jsonEncode({'ok': false, 'code': code, 'reason': reason});

const Map<AiFailure, String> _aiFailureCodes = {
  AiFailure.notConfigured: 'AI_NOT_CONFIGURED',
  AiFailure.timeout: 'AI_TIMEOUT',
  AiFailure.rateLimited: 'AI_RATELIMITED',
  AiFailure.authFailed: 'AI_AUTHFAILED',
  AiFailure.serverError: 'AI_SERVERERROR',
  AiFailure.malformedResponse: 'AI_MALFORMEDRESPONSE',
  AiFailure.rejectedByPolicy: 'AI_REJECTEDBYPOLICY',
  AiFailure.unknown: 'AI_UNKNOWN',
};

String aiFailureCode(AiFailure failure) => _aiFailureCodes[failure]!;

const int _maxInputBytes = 2 * 1024 * 1024;

String dispatch(String inputJson) {
  if (inputJson.length > _maxInputBytes) {
    return _fail('INPUT_TOO_LARGE', '入参过大（超过 2MB）');
  }
  try {
    final input = jsonDecode(inputJson) as Map<String, dynamic>;
    final op = input['op'] as String? ?? '';
    final store = _StateStore.instance;

    switch (op) {
      case 'load':
        final name = (input['packName'] ?? 'pack').toString();
        final rawFiles = input['files'] as Map<String, dynamic>? ?? const {};
        final files = <String, Uint8List>{};
        for (final entry in rawFiles.entries) {
          final raw = entry.value;
          if (raw is! List) continue;
          files[entry.key] = Uint8List.fromList(
            [for (final e in raw) (e as num).toInt()],
          );
        }
        try {
          final source = MemoryPackageSource(root: 'memory', files: {name: files});
          final pack = PackageLoader(source: source).load(name);
          store.pack = pack;
          store.runner = SessionRunner(pack, now: _nowOf(input));
          return _ok({
            'stages': pack.stages.length,
            'gameName': pack.manifest.gameName,
            'allowReplay': pack.manifest.allowReplay,
            'mapImage': pack.mapImage,
            'routes': [
              for (final r in pack.routes.values)
                {
                  'id': r.id,
                  'name': r.name,
                  'summary': r.summary,
                  'difficulty': r.difficulty,
                  'nodes': r.nodes,
                },
            ],
            'map': pack.map.isEmpty ? null : pack.map.toJson(),
            'flow': pack.flow.isEmpty ? null : pack.flow.toJson(),
            ..._snapshot(store.runner!),
          });
        } catch (e) {
          return _fail(BridgeError.packInvalid, e.toString());
        }

      case 'routes':
        final pkg = store.pack;
        return _ok({
          'routes': [
            if (pkg != null)
              for (final r in pkg.routes.values)
                {
                  'id': r.id,
                  'name': r.name,
                  'summary': r.summary,
                  'difficulty': r.difficulty,
                  'nodes': r.nodes,
                },
          ],
        });

      case 'map':
        final pkg = store.pack;
        return _ok({
          'map': pkg == null || pkg.map.isEmpty ? null : pkg.map.toJson(),
          'mapImage': pkg?.mapImage ?? '',
        });

      case 'flow':
        final pkg = store.pack;
        return _ok({
          'flow': pkg == null || pkg.flow.isEmpty ? null : pkg.flow.toJson(),
        });

      case 'followRoute':
        final r = store.requireRunner;
        final pkg = store.pack;
        final id = (input['routeId'] ?? '').toString();
        final route = pkg?.routes[id];
        if (route == null) {
          return _fail(BridgeError.badOp, '路线「$id」不存在');
        }
        r.now = _nowOf(input) ?? r.now;
        r.followRoute(route);
        return _ok({'routeId': route.id, ..._snapshot(r)});

      case 'now':
        final r = store.requireRunner;
        final now = _nowOf(input);
        if (now == null) {
          return _fail(BridgeError.badOp, '缺少 now（毫秒时间戳）');
        }
        r.now = now;
        return _ok({'now': r.now!.millisecondsSinceEpoch});

      case 'advance':
        final r = store.requireRunner;
        r.now = _nowOf(input) ?? r.now;
        final moved = r.advance();
        return _ok({'moved': moved, ..._snapshot(r)});

      case 'visible':
        final r = store.requireRunner;
        return _ok({
          'options': [
            for (final cp in r.visibleCheckpoints())
              {'text': cp.text, 'next': cp.next ?? ''},
          ],
        });

      case 'choose':
        final r = store.requireRunner;
        r.now = _nowOf(input) ?? r.now;
        final idx = (input['index'] as num?)?.toInt() ?? -1;
        final visible = r.visibleCheckpoints();
        if (idx < 0 || idx >= visible.length) {
          return _fail(BridgeError.optionGone, '选项不存在或已失效');
        }
        final aiPassed = input['aiPassed'] is bool ? input['aiPassed'] as bool : null;
        final result = r.choose(visible[idx], aiPassed: aiPassed);
        if (!result.ok) {
          return _fail(BridgeError.optionGone, result.reason ?? '选项不可用');
        }
        return _ok(_snapshot(r));

      case 'line':
        final r = store.requireRunner;
        final lines = r.stage?.lines ?? const [];
        final idx = r.state.lineIndex - 1;
        final line = idx >= 0 && idx < lines.length ? lines[idx] : null;
        return _ok({
          'text': line?.text ?? '',
          'speaker': line?.speaker ?? '',
          'type': line?.type ?? 'narration',
          'image': line?.image ?? '',
          'audio': line?.audio ?? '',
          'video': line?.video ?? '',
          'background': line?.background ?? '',
          'lineId': line?.id ?? '',
        });

      case 'stage':
        final r = store.requireRunner;
        final pkg = store.pack;
        final idx = pkg == null
            ? -1
            : pkg.stages.indexWhere((x) => x.id == r.state.stageId);
        return _ok({
          'index': idx + 1,
          'total': pkg?.stages.length ?? 0,
          'stageId': r.state.stageId,
          'lineCount': r.stage?.lines.length ?? 0,
          'stageBackground': r.stage?.background ?? '',
          'bgm': r.stage?.bgm ?? '',
        });

      case 'save':
        final r = store.requireRunner;
        final pkg = store.pack;
        final packId = (pkg != null && pkg.manifest.id.isNotEmpty)
            ? pkg.manifest.id
            : 'pack';
        final save = r.toSave(
          packageId: packId,
          savedAt: (input['now'] as num?)?.toInt() ?? 0,
          slotId: (input['slotId'] ?? '').toString(),
        );
        return _ok({'save': save.toJson()});

      case 'restore':
        final r = store.requireRunner;
        r.now = _nowOf(input) ?? r.now;
        final raw = input['save'] as Map<String, dynamic>? ?? input;
        try {
          final save = SaveState.fromJson(Map<String, dynamic>.from(raw));
          final reason = save.mismatchReason(
            currentPackageId: _packId(store),
            currentStageIds: {
              for (final s in store.pack?.stages ?? const []) s.id,
            },
          );
          if (reason != null) {
            return _fail(BridgeError.saveStageMissing, reason);
          }
          r.restore(
            SessionSnapshot(
              stageId: save.stageId,
              lineId: save.lineId,
              lineIndex: 0,
              ended: save.ended,
              values: save.values,
              passedChecks: save.passedChecks.toSet(),
              score: save.score,
              rngState: save.rngState,
              drawCount: save.drawCount,
              routeId: save.routeId,
              routeIndex: save.routeIndex,
              evalAt: save.evalAt,
            ),
          );
          return _ok(_snapshot(r));
        } on FormatException catch (e) {
          return _fail(BridgeError.saveStageMissing, e.message);
        } on StateError catch (e) {
          return _fail(BridgeError.saveStageMissing, e.message);
        }

      case 'random':
        final r = store.requireRunner;
        final max = (input['max'] as num?)?.toInt() ?? 2;
        return _ok({'value': r.randomInt(max), ..._snapshot(r)});

      case 'aiPrepare': {
        final pkg = store.pack;
        final checkId = (input['checkId'] ?? '').toString();
        final check = pkg?.checks[checkId];
        if (check == null) return _fail(BridgeError.badOp, '校验「$checkId」不存在');
        final rawConfig = input['config'] as Map<String, dynamic>? ?? const {};
        final config = AiProviderConfig(
          baseUrl: (rawConfig['baseUrl'] ?? '').toString(),
          model: (rawConfig['model'] ?? '').toString(),
          apiKey: (rawConfig['apiKey'] ?? '').toString(),
          timeoutMs: (rawConfig['timeoutMs'] as num?)?.toInt() ?? 60000,
          maxTokens: (rawConfig['maxTokens'] as num?)?.toInt() ?? 800,
        );
        final evidence = <AiEvidence>[
          for (final e in (input['evidence'] as List? ?? const []))
            if (e is Map)
              AiEvidence(
                (e['name'] ?? '').toString(),
                (e['summary'] ?? '').toString(),
              ),
        ];
        try {
          final prepared = AiJudge.prepare(
            check: check,
            config: config,
            question: (input['question'] ?? '').toString(),
            answer: (input['answer'] ?? '').toString(),
            evidence: evidence,
            nowMs: (input['now'] as num?)?.toInt() ?? 0,
            allowedBranchIds: {
              for (final e in (input['allowedBranchIds'] as List? ?? const []))
                e.toString(),
            },
          );
          if (prepared == null) {
            return _fail(BridgeError.badOp, '这道题不需要 AI 判定');
          }
          return _ok({
            'token': prepared.token,
            'request': prepared.request.toJson(),
          });
        } on AiFormatException catch (e) {
          return _fail(aiFailureCode(AiFailure.notConfigured), e.message);
        }
      }

      case 'aiConsume': {
        final res = AiJudge.consume(
          token: (input['token'] ?? '').toString(),
          statusCode: (input['statusCode'] as num?)?.toInt() ?? 0,
          body: (input['body'] ?? '').toString(),
        );
        if (!res.ok) {
          return jsonEncode({
            'ok': false,
            'code': aiFailureCode(res.failure ?? AiFailure.unknown),
            'reason': res.reason ?? '',
          });
        }
        return _ok({'verdict': res.verdict!.toJson()});
      }

      case 'syncPlan': {
        final local = [
          for (final e in (input['localSlots'] as List? ?? const []))
            if (e is Map) SaveState.fromJson(Map<String, dynamic>.from(e)),
        ];
        final rawRemote = input['remote'];
        final remote = rawRemote is Map
            ? RemoteSaveEnvelope.fromJson(Map<String, dynamic>.from(rawRemote))
            : null;
        final plan = SaveSync.plan(
          packageId: (input['packageId'] ?? '').toString(),
          local: local,
          remote: remote,
        );
        return _ok({'plan': plan.toJson()});
      }

      case 'state':        return _ok(_snapshot(store.requireRunner));

      default:
        return _fail(BridgeError.badOp, '未知操作「$op」');
    }
  } catch (e) {
    return _fail(BridgeError.internal, e.toString());
  }
}

DateTime? _nowOf(Map<String, dynamic> input) {
  final v = (input['now'] as num?)?.toInt() ?? 0;
  return v > 0 ? DateTime.fromMillisecondsSinceEpoch(v) : null;
}

String _packId(_StateStore store) {
  final id = store.pack?.manifest.id ?? '';
  return id.isNotEmpty ? id : 'pack';
}

Map<String, dynamic> _snapshot(SessionRunner r) => {
  'stageId': r.state.stageId,
  'lineIndex': r.state.lineIndex,
  'score': r.state.score,
  'values': r.state.values,
  'ended': r.state.ended,
  'atChoices': r.atChoices,
  'atEnding': r.atEnding,
  'routeId': r.route?.id ?? '',
  'routeIndex': r.routeIndex,
  'routeBroken': r.routeBroken,
  'passedChecks': r.state.passedChecks.toList(),
};

class _StateStore {
  _StateStore._();
  static final _StateStore instance = _StateStore._();

  SessionRunner? runner;
  dynamic pack;

  SessionRunner get requireRunner {
    final r = runner;
    if (r == null) throw StateError('尚未加载游戏包');
    return r;
  }
}
