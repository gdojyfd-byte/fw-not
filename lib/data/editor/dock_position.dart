import 'package:flutter/widgets.dart';

enum DockPosition {
  up(Alignment.topCenter),
  right(Alignment.centerRight),
  down(Alignment.bottomCenter),
  left(Alignment.centerLeft),
  topLeft(Alignment.topLeft),
  topRight(Alignment.topRight),
  bottomRight(Alignment.bottomRight),
  bottomLeft(Alignment.bottomLeft);

  new(this.alignment);
  final Alignment alignment;
  bool get vertical => alignment.y == 0;
  bool get corner => alignment.x != 0 && alignment.y != 0;

  static DockPosition fromName(String name) => values.asNameMap()[name] ?? down;

  /// Normalize both axes so all eight targets work in a wide split view too.
  static DockPosition nearest(Offset point, Size size) {
    final p = Offset(
      2 * point.dx / size.width - 1,
      2 * point.dy / size.height - 1,
    );
    double distance(DockPosition d) =>
        (p - Offset(d.alignment.x, d.alignment.y)).distanceSquared;
    return values.reduce((a, b) => distance(a) <= distance(b) ? a : b);
  }
}
