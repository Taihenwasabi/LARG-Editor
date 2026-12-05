import 'package:flutter_test/flutter_test.dart';
import 'package:larg_editor/engine/model/check.dart';
import 'package:larg_editor/engine/model/game_package.dart';
import 'package:larg_editor/engine/model/manifest.dart';
import 'package:larg_editor/engine/model/save_state.dart';
import 'package:larg_editor/engine/model/stage.dart';
import 'package:larg_editor/engine/security/license_verifier.dart';
import 'package:larg_editor/engine/session_runner.dart';

GamePackage _pack({
  required List<Stage> stages,
  Map<String, Check> checks = const {},
}) => GamePackage(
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
  items: const {},
  assets: const [],
  license: const LicenseResult(ok: false, status: 'FAILED', detail: ''),
  elapsedMs: 0,
);

Stage _stage(String id, {List<Checkpoint> cps = const []}) => Stage(
  id: id,
  order: 0,
  sourceFile: '$id.json',
  lines: [
    StageLine(type: 'narration', text: '一', id: 'l1'),
    StageLine(type: 'narration', text: '二', id: 'l2'),
  ],
  checkpoints: cps,
);

void main() {
  group('空选项关卡 = 结局', () {
    test('读完台词即结束，且不当成选项', () {
      final runner = SessionRunner(_pack(stages: [_stage('s1')]));
      expect(runner.advance(), isTrue);
      expect(runner.atEnding, isFalse);
      expect(runner.advance(), isTrue);
      expect(runner.atEnding, isTrue);
      expect(runner.state.ended, isTrue);
      expect(runner.atChoices, isFalse);
    });

    test('有选项的关卡停在选项上，不算结局', () {
      final runner = SessionRunner(
        _pack(
          stages: [
            _stage('s1', cps: [const Checkpoint(text: '走', next: '')]),
          ],
        ),
      );
      while (runner.advance()) {}
      expect(runner.atChoices, isTrue);
      expect(runner.atEnding, isFalse);
      expect(runner.state.ended, isFalse);
    });
  });

  group('快照与恢复', () {
    test('快照往返保留位置、积分、已通过项与随机状态', () {
      final runner = SessionRunner(
        _pack(
          stages: [
            _stage(
              's1',
              cps: [
                const Checkpoint(
                  text: '交卷',
                  next: 's2',
                  check: 'c1',
                  reward: 7,
                ),
              ],
            ),
            _stage('s2'),
          ],
          checks: {
            'c1': const Check(
              id: 'c1',
              type: 'text_answer',
              verify: 'local',
              params: {},
            ),
          },
        ),
      );
      while (runner.advance()) {}
      runner.choose(runner.stage!.checkpoints.first);
      runner.randomInt(100);
      final snap = runner.snapshot();

      final other = SessionRunner(_pack(stages: [_stage('s1')]));
      expect(() => other.restore(snap), throwsStateError);

      final copy = SessionRunner(
        _pack(
          stages: [
            _stage('s1'),
            _stage('s2'),
          ],
        ),
      );
      copy.restore(snap);
      expect(copy.state.stageId, 's2');
      expect(copy.state.score, 7);
      expect(copy.state.passedChecks, contains('c1'));
      expect(copy.snapshot().drawCount, snap.drawCount);
    });

    test('台词被删后按关卡末尾恢复，不报错', () {
      final pack = _pack(stages: [_stage('s1')]);
      final runner = SessionRunner(pack);
      runner.restore(
        const SessionSnapshot(
          stageId: 's1',
          lineId: 'gone',
          lineIndex: 0,
          ended: false,
          values: {},
          passedChecks: {},
          score: 0,
        ),
      );
      expect(runner.state.lineIndex, 0);
    });
  });

  group('随机可复现', () {
    test('同 seed 同序列', () {
      final pack = _pack(stages: [_stage('s1')]);
      final a = SessionRunner(pack, seed: 12345);
      final b = SessionRunner(pack, seed: 12345);
      final seqA = [for (var i = 0; i < 20; i++) a.randomInt(1000)];
      final seqB = [for (var i = 0; i < 20; i++) b.randomInt(1000)];
      expect(seqA, seqB);
      expect(seqA.toSet().length, greaterThan(1), reason: '不应退化成常数');
    });

    test('读档后随机序列接得上', () {
      final pack = _pack(stages: [_stage('s1')]);
      final a = SessionRunner(pack, seed: 777);
      final first = [for (var i = 0; i < 5; i++) a.randomInt(100)];
      final snap = a.snapshot();
      final restA = [for (var i = 0; i < 5; i++) a.randomInt(100)];

      final b = SessionRunner(pack);
      b.restore(snap);
      final restB = [for (var i = 0; i < 5; i++) b.randomInt(100)];
      expect(restB, restA);
      expect(first, isNot(equals(restA)));
    });
  });

  group('存档 v2', () {
    test('往返保留积分与随机状态', () {
      final save = SaveState(
        packageId: 'p',
        stageId: 's1',
        score: 42,
        rngState: 99,
        drawCount: 3,
        slotId: 'm1',
        label: '手动一',
        createdAt: 100,
        savedAt: 200,
      );
      final back = SaveState.fromJson(save.toJson());
      expect(back.score, 42);
      expect(back.rngState, 99);
      expect(back.drawCount, 3);
      expect(back.slotId, 'm1');
      expect(back.label, '手动一');
      expect(back.createdAt, 100);
    });

    test('旧存档（无 score/slotId）能读', () {
      final back = SaveState.fromJson({
        'packageId': 'p',
        'stageId': 's1',
        'savedAt': 5,
      });
      expect(back.score, 0);
      expect(back.slotId, '');
      expect(back.createdAt, 5);
    });

    test('从存档恢复会话', () {
      final pack = _pack(stages: [_stage('s1')]);
      final runner = SessionRunner(pack);
      final save = runner.toSave(packageId: 'p', savedAt: 1, slotId: 'm1');
      final restored = SessionRunner.fromSave(pack, save);
      expect(restored.state.stageId, 's1');
      expect(restored.state.score, save.score);
    });
  });

  group('存档槽位策略', () {
    SaveState make(String slot, int at) => SaveState(
      packageId: 'p',
      stageId: 's1',
      slotId: slot,
      savedAt: at,
    );

    test('自动槽只淘汰自动槽，不挤占手动槽', () {
      var slots = <SaveState>[make('m1', 1)];
      for (var i = 1; i <= 6; i++) {
        slots = SaveSlots.put(slots, make('auto$i', 100 + i));
      }
      expect(slots.where((s) => s.isAuto).length, SaveSlots.maxAuto);
      expect(slots.where((s) => !s.isAuto).length, 1);
    });

    test('手动槽上限 20，超出淘汰最旧', () {
      var slots = <SaveState>[];
      for (var i = 1; i <= 25; i++) {
        slots = SaveSlots.put(slots, make('m$i', i));
      }
      expect(slots.length, SaveSlots.maxManual);
      expect(slots.map((s) => s.slotId), isNot(contains('m1')));
      expect(slots.map((s) => s.slotId), contains('m25'));
    });

    test('自动槽 id 循环复用', () {
      final full = [for (var i = 1; i <= 5; i++) make('auto$i', i)];
      expect(SaveSlots.nextAutoSlotId(full), 'auto1');
      expect(SaveSlots.nextAutoSlotId(const []), 'auto1');
    });

    test('最近存档按时间取最新', () {
      final latest = SaveSlots.latest([make('m1', 10), make('m2', 30)]);
      expect(latest!.slotId, 'm2');
    });
  });
}
