/// 预设路线（route）：只做「在已有剧情图上指定一条合法路径」。
///
/// 这不是新的玩法层——每个节点都必须是包里已有的 stage id，
/// 引擎只负责校验与按序推进，不解释权重、不做 RPG 系统。
library;

/// 一条预设路线。
class Route {
  final String id;
  final String name;

  /// 依次经过的关卡 id（非空）。
  final List<String> nodes;

  /// 一句话说明（给玩家看）。
  final String summary;

  /// 难度标记（作者自定义，引擎只透传）。
  final int difficulty;

  const Route({
    required this.id,
    required this.name,
    required this.nodes,
    this.summary = '',
    this.difficulty = 0,
  });

  factory Route.fromJson(String id, Map<String, dynamic> json) {
    final rawNodes = json['nodes'];
    return Route(
      id: (json['id'] ?? id).toString().trim().isEmpty
          ? id
          : (json['id'] ?? id).toString().trim(),
      name: (json['name'] ?? '').toString().trim(),
      nodes: [
        if (rawNodes is List)
          for (final e in rawNodes)
            if (e.toString().trim().isNotEmpty) e.toString().trim(),
      ],
      summary: (json['summary'] ?? '').toString(),
      difficulty: (json['difficulty'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'nodes': nodes,
    if (summary.isNotEmpty) 'summary': summary,
    if (difficulty != 0) 'difficulty': difficulty,
  };
}
