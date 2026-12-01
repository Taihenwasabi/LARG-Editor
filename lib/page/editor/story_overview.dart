/// 剧情俯瞰：把关卡与分支画成一张图。
///
/// 定位：**只用来粗略看结构**。改稿一律回到关卡卡片，这张图不接收编辑操作，
/// 点节点只会把卡片树定位到那一关。
///
/// 图上能直接看出的几件事：
/// - 从第一关出发**走不到**的关卡（灰掉）
/// - **死路**：读完没有出口，玩家会卡住（橙色）
/// - 每关的台词量 / 分支数
library;

import 'package:flutter/material.dart';
import 'package:larg_editor/i18n/i18n.dart';
import 'package:larg_editor/page/editor/editor_models.dart';
import 'package:larg_editor/theme/tokens.dart';

class StoryOverview extends StatelessWidget {
  final EditablePack pack;
  final int? selectedStage;
  final ValueChanged<int> onPick;

  const StoryOverview({
    super.key,
    required this.pack,
    required this.selectedStage,
    required this.onPick,
  });

  static const double _nodeW = 168;
  static const double _nodeH = 64;
  static const double _gapX = 68;
  static const double _gapY = 16;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (pack.stages.isEmpty) {
      return Center(child: Text(t('editor.empty')));
    }

    final layout = _layout();
    final width = layout.maxX + _nodeW + 24;
    final height = layout.maxY + _nodeH + 24;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: Text(
            t('editor.play.overview.tip'),
            style: TextStyle(fontSize: 11, color: scheme.outline),
          ),
        ),
        Expanded(
          child: InteractiveViewer(
            constrained: false,
            minScale: 0.4,
            maxScale: 2.0,
            boundaryMargin: const EdgeInsets.all(80),
            child: SizedBox(
              width: width,
              height: height,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: _EdgePainter(
                        edges: layout.edges,
                        positions: {
                          for (final n in layout.nodes)
                            n.index: Offset(n.x, n.y),
                        },
                        color: scheme.outlineVariant,
                      ),
                    ),
                  ),
                  for (final node in layout.nodes)
                    Positioned(
                      left: node.x,
                      top: node.y,
                      width: _nodeW,
                      height: _nodeH,
                      child: _NodeCard(
                        stage: pack.stages[node.index],
                        index: node.index,
                        selected: selectedStage == node.index,
                        unreachable: node.unreachable,
                        deadEnd: node.deadEnd,
                        onTap: () => onPick(node.index),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// 从第一关做 BFS 分层；走不到的关卡单独堆在最后一列。
  _Layout _layout() {
    final ids = <String, int>{};
    for (var i = 0; i < pack.stages.length; i++) {
      final id = pack.stages[i].id.trim();
      if (id.isNotEmpty) ids[id] = i;
    }

    final depth = <int, int>{};
    final edges = <_Edge>[];
    final queue = <int>[0];
    depth[0] = 0;
    while (queue.isNotEmpty) {
      final cur = queue.removeAt(0);
      final stage = pack.stages[cur];
      for (final cp in stage.checkpoints) {
        final nextId = cp.next.trim();
        if (nextId.isEmpty) continue;
        final target = ids[nextId];
        if (target == null) continue;
        edges.add(_Edge(from: cur, to: target));
        if (!depth.containsKey(target)) {
          depth[target] = (depth[cur] ?? 0) + 1;
          queue.add(target);
        }
      }
    }

    var maxDepth = 0;
    for (final d in depth.values) {
      if (d > maxDepth) maxDepth = d;
    }
    // 走不到的关卡集中放到最右一列，视觉上自然分离。
    for (var i = 0; i < pack.stages.length; i++) {
      if (!depth.containsKey(i)) depth[i] = maxDepth + 1;
    }

    final columnCount = <int, int>{};
    final nodes = <_Node>[];
    var maxX = 0.0;
    var maxY = 0.0;
    for (var i = 0; i < pack.stages.length; i++) {
      final d = depth[i]!;
      final row = columnCount[d] ?? 0;
      columnCount[d] = row + 1;
      final stage = pack.stages[i];
      final reachable = i == 0 || edges.any((e) => e.to == i);
      final node = _Node(
        index: i,
        x: 12 + d * (_nodeW + _gapX),
        y: 12 + row * (_nodeH + _gapY),
        unreachable: !reachable,
        deadEnd: stage.checkpoints.isEmpty,
      );
      nodes.add(node);
      if (node.x > maxX) maxX = node.x;
      if (node.y > maxY) maxY = node.y;
    }
    return _Layout(nodes: nodes, edges: edges, maxX: maxX, maxY: maxY);
  }
}

class _Layout {
  final List<_Node> nodes;
  final List<_Edge> edges;
  final double maxX;
  final double maxY;

  const _Layout({
    required this.nodes,
    required this.edges,
    required this.maxX,
    required this.maxY,
  });
}

class _Node {
  final int index;
  final double x;
  final double y;
  final bool unreachable;
  final bool deadEnd;

  const _Node({
    required this.index,
    required this.x,
    required this.y,
    required this.unreachable,
    required this.deadEnd,
  });
}

class _Edge {
  final int from;
  final int to;

  const _Edge({required this.from, required this.to});
}

class _NodeCard extends StatelessWidget {
  final EditableStage stage;
  final int index;
  final bool selected;
  final bool unreachable;
  final bool deadEnd;
  final VoidCallback onTap;

  const _NodeCard({
    required this.stage,
    required this.index,
    required this.selected,
    required this.unreachable,
    required this.deadEnd,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final borderColor = selected
        ? scheme.primary
        : unreachable
        ? scheme.error
        : deadEnd
        ? Colors.orange
        : scheme.outlineVariant;
    return Material(
      color: unreachable
          ? scheme.surfaceContainerLow
          : scheme.surfaceContainerHighest,
      shape: RoundedRectangleBorder(
        borderRadius: FiftyRadii.mdRadius,
        side: BorderSide(color: borderColor, width: selected ? 1.6 : 0.8),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: FiftyRadii.mdRadius,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.movie_filter_outlined,
                    size: 13,
                    color: unreachable ? scheme.outline : scheme.primary,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      stage.id.isEmpty ? stage.fileName : stage.id,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: unreachable ? scheme.outline : scheme.onSurface,
                      ),
                    ),
                  ),
                  Text(
                    '${index + 1}',
                    style: TextStyle(fontSize: 10, color: scheme.outline),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${stage.lines.length} 句 · ${stage.checkpoints.length} 支',
                style: TextStyle(fontSize: 10.5, color: scheme.outline),
              ),
              if (unreachable)
                Text(
                  t('editor.play.unreachable'),
                  style: TextStyle(fontSize: 10, color: scheme.error),
                )
              else if (deadEnd)
                Text(
                  t('editor.play.deadEnd'),
                  style: const TextStyle(fontSize: 10, color: Colors.orange),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EdgePainter extends CustomPainter {
  final List<_Edge> edges;
  final Map<int, Offset> positions;
  final Color color;

  _EdgePainter({
    required this.edges,
    required this.positions,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    const nodeW = StoryOverview._nodeW;
    const nodeH = StoryOverview._nodeH;
    for (final edge in edges) {
      final fromPos = positions[edge.from];
      final toPos = positions[edge.to];
      if (fromPos == null || toPos == null) continue;
      final start = Offset(fromPos.dx + nodeW, fromPos.dy + nodeH / 2);
      final end = Offset(toPos.dx, toPos.dy + nodeH / 2);
      final mid = (start.dx + end.dx) / 2;
      final path = Path()
        ..moveTo(start.dx, start.dy)
        ..cubicTo(mid, start.dy, mid, end.dy, end.dx, end.dy);
      canvas.drawPath(path, paint);
      canvas.drawCircle(end, 2.2, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(covariant _EdgePainter old) =>
      old.edges != edges || old.color != color || old.positions != positions;
}
