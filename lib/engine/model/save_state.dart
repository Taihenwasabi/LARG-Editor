/// 试玩存档（纯 Dart，格式由引擎定义，所有端共用）。
///
/// 存档只记「玩到哪、身上有什么」，不记剧本本身 —— 剧本永远从包读，
/// 因此改稿后旧存档仍然可用，只要关卡还在。
///
/// 定位用**稳定 id**（stage.id / line.id），不用数组下标：作者插入一关
/// 或删一句台词，旧存档不会失效成"乱跳"。
library;

/// 一份存档。
class SaveState {
  /// 存档格式版本，将来改字段时递增。
  static const int formatVersion = 1;

  /// 包标识：优先 `basicInfo.Id`，缺省用包名。
  final String packageId;

  /// 关卡 id（`stage/*.json` 的 `id`）。
  final String stageId;

  /// 台词行 id（`lines[].id`）；空串表示该关已读完、停在选项上。
  final String lineId;

  /// 已玩到结局。
  final bool ended;

  /// 数值（积分 / 物品数量），键为 item id。
  final Map<String, int> values;

  /// 已通过的校验 id，用于「不重复发奖」。
  final List<String> passedChecks;

  /// 保存时间（毫秒时间戳，仅展示用）。
  final int savedAt;

  const SaveState({
    required this.packageId,
    required this.stageId,
    this.lineId = '',
    this.ended = false,
    this.values = const {},
    this.passedChecks = const [],
    required this.savedAt,
  });

  Map<String, dynamic> toJson() => {
    'formatVersion': formatVersion,
    'packageId': packageId,
    'stageId': stageId,
    'lineId': lineId,
    'ended': ended,
    'values': values,
    'passedChecks': passedChecks,
    'savedAt': savedAt,
  };

  /// 解析存档。结构不对抛 [FormatException]，由调用方展示可读原因。
  factory SaveState.fromJson(Map<String, dynamic> json) {
    final stageId = (json['stageId'] ?? '').toString();
    if (stageId.isEmpty) {
      throw const FormatException('存档缺少关卡 id');
    }
    final rawValues = json['values'];
    final values = <String, int>{};
    if (rawValues is Map) {
      rawValues.forEach((k, v) {
        if (v is num) values[k.toString()] = v.toInt();
      });
    }
    final rawPassed = json['passedChecks'];
    return SaveState(
      packageId: (json['packageId'] ?? '').toString(),
      stageId: stageId,
      lineId: (json['lineId'] ?? '').toString(),
      ended: json['ended'] == true,
      values: values,
      passedChecks: [
        if (rawPassed is List)
          for (final e in rawPassed) e.toString(),
      ],
      savedAt: (json['savedAt'] as num?)?.toInt() ?? 0,
    );
  }

  /// 校验存档能否用于当前包：包一致 + 该关卡存在。
  /// 返回 null 表示可用，否则返回给玩家看的原因。
  String? mismatchReason({
    required String currentPackageId,
    required Set<String> currentStageIds,
  }) {
    if (packageId.isNotEmpty &&
        currentPackageId.isNotEmpty &&
        packageId != currentPackageId) {
      return '这份存档属于另一个游戏包（$packageId）';
    }
    if (!currentStageIds.contains(stageId)) {
      return '存档里的关卡「$stageId」在当前包里找不到了';
    }
    return null;
  }
}
