import 'package:flutter_test/flutter_test.dart';
import 'package:larg_editor/engine/model/check.dart';
import 'package:larg_editor/engine/model/game_package.dart';
import 'package:larg_editor/engine/model/manifest.dart';
import 'package:larg_editor/engine/model/stage.dart';
import 'package:larg_editor/engine/model/story_item.dart';
import 'package:larg_editor/engine/playthrough.dart';
import 'package:larg_editor/engine/session_runner.dart';
import 'package:larg_editor/engine/security/license_verifier.dart';

GamePackage _pack({
  required List<Stage> stages,
  Map<String, Check> checks = const {},
  Map<String, StoryItem> items = const {},
}) {
  return GamePackage(
    name: 't',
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
    checks: checks,
    items: items,
    assets: const [],
    license: const LicenseResult(ok: false, status: 'FAILED', detail: ''),
    elapsedMs: 0,
  );
}

Stage _stage(
  String id, {
  List<StageLine>? lines,
  List<Checkpoint> cps = const [],
}) => Stage(
  id: id,
  order: 0,
  sourceFile: '$id.json',
  lines:
      lines ??
      [StageLine(type: 'narration', text: '台词', id: 'l1')],
  checkpoints: cps,
);

StoryItem _item(String id, {int initial = 0}) =>
    StoryItem(id: id, name: id, initial: initial);

void main() {
  group('条件求值', () {
    test('缺省运算符按 >= 1', () {
      expect(ConditionEvaluator.evaluate('map', {'map': 1}), isTrue);
      expect(ConditionEvaluator.evaluate('map', {}), isFalse);
    });

    test('多条件 && 全部满足才行', () {
      expect(
        ConditionEvaluator.evaluate('a>=2 && b==1', {'a': 2, 'b': 1}),
        isTrue,
      );
      expect(
        ConditionEvaluator.evaluate('a>=2 && b==1', {'a': 2, 'b': 0}),
        isFalse,
      );
    });

    test('写坏的条件一律不成立', () {
      expect(ConditionEvaluator.evaluate('a >>>', {'a': 9}), isFalse);
      expect(ConditionEvaluator.evaluate(' && ', {'a': 9}), isFalse);
    });

    test('空条件视为成立', () {
      expect(ConditionEvaluator.evaluate('', {}), isTrue);
      expect(ConditionEvaluator.evaluate(null, {}), isTrue);
    });

    test('能列出条件里引用的物品', () {
      expect(
        ConditionEvaluator.referencedItems('map>=1 && gem==2'),
        ['map', 'gem'],
      );
    });
  });

  group('会话推进', () {
    test('读完台词停在选项上', () {
      final pack = _pack(
        stages: [
          _stage('s1', cps: [const Checkpoint(text: '走', next: 's2')]),
          _stage('s2'),
        ],
      );
      final runner = SessionRunner(pack);
      expect(runner.advance(), isTrue); // l1 → 末尾
      expect(runner.atChoices, isTrue);
    });

    test('选择后发奖并跳关，同一题不重复发', () {
      final pack = _pack(
        stages: [
          _stage(
            's1',
            cps: [
              const Checkpoint(
                text: '交卷',
                next: 's1',
                check: 'c1',
                reward: 10,
                grant: {'gem': 1},
              ),
            ],
          ),
        ],
        checks: {
          'c1': const Check(id: 'c1', type: 'text_answer', verify: 'local', params: {}),
        },
      );
      final runner = SessionRunner(pack);
      runner.state.lineIndex = 1;
      final cp = runner.stage!.checkpoints.first;
      expect(runner.choose(cp).ok, isTrue);
      final firstScore = runner.state.score;
      expect(runner.state.values['gem'], 1);
      runner.state.lineIndex = 1;
      runner.choose(cp);
      expect(runner.state.score, firstScore, reason: '同一题不能再发一次奖');
      expect(runner.state.values['gem'], 1);
    });

    test('条件不满足时选项不可选', () {
      final pack = _pack(
        stages: [
          _stage(
            's1',
            cps: [const Checkpoint(text: '要钥匙', next: '', condition: 'key>=1')],
          ),
        ],
      );
      final runner = SessionRunner(pack);
      runner.state.lineIndex = 1;
      expect(runner.visibleCheckpoints(), isEmpty);
      expect(runner.choose(runner.stage!.checkpoints.first).ok, isFalse);
    });

    test('引用不存在的校验时不执行', () {
      final pack = _pack(
        stages: [
          _stage('s1', cps: [const Checkpoint(text: 'x', next: '', check: 'nope')]),
        ],
      );
      final runner = SessionRunner(pack);
      runner.state.lineIndex = 1;
      final r = runner.choose(runner.stage!.checkpoints.first);
      expect(r.ok, isFalse);
      expect(r.reason, contains('不存在'));
    });
  });

  group('自动试玩', () {
    test('全覆盖的包没有结构问题', () {
      final pack = _pack(
        stages: [
          _stage('s1', cps: [const Checkpoint(text: '去二', next: 's2')]),
          _stage('s2', cps: [const Checkpoint(text: '结束', next: '')]),
        ],
      );
      final report = PlaythroughAnalyzer.analyze(pack);
      final structural = report.issues.where(
        (i) => i.kind != PlayIssueKind.emptyStage,
      );
      expect(structural, isEmpty, reason: report.issues.join('\n'));
      expect(report.reachableStageIds, ['s1', 's2']);
    });

    test('走不到的关卡会被指出', () {
      final pack = _pack(
        stages: [
          _stage('s1', cps: [const Checkpoint(text: '结束', next: '')]),
          _stage('s2'),
        ],
      );
      final report = PlaythroughAnalyzer.analyze(pack);
      expect(
        report.issues.map((i) => i.kind),
        contains(PlayIssueKind.unreachableStage),
      );
    });

    test('跳转到不存在关卡会被指出', () {
      final pack = _pack(
        stages: [
          _stage('s1', cps: [const Checkpoint(text: '去', next: 'gone')]),
        ],
      );
      final report = PlaythroughAnalyzer.analyze(pack);
      expect(
        report.issues.map((i) => i.kind),
        contains(PlayIssueKind.unknownJump),
      );
    });

    test('条件引用从未发放的物品会被指出', () {
      final pack = _pack(
        stages: [
          _stage(
            's1',
            cps: [const Checkpoint(text: 'x', next: '', condition: 'ghost>=1')],
          ),
        ],
      );
      final report = PlaythroughAnalyzer.analyze(pack);
      expect(
        report.issues.map((i) => i.kind),
        contains(PlayIssueKind.conditionNeverTrue),
      );
    });

    test('初始物品满足条件时判为可达', () {
      final pack = _pack(
        stages: [
          _stage(
            's1',
            cps: [
              const Checkpoint(text: '钥匙开', next: 's2', condition: 'key>=1'),
              const Checkpoint(text: '直接走', next: 's2'),
            ],
          ),
          _stage('s2'),
        ],
        items: {'key': _item('key', initial: 1)},
      );
      final report = PlaythroughAnalyzer.analyze(pack);
      expect(
        report.issues.where((i) => i.kind == PlayIssueKind.unreachableStage),
        isEmpty,
      );
    });

    test('文本题没答案也没 AI 会被指出', () {
      final pack = _pack(
        stages: [
          _stage('s1', cps: [const Checkpoint(text: 'x', next: '')]),
        ],
        checks: {
          'c1': const Check(id: 'c1', type: 'text_answer', verify: 'local', params: {}),
        },
      );
      final report = PlaythroughAnalyzer.analyze(pack);
      expect(
        report.issues.map((i) => i.kind),
        contains(PlayIssueKind.checkNeverPassable),
      );
    });

    test('自环会被判为疑似循环而不是无限跑', () {
      final pack = _pack(
        stages: [
          _stage('s1', cps: [const Checkpoint(text: '再来一次', next: 's1')]),
        ],
      );
      final report = PlaythroughAnalyzer.analyze(pack, maxPaths: 20);
      expect(
        report.issues.map((i) => i.kind),
        contains(PlayIssueKind.suspectedLoop),
      );
    });

    test('空包直接报告', () {
      final report = PlaythroughAnalyzer.analyze(_pack(stages: const []));
      expect(report.issues.single.kind, PlayIssueKind.noStage);
    });
  });
}



