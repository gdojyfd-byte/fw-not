import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:saber/data/editor/dock_position.dart';

/// Geometry in logical pixels relative to the editor's safe canvas Stack.
/// Menus can depend on [of] to follow a drag, rotation or fullscreen change.
class DockLayout extends InheritedWidget {
  const new({
    super.key,
    required this.position,
    required this.bounds,
    required super.child,
  });

  final DockPosition position;
  final Rect bounds;

  static Rect of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DockLayout>()?.bounds ??
      Rect.zero;

  @override
  bool updateShouldNotify(DockLayout oldWidget) =>
      position != oldWidget.position || bounds != oldWidget.bounds;

  static const cell = 46.0;
  static const padding = 5.0;
  static const separator = 8.0;
  static const gap = 8.0;

  static Rect target(Size size, DockPosition position, int count) {
    final margin = min(
      12.0,
      max(0.0, (size.shortestSide - cell - padding * 2) / 2),
    );
    final area = (Offset.zero & size).deflate(margin);
    const thickness = cell + padding * 2;
    final length = count * cell + padding * 2 + 2 * separator;
    final Size desired;
    if (position.corner) {
      const edge = 4 * cell + padding * 2;
      // Leave space for a menu below or above the grid in a narrow window.
      final height = area.width < edge + 240
          ? min(edge, max(thickness, area.height - 112))
          : edge;
      desired = Size(edge, height);
    } else {
      desired = position.vertical
          ? Size(thickness, length)
          : Size(length, thickness);
    }
    return position.alignment.inscribe(
      Size(min(area.width, desired.width), min(area.height, desired.height)),
      area,
    );
  }

  /// Try each side of the dock and keep the closest feasible placement.
  static Offset avoid(Rect dock, Size size, Size child, Offset preferred) {
    final xMax = max(0.0, size.width - child.width);
    final yMax = max(0.0, size.height - child.height);
    Offset fit(Offset p) =>
        Offset(p.dx.clamp(0.0, xMax), p.dy.clamp(0.0, yMax));
    final p = fit(preferred);
    if (dock.isEmpty) return p;
    final obstacle = dock.inflate(gap);
    if (!obstacle.overlaps(p & child)) return p;
    final choices = [
      Offset(p.dx, obstacle.top - child.height),
      Offset(p.dx, obstacle.bottom),
      Offset(obstacle.left - child.width, p.dy),
      Offset(obstacle.right, p.dy),
    ].map(fit).where((o) => !obstacle.overlaps(o & child));
    if (choices.isEmpty) return p;
    return choices.reduce(
      (a, b) => (a - p).distanceSquared <= (b - p).distanceSquared ? a : b,
    );
  }
}

/// A canvas Stack child that measures the real menu (including text scale)
/// and moves only the menu, never the canvas or its pointer coordinates.
class const DockAvoider({
  super.key,
  required final Widget child,
  final bool trailing = false,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => CustomSingleChildLayout(
    delegate: _AvoidDock(DockLayout.of(context), trailing),
    child: child,
  );
}

class _AvoidDock extends SingleChildLayoutDelegate {
  const new(this.dock, this.trailing);
  final Rect dock;
  final bool trailing;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final dx = size.width - childSize.width;
    return DockLayout.avoid(
      dock,
      size,
      childSize,
      Offset(
        trailing ? dx - 12 : dx / 2,
        size.height - childSize.height - (trailing ? 12 : 16),
      ),
    );
  }

  @override
  bool shouldRelayout(_AvoidDock oldDelegate) =>
      oldDelegate.dock != dock || oldDelegate.trailing != trailing;
}
