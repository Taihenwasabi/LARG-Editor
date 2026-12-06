import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:larg_editor/engine/ai/ai_judge.dart';
import 'package:larg_editor/engine/ai/ai_types.dart';
import 'package:larg_editor/engine/ai/verdict_guard.dart';
import 'package:larg_editor/engine/model/check.dart';
import 'package:larg_editor/engine/model/game_package.dart';
import 'package:larg_editor/engine/model/manifest.dart';
import 'package:larg_editor/engine/model/save_state.dart';
import 'package:larg_editor/engine/model/stage.dart';
import 'package:larg_editor/engine/save_sync.dart';
import 'package:larg_editor/engine/security/license_verifier.dart';
import 'package:larg_editor/engine/session_runner.dart';

String _openAiBody(String content) => jsonEncode({
  'choices': [
    {
      'message': {'role': 'assistant', 'content': content},
    },
  ],
});

Check _check({Map<String, dynamic> params = const {}}) =>
    Check(id: 'c1', type: 'text_answer', verify: 'ai', params: params);

const _config = AiProviderConfig(
  baseUrl: 'https://api.example.com',
  model: 'm',
  apiKey: 'k-test',
);

void main() {
  group('响应解析', () {
    test('取出 message.content', () {
      expect(
        VerdictGuard.extractContent(_openAiBody('hi')),
        'hi',
      );
    });

    test('content 为数组时拼接文本', () {
      final body = jsonEncode({
        'choices': [
          {
            'message': {
              'content': [
                {'type': 'text', 'text': 'a'},
                {'type': 'text', 'text': 'b'},
              ],
            },
          },
        ],
      });
      expect(VerdictGuard.extractContent(body), 'ab');
    });

    test('非 JSON 抛可读错误', () {
      expect(
        () => VerdictGuard.extractContent('oops'),
        throwsA(isA<AiFormatException>()),
      );
    });
  });

  group('判定解析', () {
    test('新枚举', () {
      expect(
        VerdictGuard.parse('{"decision":"pass","confidence":0.9}').decision,
        AiDecision.pass,
      );
      expect(
        VerdictGuard.parse('{"decision":"needsMoreEvidence"}').decision,
        AiDecision.needsMoreEvidence,
      );
    });

    test('旧写法 yes/no 兼容', () {
      expect(
        VerdictGuard.parse('{"decision":"yes"}').decision,
        AiDecision.pass,
      );
      expect(
        VerdictGuard.parse('{"decision":"no"}').decision,
        AiDecision.fail,
      );
    });

    test('未知 decision 归为 unsupported', () {
      expect(
        VerdictGuard.parse('{"decision":"maybe"}').decision,
        AiDecision.unsupported,
      );
    });

    test('带 ```json 包裹也能解析', () {
      final v = VerdictGuard.parse('```json\n{"decision":"pass","confidence":1}\n```');
      expect(v.passed, isTrue);
    });

    test('保留原始哈希', () {
      final v = VerdictGuard.parse('{"decision":"pass"}');
      expect(v.responseHash.length, 8);
    });
  });

  group('守卫', () {
    AiVerdict v({
      AiDecision d = AiDecision.pass,
      double c = 0.9,
      AiNextAction next = AiNextAction.next,
      List<String> branches = const [],
      List<String> flags = const [],
    }) => AiVerdict(
      decision: d,
      confidence: c,
      nextAction: next,
      candidateBranchIds: branches,
      safetyFlags: flags,
    );

    test('置信度不足降级为需要补证据', () {
      final out = VerdictGuard.guard(v(c: 0.2), const VerdictPolicy());
      expect(out.decision, AiDecision.needsMoreEvidence);
    });

    test('候选分支不在允许集合内则拒绝', () {
      final out = VerdictGuard.guard(
        v(next: AiNextAction.chooseBranch, branches: ['hack']),
        const VerdictPolicy(allowedBranchIds: {'b1'}),
      );
      expect(out.decision, AiDecision.unsupported);
    });

    test('允许集合内的分支放行', () {
      final out = VerdictGuard.guard(
        v(next: AiNextAction.chooseBranch, branches: ['b1']),
        const VerdictPolicy(allowedBranchIds: {'b1'}),
      );
      expect(out.decision, AiDecision.pass);
    });

    test('安全标记存在时不判通过', () {
      final out = VerdictGuard.guard(
        v(flags: ['violence']),
        const VerdictPolicy(),
      );
      expect(out.decision, AiDecision.needsMoreEvidence);
    });

    test('越权动作被拒', () {
      final out = VerdictGuard.guard(
        v(next: AiNextAction.chooseBranch),
        const VerdictPolicy(forbiddenActions: {AiNextAction.chooseBranch}),
      );
      expect(out.decision, AiDecision.unsupported);
    });
  });

  group('两段式请求', () {
    test('prepare 产出带鉴权的请求，consume 出判定', () {
      final prepared = AiJudge.prepare(
        check: _check(params: {'ai_points': ['讲到湖']}),
        config: _config,
        question: '问',
        answer: '答',
        nowMs: 1000,
      );
      expect(prepared, isNotNull);
      expect(prepared!.request.url, endsWith('/chat/completions'));
      expect(prepared.request.headers['Authorization'], 'Bearer k-test');
      expect(prepared.request.body, contains('讲到湖'));
      expect(prepared.request.body, isNot(contains('k-test')));

      final res = AiJudge.consume(
        token: prepared.token,
        statusCode: 200,
        body: _openAiBody('{"decision":"pass","confidence":0.9}'),
      );
      expect(res.ok, isTrue);
      expect(res.verdict!.passed, isTrue);
      AiJudge.reset();
    });

    test('同 token 不能消费两次', () {
      final prepared = AiJudge.prepare(
        check: _check(params: {'ai_points': ['x']}),
        config: _config,
        question: 'q',
        answer: 'a',
        nowMs: 2000,
      )!;
      expect(
        AiJudge.consume(
          token: prepared.token,
          statusCode: 200,
          body: _openAiBody('{"decision":"pass"}'),
        ).ok,
        isTrue,
      );
      expect(
        AiJudge.consume(
          token: prepared.token,
          statusCode: 200,
          body: _openAiBody('{"decision":"pass"}'),
        ).ok,
        isFalse,
      );
      AiJudge.reset();
    });

    test('失败分层：401 / 429 / 5xx / 超时', () {
      AiFailure f(int code) {
        final p = AiJudge.prepare(
          check: _check(params: {'ai_points': ['x']}),
          config: _config,
          question: 'q',
          answer: 'a',
          nowMs: 3000,
        )!;
        final r = AiJudge.consume(token: p.token, statusCode: code, body: '');
        return r.failure!;
      }

      expect(f(401), AiFailure.authFailed);
      expect(f(429), AiFailure.rateLimited);
      expect(f(503), AiFailure.serverError);
      expect(f(0), AiFailure.timeout);
      AiJudge.reset();
    });

    test('返回体不合法归为格式错误而不是通过', () {
      final p = AiJudge.prepare(
        check: _check(params: {'ai_points': ['x']}),
        config: _config,
        question: 'q',
        answer: 'a',
        nowMs: 4000,
      )!;
      final r = AiJudge.consume(
        token: p.token,
        statusCode: 200,
        body: 'not json',
      );
      expect(r.ok, isFalse);
      expect(r.failure, AiFailure.malformedResponse);
      AiJudge.reset();
    });

    test('未配置时 prepare 抛可读错', () {
      expect(
        () => AiJudge.prepare(
          check: _check(params: {'ai_points': ['x']}),
          config: const AiProviderConfig(baseUrl: '', model: '', apiKey: ''),
          question: 'q',
          answer: 'a',
          nowMs: 1,
        ),
        throwsA(isA<AiFormatException>()),
      );
    });
  });

  group('AI 检查点的状态门禁', () {
    GamePackage pack(List<Checkpoint> cps, Map<String, Check> checks) =>
        GamePackage(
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
          stages: [
            Stage(
              id: 's1',
              order: 0,
              sourceFile: 's1.json',
              lines: [const StageLine(type: 'narration', text: 'x', id: 'l1')],
              checkpoints: cps,
            ),
          ],
          checks: checks,
          items: const {},
          assets: const [],
          license: const LicenseResult(ok: false, status: 'FAILED', detail: ''),
          elapsedMs: 0,
        );

    test('没过 AI 判定不能选择', () {
      final p = pack(
        [const Checkpoint(text: '交卷', next: '', check: 'c1', reward: 5)],
        {'c1': _check(params: {'ai_points': ['x']})},
      );
      final r = SessionRunner(p);
      while (r.advance()) {}
      final res = r.choose(r.stage!.checkpoints.first);
      expect(res.ok, isFalse);
      expect(r.state.score, 0);
    });

    test('AI 通过后正常发奖', () {
      final p = pack(
        [const Checkpoint(text: '交卷', next: '', check: 'c1', reward: 5)],
        {'c1': _check(params: {'ai_points': ['x']})},
      );
      final r = SessionRunner(p);
      while (r.advance()) {}
      expect(r.choose(r.stage!.checkpoints.first, aiPassed: true).ok, isTrue);
      expect(r.state.score, 5);
    });

    test('本地判定不受 aiPassed 影响', () {
      final p = pack(
        [const Checkpoint(text: '交卷', next: '', check: 'c1', reward: 3)],
        {
          'c1': const Check(
            id: 'c1',
            type: 'text_answer',
            verify: 'local',
            params: {'answer': 'a'},
          ),
        },
      );
      final r = SessionRunner(p);
      while (r.advance()) {}
      expect(r.choose(r.stage!.checkpoints.first).ok, isTrue);
      expect(r.state.score, 3);
    });
  });

  group('云存档同步决策', () {
    SaveState s(String slot, int at) =>
        SaveState(packageId: 'p', stageId: 's1', slotId: slot, savedAt: at);

    test('云端为空则推', () {
      final plan = SaveSync.plan(packageId: 'p', local: [s('m1', 1)]);
      expect(plan.action, SyncAction.push);
    });

    test('本地为空则拉', () {
      final plan = SaveSync.plan(
        packageId: 'p',
        local: const [],
        remote: RemoteSaveEnvelope(
          packageId: 'p',
          updatedAt: 10,
          slots: [s('m1', 5)],
        ),
      );
      expect(plan.action, SyncAction.pull);
      expect(plan.slots.single.slotId, 'm1');
    });

    test('两边各有更新则合并', () {
      final plan = SaveSync.plan(
        packageId: 'p',
        local: [s('m1', 9), s('m2', 1)],
        remote: RemoteSaveEnvelope(
          packageId: 'p',
          updatedAt: 20,
          slots: [s('m1', 2), s('m3', 8)],
        ),
      );
      expect(plan.action, SyncAction.merge);
      expect(plan.slots.map((e) => e.slotId), containsAll(['m1', 'm2', 'm3']));
      expect(plan.slots.firstWhere((e) => e.slotId == 'm1').savedAt, 9);
    });

    test('一致则不动', () {
      final plan = SaveSync.plan(
        packageId: 'p',
        local: [s('m1', 5)],
        remote: RemoteSaveEnvelope(
          packageId: 'p',
          updatedAt: 5,
          slots: [s('m1', 5)],
        ),
      );
      expect(plan.action, SyncAction.none);
    });

    test('本地较新则推', () {
      final plan = SaveSync.plan(
        packageId: 'p',
        local: [s('m1', 9)],
        remote: RemoteSaveEnvelope(
          packageId: 'p',
          updatedAt: 5,
          slots: [s('m1', 5)],
        ),
      );
      expect(plan.action, SyncAction.push);
    });
  });
}

