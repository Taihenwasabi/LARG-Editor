/// 试玩存档（纯 Dart，格式由引擎定义，所有端共用）。
///
/// 存档只记「玩到哪、身上有什么、随机到哪一步」，不记剧本本身 ——
/// 剧本永远从包读，因此改稿后旧存档仍然可用，只要关卡还在。
///
/// 定位用**稳定 id**（stage.id / line.id），不用数组下标。
library;

/// 一份存档。
class SaveState {
  /// 存档格式版本。加字段时递增，读取方按缺省值兜底。
  static const int formatVersion = 2;

  /// 包标识：优先 `basicInfo.Id`，缺省用包名。
  final String packageId;

  /// 关卡 id。
  final String stageId;

  /// 台词行 id；空串表示停在该关末尾（选项上）或结局。
  final String lineId;

  /// 已玩到结局。
  final bool ended;

  /// 数值（积分 / 物品数量）。
  final Map<String, int> values;

  /// 已通过的校验 id。
  final List<String> passedChecks;

  /// 累计积分。v2 新增：此前存档不带积分，续玩会丢分。
  final int score;

  /// 随机数状态与已抽取次数。v2 新增，保证读档后随机序列接得上。
  final int rngState;
  final int drawCount;

  /// 跟随的路线 id（空=自由游玩）。
  final String routeId;

  /// 路线内已走到的节点下标。
  final int routeIndex;

  /// 最后一次时间条件判定用的时间（毫秒；0=没用时间条件）。
  final int evalAt;

  /// 槽位 id（手动槽 `m1..m20`，自动槽 `auto1..auto5`）；空串=临时存档。
  final String slotId;

  /// 玩家可改的槽位名；空则显示默认（关卡名 + 时间）。
  final String label;

  /// 首次保存时间（毫秒时间戳）。
  final int createdAt;

  /// 最近更新时间（毫秒时间戳）。
  final int savedAt;

  const SaveState({
    required this.packageId,
    required this.stageId,
    this.lineId = '',
    this.ended = false,
    this.values = const {},
    this.passedChecks = const [],
    this.score = 0,
    this.rngState = 0,
    this.drawCount = 0,
    this.routeId = '',
    this.routeIndex = 0,
    this.evalAt = 0,
    this.slotId = '',
    this.label = '',
    this.createdAt = 0,
    required this.savedAt,
  });

  bool get isAuto => slotId.startsWith('auto');

  Map<String, dynamic> toJson() => {
    'formatVersion': formatVersion,
    'packageId': packageId,
    'stageId': stageId,
    'lineId': lineId,
    'ended': ended,
    'values': values,
    'passedChecks': passedChecks,
    'score': score,
    'rngState': rngState,
    'drawCount': drawCount,
    'routeId': routeId,
    'routeIndex': routeIndex,
    'evalAt': evalAt,
    'slotId': slotId,
    'label': label,
    'createdAt': createdAt,
    'savedAt': savedAt,
  };

  /// 解析存档。结构不对抛 [FormatException]。
  /// 旧版存档（无 score/slotId）按缺省值补齐，不报错。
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
    final savedAt = (json['savedAt'] as num?)?.toInt() ?? 0;
    return SaveState(
      packageId: (json['packageId'] ?? '').toString(),
      stageId: stageId,
      lineId: (json['lineId'] ?? '').toString(),
      ended: json['ended'] == true,
      values: values,
      passedChecks: [
        if (rawPassed is List) for (final e in rawPassed) e.toString(),
      ],
      score: (json['score'] as num?)?.toInt() ?? 0,
      rngState: (json['rngState'] as num?)?.toInt() ?? 0,
      drawCount: (json['drawCount'] as num?)?.toInt() ?? 0,
      routeId: (json['routeId'] ?? '').toString(),
      routeIndex: (json['routeIndex'] as num?)?.toInt() ?? 0,
      evalAt: (json['evalAt'] as num?)?.toInt() ?? 0,
      slotId: (json['slotId'] ?? '').toString(),
      label: (json['label'] ?? '').toString(),
      createdAt: (json['createdAt'] as num?)?.toInt() ?? savedAt,
      savedAt: savedAt,
    );
  }

  SaveState copyWith({
    String? slotId,
    String? label,
    int? savedAt,
    int? createdAt,
    int? score,
  }) => SaveState(
    packageId: packageId,
    stageId: stageId,
    lineId: lineId,
    ended: ended,
    values: values,
    passedChecks: passedChecks,
    score: score ?? this.score,
    rngState: rngState,
    drawCount: drawCount,
    routeId: routeId,
    routeIndex: routeIndex,
    evalAt: evalAt,
    slotId: slotId ?? this.slotId,
    label: label ?? this.label,
    createdAt: createdAt ?? this.createdAt,
    savedAt: savedAt ?? this.savedAt,
  );

  /// 校验存档能否用于当前包。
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

/// 存档槽位集合：手动 20 个 + 自动 5 个，互不挤占。
///
/// 设计要点（避免「每幕自动存」拖慢游戏）：
/// - 存档对象只有几十个整数，编码一次不到 1KB；
/// - 自动存档由宿主在**进入关卡时**触发一次，不在每句台词触发；
/// - 本类只做内存策略（谁替谁），落盘交给宿主异步写。
class SaveSlots {
  SaveSlots._();

  /// 手动槽上限。
  static const int maxManual = 20;

  /// 自动槽上限。
  static const int maxAuto = 5;

  /// 把一份存档放进槽位集合，返回新的列表（纯函数，便于测试）。
  ///
  /// - 自动存档：写满 [maxAuto] 后淘汰最旧的**自动**槽，绝不动手动槽。
  /// - 手动存档：写满 [maxManual] 后淘汰最旧的**手动**槽。
  static List<SaveState> put(List<SaveState> current, SaveState save) {
    final auto = save.isAuto;
    final list = List<SaveState>.from(current)..removeWhere((s) => s.slotId == save.slotId);
    list.add(save);
    final sameKind = [
      for (final s in list)
        if (s.isAuto == auto) s,
    ]..sort((a, b) => a.savedAt.compareTo(b.savedAt));
    final limit = auto ? maxAuto : maxManual;
    if (sameKind.length > limit) {
      final overflow = sameKind.length - limit;
      final dropIds = {for (var i = 0; i < overflow; i++) sameKind[i].slotId};
      list.removeWhere((s) => dropIds.contains(s.slotId));
    }
    list.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return list;
  }

  /// 自动槽 id：`auto1..autoN` 循环使用。
  static String nextAutoSlotId(List<SaveState> current) {
    final used = {for (final s in current) if (s.isAuto) s.slotId};
    for (var i = 1; i <= maxAuto; i++) {
      if (!used.contains('auto$i')) return 'auto$i';
    }
    // 全满时覆盖最旧的
    final autos = [for (final s in current) if (s.isAuto) s]
      ..sort((a, b) => a.savedAt.compareTo(b.savedAt));
    return autos.first.slotId;
  }

  /// 手动槽 id：首个空位。
  static String nextManualSlotId(List<SaveState> current) {
    final used = {for (final s in current) if (!s.isAuto) s.slotId};
    for (var i = 1; i <= maxManual; i++) {
      if (!used.contains('m$i')) return 'm$i';
    }
    final manuals = [for (final s in current) if (!s.isAuto) s]
      ..sort((a, b) => a.savedAt.compareTo(b.savedAt));
    return manuals.first.slotId;
  }

  /// 最近的存档（任意类型），没有返回 null。
  static SaveState? latest(List<SaveState> slots) {
    if (slots.isEmpty) return null;
    final sorted = List<SaveState>.from(slots)
      ..sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return sorted.first;
  }

  static List<Map<String, dynamic>> toJson(List<SaveState> slots) =>
      [for (final s in slots) s.toJson()];

  static List<SaveState> fromJson(List<dynamic> raw) => [
    for (final e in raw)
      if (e is Map) SaveState.fromJson(Map<String, dynamic>.from(e)),
  ];
}
