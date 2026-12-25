import 'dart:math';
import 'dart:ui';

import 'package:saber/data/tools/hold_geometry.dart';

extension EditableGeometry on HoldGeometry {
  List<Offset> get handles =>
      kind.oval ? [for (var i = 0; i < 4; i++) ovalPoint(i * pi / 2)] : anchors;

  HoldGeometry moved(int index, Offset target) {
    if (kind == .parabola) return moveParabolaPoint(index, target);
    if (kind.oval) {
      // Project onto the existing axis. Its opposite end stays fixed.
      final opposite = handles[(index + 2) % 4];
      final axis = Offset.fromDirection(rotation + index * pi / 2);
      final delta = target - opposite;
      final radius = max(.001, (delta.dx * axis.dx + delta.dy * axis.dy) / 2);
      final axes = index.isEven
          ? Offset(radius, radii.dy)
          : Offset(radii.dx, radius);
      return HoldGeometry(
        .ellipse,
        [opposite + axis * radius],
        radii: axes,
        rotation: rotation,
      );
    }
    return moveCorner(index, target, align: kind.closed && index == 0);
  }
}
