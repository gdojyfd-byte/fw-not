import 'dart:math';
import 'dart:ui';

import 'package:saber/data/tools/hold_shape_config.dart';

enum GeometryKind {
  line,
  polyline,
  triangle,
  quadrilateral,
  rectangle,
  square,
  polygon,
  ellipse,
  circle,
  parabola;

  bool get oval => this == ellipse || this == circle;
  bool get closed => this != line && this != polyline && this != parabola;
}

/// Immutable so copies can share it. On disk and inside Stroke, the origin is
/// the first ink sample. While dragging we work in absolute page coordinates.
class HoldGeometry {
  new(
    this.kind,
    List<Offset> anchors, {
    this.radii = Offset.zero,
    this.rotation = 0,
  }) : anchors = List.unmodifiable(anchors);

  final GeometryKind kind;
  final List<Offset> anchors;
  final Offset radii;
  final double rotation;

  HoldGeometry shift(Offset delta) => HoldGeometry(
    kind,
    [for (final p in anchors) p + delta],
    radii: radii,
    rotation: rotation,
  );

  /// B(.5) = (start + end) / 4 + control / 2. Always use the
  /// gesture's original anchors, including when the ends coincide.
  HoldGeometry moveParabolaPoint(int index, Offset target) {
    assert(kind == .parabola);
    final next = [...anchors];
    if (index != 1) next[1] += (target - anchors[index]) / 4;
    next[index] = target;
    return HoldGeometry(kind, next);
  }

  /// Both incident edges share this one anchor. Resolve conflicts per axis
  /// against the unsnapped target so traversal order cannot change the result.
  HoldGeometry moveCorner(int index, Offset target, {bool align = false}) {
    assert(!kind.oval && kind != .parabola);
    var x = target.dx, y = target.dy;
    if (align) {
      var vertical = HoldConfig.cornerSnap, horizontal = HoldConfig.cornerSnap;
      for (final adjacent in [
        anchors[(index - 1) % anchors.length],
        anchors[(index + 1) % anchors.length],
      ]) {
        final d = target - adjacent;
        if (d.distanceSquared == 0) continue;
        final angle = atan2(d.dy.abs(), d.dx.abs());
        if (angle < horizontal) {
          horizontal = angle;
          y = adjacent.dy;
        }
        if (pi / 2 - angle < vertical) {
          vertical = pi / 2 - angle;
          x = adjacent.dx;
        }
      }
    }
    final position = Offset(x, y);
    if ((anchors[index] - position).distanceSquared == 0) return this;
    final free = kind == .rectangle || kind == .square;
    return HoldGeometry(
      free ? .quadrilateral : kind,
      [...anchors]..[index] = position,
    );
  }

  Offset ovalPoint(double angle) {
    final x = radii.dx * cos(angle), y = radii.dy * sin(angle);
    return anchors.first +
        Offset(
          x * cos(rotation) - y * sin(rotation),
          x * sin(rotation) + y * cos(rotation),
        );
  }

  // Version 1 sampling is deterministic so stale metadata can be discarded
  // without relying on page numbers, bounding boxes or checksums.
  Iterable<Offset> samples() sync* {
    if (kind == .line) {
      yield* anchors;
      yield anchors.last;
    } else if (kind.oval) {
      for (var i = 0; i < 128; i++) {
        yield ovalPoint(i * pi / 64);
      }
      yield ovalPoint(0);
    } else if (kind == .parabola) {
      final [start, vertex, end] = anchors;
      // Interpolate all three handles, including an off-centre middle handle.
      final bend = vertex - (start + end) / 2;
      for (var i = 0; i <= 96; i++) {
        final t = i / 96;
        yield start * (1 - t) + end * t + bend * (4 * t * (1 - t));
      }
    } else {
      yield anchors.first;
      for (var i = 1; i < anchors.length + (kind.closed ? 1 : 0); i++) {
        final a = anchors[i - 1], b = anchors[i % anchors.length];
        // Keep corners even in Saber's decimated preview. Samples very close
        // to the join limit rounding by the standard quadratic path renderer.
        for (var j = 1; j <= 16; j++) {
          final t = j == 1
              ? .002
              : j == 15
              ? .998
              : j / 16;
          yield Offset.lerp(a, b, t)!;
        }
      }
    }
  }

  Map<String, dynamic> toJson() => {
    'v': 1,
    'kind': kind.name,
    'closed': kind.closed,
    if (kind.oval) ...{
      'center': [anchors.first.dx, anchors.first.dy],
      'radii': [radii.dx, radii.dy],
      'rotation': rotation,
    } else
      'anchors': [
        for (final p in anchors) [p.dx, p.dy],
      ],
  };

  static HoldGeometry? read(Object? data, List<Offset> ink) {
    if (data is! Map || data['v'] != 1 || ink.isEmpty) return null;
    final kind = GeometryKind.values
        .where((k) => k.name == data['kind'])
        .firstOrNull;
    if (kind == null || data['closed'] != kind.closed) return null;
    Offset? pair(Object? value) {
      if (value case [final num x, final num y] when x.isFinite && y.isFinite) {
        return Offset(x.toDouble(), y.toDouble());
      }
      return null;
    }

    final HoldGeometry geometry;
    if (kind.oval) {
      final center = pair(data['center']), radii = pair(data['radii']);
      final angle = data['rotation'];
      if (center == null ||
          radii == null ||
          radii.dx <= 0 ||
          radii.dy <= 0 ||
          angle is! num ||
          !angle.isFinite ||
          (kind == .circle && radii.dx != radii.dy))
        return null;
      geometry = HoldGeometry(
        kind,
        [center],
        radii: radii,
        rotation: angle.toDouble(),
      );
    } else {
      final raw = data['anchors'];
      if (raw is! List || raw.length > HoldConfig.maxEdges + 1) return null;
      final valid = switch (kind) {
        .line => raw.length == 2,
        .triangle || .parabola => raw.length == 3,
        .rectangle || .square || .quadrilateral => raw.length == 4,
        .polygon => raw.length >= 5,
        _ => raw.length >= 3,
      };
      if (!valid) return null;
      final points = raw.map(pair).whereType<Offset>().toList();
      if (points.length != raw.length) return null;
      geometry = HoldGeometry(kind, points);
    }
    var i = 0;
    for (final p in geometry.samples()) {
      if (i >= ink.length ||
          !p.isFinite ||
          (ink[i++] - ink.first - p).distance > HoldConfig.pointTolerance)
        return null;
    }
    return i == ink.length ? geometry : null;
  }
}
