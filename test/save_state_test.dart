import 'package:flutter_test/flutter_test.dart';
import 'package:larg_editor/engine/model/save_state.dart';

void main() {
  test('存档往返：字段不丢', () {
    final state = SaveState(
      packageId: 'larg',
      stageId: 's3',
      lineId: 'l2',
      values: const {'gem': 3, 'map': 1},
      passedChecks: const ['check1'],
      savedAt: 1700000000000,
    );
    final back = SaveState.fromJson(state.toJson());
    expect(back.packageId, 'larg');
    expect(back.stageId, 's3');
    expect(back.lineId, 'l2');
    expect(back.values, {'gem': 3, 'map': 1});
    expect(back.passedChecks, ['check1']);
    expect(back.ended, isFalse);
  });

  test('停在选项上：lineId 为空、ended 可保留', () {
    final back = SaveState.fromJson({
      'packageId': 'p',
      'stageId': 's1',
      'lineId': '',
      'ended': true,
      'values': {},
      'passedChecks': [],
    });
    expect(back.lineId, '');
    expect(back.ended, isTrue);
  });

  test('缺关卡 id 视为坏存档', () {
    expect(() => SaveState.fromJson({'stageId': ''}), throwsFormatException);
    expect(() => SaveState.fromJson({}), throwsFormatException);
  });

  test('包不一致时给出可读原因', () {
    final state = SaveState(
      packageId: 'other',
      stageId: 's1',
      savedAt: 0,
    );
    expect(
      state.mismatchReason(currentPackageId: 'larg', currentStageIds: {'s1'}),
      contains('另一个游戏包'),
    );
  });

  test('关卡已被删时给出可读原因', () {
    final state = SaveState(packageId: 'larg', stageId: 'gone', savedAt: 0);
    expect(
      state.mismatchReason(currentPackageId: 'larg', currentStageIds: {'s1'}),
      contains('找不到了'),
    );
  });

  test('包 id 缺省时不因包名校验误伤', () {
    final state = SaveState(packageId: '', stageId: 's1', savedAt: 0);
    expect(
      state.mismatchReason(currentPackageId: 'larg', currentStageIds: {'s1'}),
      isNull,
    );
  });
}
