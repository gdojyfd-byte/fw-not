import 'dart:math';
import 'dart:ui';

import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/tools/hold_geometry.dart';
import 'package:saber/data/tools/select.dart';

extension SelectionBounds on SelectResult {
  bool get locked =>
      strokes.any((s) => s.locked) || images.any((i) => i.locked);
  String? get commonGroup {
    final ids = {
      for (final ink in strokes) ink.groupId,
      for (final image in images) image.groupId,
    };
    return ids.singleOrNull;
  }

  bool get canRotate =>
      images.isEmpty && !strokes.any((s) => s is RectangleStroke);
  Rect get bounds => [
    for (final s in strokes) s.highQualityPath.getBounds(),
    for (final i in images) i.dstRect,
  ].reduce((a, b) => a.expandToInclude(b));
}

/// Always apply to the gesture's initial state to avoid cumulative rounding.
class SelectionTransform {
  new(
    this.origin, {
    this.dx = 1,
    this.dy = 1,
    this.angle = 0,
    this.translation = Offset.zero,
  });
  final Offset origin, translation;
  final double dx, dy, angle;

  static double snap(double radians) {
    final nearest = (radians / (pi / 4)).round() * pi / 4;
    return (nearest - radians).abs() < pi / 36 ? nearest : radians;
  }

  Offset map(Offset p) {
    final d = p - origin;
    return origin +
        translation +
        Offset(
          dx * d.dx * cos(angle) - dy * d.dy * sin(angle),
          dx * d.dx * sin(angle) + dy * d.dy * cos(angle),
        );
  }

  HoldGeometry geometry(HoldGeometry g) {
    final anchors = g.anchors.map(map).toList();
    if (!g.kind.oval) return HoldGeometry(g.kind, anchors);
    // Principal axes of the transformed ellipse from the symmetric matrix A Aᵀ.
    final u = map(g.ovalPoint(0)) - anchors.first;
    final v = map(g.ovalPoint(pi / 2)) - anchors.first;
    final a = u.dx * u.dx + v.dx * v.dx,
        b = u.dy * u.dy + v.dy * v.dy,
        c = u.dx * u.dy + v.dx * v.dy;
    final d = sqrt((a - b) * (a - b) + 4 * c * c);
    final major = sqrt((a + b + d) / 2);
    if (d < 1e-9 * (a + b))
      return HoldGeometry(.circle, anchors, radii: Offset(major, major));
    return HoldGeometry(
      .ellipse,
      anchors,
      radii: Offset(major, (u.dx * v.dy - u.dy * v.dx).abs() / major),
      rotation: atan2(2 * c, a - b) / 2,
    );
  }
}

class SelectionSnapshot {
  new(SelectResult selection)
    : ink = {
        for (final s in selection.strokes)
          s: s.copy()
            ..locked = s.locked
            ..groupId = s.groupId,
      },
      images = {
        for (final i in selection.images) i: (i.dstRect, i.locked, i.groupId),
      };
  final Map<Stroke, Stroke> ink;
  final Map<EditorImage, (Rect, bool, String?)> images;

  void restore() {
    for (final entry in ink.entries) {
      final s = entry.key, source = entry.value;
      s
        ..restoreShape(source)
        ..color = source.color
        ..locked = source.locked
        ..groupId = source.groupId;
      s.options.size = source.options.size;
      if (s is CircleStroke && source is CircleStroke) {
        s.center = source.center;
        s.radius = source.radius;
      }
      if (s is RectangleStroke && source is RectangleStroke)
        s.rect = source.rect;
    }
    images.forEach((i, state) {
      i
        ..locked = state.$2
        ..groupId = state.$3
        ..dstRect = state.$1;
    });
  }

  void apply(SelectionTransform t) {
    ink.forEach((s, source) {
      if (s is CircleStroke && source is CircleStroke) {
        s.center = t.map(source.center);
        s.radius = source.radius * sqrt((t.dx * t.dy).abs());
      } else if (s is RectangleStroke && source is RectangleStroke) {
        s.rect = Rect.fromPoints(
          t.map(source.rect.topLeft),
          t.map(source.rect.bottomRight),
        );
      } else if (t.dx == 1 && t.dy == 1 && t.angle == 0) {
        s.restoreShape(source);
        s.shift(t.translation);
      } else if (source.editableGeometry case final geometry?) {
        s.setGeometry(t.geometry(geometry));
      } else {
        s.mapSamples(source, t.map);
      }
      s.markPolygonNeedsUpdating();
    });
    images.forEach((image, state) {
      image.dstRect = Rect.fromPoints(
        t.map(state.$1.topLeft),
        t.map(state.$1.bottomRight),
      );
    });
  }
}
