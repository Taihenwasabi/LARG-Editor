/// 云存档同步的**纯逻辑**：只决定「该推、该拉、还是合并」，不联网。
///
/// 宿主（小程序/桌面）负责：
/// 1. 把 `plan()` 给的结果发到自己的服务端；
/// 2. 把服务端返回的信封传回 `plan()`。
///
/// 这样引擎不需要网络库，也能让所有端用同一套冲突策略。
library;

import 'package:larg_editor/engine/model/save_state.dart';

/// 一次同步的信封。
class RemoteSaveEnvelope {
  final String packageId;
  final String deviceId;

  /// 云端最后更新时间（毫秒）。
  final int updatedAt;

  final List<SaveState> slots;

  const RemoteSaveEnvelope({
    required this.packageId,
    this.deviceId = '',
    required this.updatedAt,
    this.slots = const [],
  });

  Map<String, dynamic> toJson() => {
    'packageId': packageId,
    'deviceId': deviceId,
    'updatedAt': updatedAt,
    'slots': [for (final s in slots) s.toJson()],
  };

  factory RemoteSaveEnvelope.fromJson(Map<String, dynamic> json) {
    final raw = json['slots'];
    return RemoteSaveEnvelope(
      packageId: (json['packageId'] ?? '').toString(),
      deviceId: (json['deviceId'] ?? '').toString(),
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
      slots: [
        if (raw is List)
          for (final e in raw)
            if (e is Map) SaveState.fromJson(Map<String, dynamic>.from(e)),
      ],
    );
  }
}

/// 同步动作。
enum SyncAction {
  /// 本地更新，需要推上去。
  push,

  /// 云端更新，需要拉下来。
  pull,

  /// 两边都有新内容，按槽位合并后推上去。
  merge,

  /// 空，什么都不用做。
  none,
}

/// 同步决策。
class SyncPlan {
  final SyncAction action;
  final List<SaveState> slots;
  final String reason;

  const SyncPlan(this.action, this.slots, this.reason);

  Map<String, dynamic> toJson() => {
    'action': action.name,
    'slots': [for (final s in slots) s.toJson()],
    'reason': reason,
  };
}

class SaveSync {
  SaveSync._();

  /// 决策。
  ///
  /// 规则（确定性，便于测试与多端一致）：
  /// - 云端为空 → push；
  /// - 本地为空 → pull；
  /// - 否则按 slotId 合并，**同槽取 savedAt 更新的一方**；
  ///   - 合并结果与本地一致 → push（本地更新过，或本来就一样）
  ///   - 合并结果与云端一致 → pull（云端更新过）
  ///   - 两边都有独有槽位 → merge（合并后推上去）
  static SyncPlan plan({
    required String packageId,
    required List<SaveState> local,
    RemoteSaveEnvelope? remote,
  }) {
    if (remote == null || remote.slots.isEmpty) {
      return SyncPlan(SyncAction.push, local, '云端没有存档');
    }
    if (local.isEmpty) {
      return SyncPlan(SyncAction.pull, remote.slots, '本地没有存档');
    }

    final merged = <String, SaveState>{};
    final localById = {for (final s in local) s.slotId: s};
    var localNewer = false;
    var remoteNewer = false;
    for (final s in remote.slots) {
      if (!localById.containsKey(s.slotId)) remoteNewer = true;
      merged[s.slotId] = s;
    }
    for (final s in local) {
      final cloud = merged[s.slotId];
      if (cloud == null) {
        merged[s.slotId] = s;
        localNewer = true;
      } else if (s.savedAt > cloud.savedAt) {
        merged[s.slotId] = s;
        localNewer = true;
      } else if (s.savedAt < cloud.savedAt) {
        remoteNewer = true;
      }
    }
    final mergedList = merged.values.toList()
      ..sort((a, b) => b.savedAt.compareTo(a.savedAt));

    if (localNewer && remoteNewer) {
      return SyncPlan(SyncAction.merge, mergedList, '两边各有更新的槽位');
    }
    if (localNewer) {
      return SyncPlan(SyncAction.push, mergedList, '本地更新');
    }
    if (remoteNewer) {
      return SyncPlan(SyncAction.pull, mergedList, '云端更新');
    }
    return SyncPlan(SyncAction.none, mergedList, '两边一致');
  }

  /// 本地最后更新时间（取最大 savedAt）。
  static int lastUpdated(List<SaveState> slots) {
    var max = 0;
    for (final s in slots) {
      if (s.savedAt > max) max = s.savedAt;
    }
    return max;
  }
}
