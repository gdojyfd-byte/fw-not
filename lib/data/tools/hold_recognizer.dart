import 'dart:math';
import 'dart:ui';

import 'package:saber/data/tools/hold_geometry.dart';
import 'package:saber/data/tools/hold_shape_config.dart';

double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;
Offset _normal(Offset p) => Offset(-p.dy, p.dx);
double _angle(Offset a, Offset b) =>
    atan2(_dot(_normal(a), b).abs(), _dot(a, b));

Offset snapEdge(Offset a, Offset b) {
  final d = b - a;
  final angle = atan2(d.dy.abs(), d.dx.abs());
  if (angle < HoldConfig.snap) return Offset(b.dx, a.dy);
  if (angle > pi / 2 - HoldConfig.snap) return Offset(a.dx, b.dy);
  return b;
}

GeometryKind polygonKind(int n) => switch (n) {
  3 => .triangle,
  4 => .quadrilateral,
  _ => .polygon,
};

/// Fit once, in page coordinates. Only distances need conversion from pixels.
class HoldRecognizer {
  new(this.scale);
  final double scale;

  HoldGeometry? recognize(List<Offset> raw) {
    final points = _resample(raw);
    if (points.length < 3) return null;
    final closed =
        (points.first - points.last).distance * scale <= HoldConfig.close;
    final corners = <int>[0];
    if (!_split(points, 0, points.length - 1, corners)) return null;
    // Prefer a genuine change in tangent to an arc approximated by short chords.
    final turns = corners.skip(1).take(corners.length - 2).map((i) {
      final span = min(
        min(i, points.length - 1 - i),
        max(2, points.length ~/ 32),
      );
      return _angle(points[i] - points[i - span], points[i + span] - points[i]);
    }).toList();
    final sharp = turns.where((angle) => angle >= HoldConfig.minTurn).length;
    // At the narrow end of an ellipse even a short chord can turn by
    // 25 degrees. Require a stronger corner to veto a good oval fit.
    final smooth = turns.every((angle) => angle < HoldConfig.ovalCorner);
    if (closed && smooth) {
      final oval = _ellipse(points);
      if (oval != null) return oval;
    }
    if (!closed &&
        (sharp * 2 < turns.length || (turns.length >= 3 && smooth))) {
      final curve = _parabola(points);
      if (curve != null) return curve;
    }
    if (corners.length < 3 || sharp == 0 || (closed && corners.length < 4))
      return null;
    final vertices = [points.first];
    for (var i = 1; i < corners.length; i++) {
      final a = points[corners[i - 1]], b = points[corners[i]];
      if ((b - a).distance * scale < HoldConfig.minEdge) return null;
      if (i > 1) {
        final turn = _angle(a - points[corners[i - 2]], b - a);
        if (turn < HoldConfig.minTurn || turn > pi - HoldConfig.minTurn / 2)
          return null;
      }
      if (!closed || i < corners.length - 1)
        vertices.add(snapEdge(vertices.last, b));
    }
    if (!closed) return HoldGeometry(.polyline, vertices);
    if (vertices.length == 4) {
      final rect = _rectangle(vertices);
      if (rect != null) return rect;
    }
    // Align the closing edge before locking the corners.
    vertices.last = snapEdge(vertices.first, vertices.last);
    return HoldGeometry(polygonKind(vertices.length), vertices);
  }

  List<Offset> _resample(List<Offset> raw) {
    final result = [raw.first];
    final step = HoldConfig.sampleStep / scale;
    var remaining = step;
    for (var i = 1; i < raw.length; i++) {
      final d = raw[i] - raw[i - 1];
      final length = d.distance;
      while (remaining <= length) {
        result.add(raw[i - 1] + d * (remaining / length));
        remaining += step;
      }
      remaining -= length;
    }
    if (result.length > 1 && (result.last - raw.last).distance < step / 2)
      result.removeLast();
    result.add(raw.last);
    return result;
  }

  // Ramer-Douglas-Peucker with a per-edge relative tolerance. Project onto
  // the finite segment so a doubled-back stroke cannot pass as a short edge.
  bool _split(
    List<Offset> p,
    int start,
    int end,
    List<int> out, [
    int depth = 0,
  ]) {
    if (out.length > HoldConfig.maxEdges || depth > HoldConfig.maxEdges)
      return false;
    final d = p[end] - p[start];
    var limit = max(
      HoldConfig.jitter / scale,
      HoldConfig.edgeError * d.distance,
    );
    var split = -1;
    for (var i = start + 1; i < end; i++) {
      final v = p[i] - p[start];
      final t = d.distanceSquared == 0
          ? 0.0
          : (_dot(v, d) / d.distanceSquared).clamp(0.0, 1.0);
      final error = (v - d * t).distance;
      if (error > limit) {
        limit = error;
        split = i;
      }
    }
    if (split < 0) {
      out.add(end);
      return true;
    }
    return _split(p, start, split, out, depth + 1) &&
        _split(p, split, end, out, depth + 1);
  }

  HoldGeometry? _rectangle(List<Offset> v) {
    final sides = [for (var i = 0; i < 4; i++) v[(i + 1) % 4] - v[i]];
    for (var i = 0; i < 4; i++) {
      final side = sides[i], other = sides[(i + 2) % 4];
      if ((_angle(side, sides[(i + 1) % 4]) - pi / 2).abs() >
              HoldConfig.rightAngleError ||
          (side.distance - other.distance).abs() >
              HoldConfig.oppositeError * max(side.distance, other.distance) ||
          _angle(side, -other) > HoldConfig.rightAngleError)
        return null;
    }
    final axis = snapEdge(Offset.zero, sides[0] - sides[2]);
    final x = axis / axis.distance;
    final y = _normal(x);
    var width = (sides[0].distance + sides[2].distance) / 2;
    var height = (sides[1].distance + sides[3].distance) / 2;
    final square =
        (width - height).abs() <= HoldConfig.squareError * max(width, height);
    if (square) width = height = (width + height) / 2;
    final a = v.first, u = x * width, w = y * (height * _dot(y, sides[1]).sign);
    return HoldGeometry(square ? .square : .rectangle, [
      a,
      a + u,
      a + u + w,
      a + w,
    ]);
  }

  HoldGeometry? _ellipse(List<Offset> p) {
    // Principal axes of equally spaced samples, then fit the extents in
    // that rotated frame. Check radial residuals and a single revolution.
    final mean = p.reduce((a, b) => a + b) / p.length.toDouble();
    var xx = 0.0, xy = 0.0, yy = 0.0;
    for (final point in p) {
      final d = point - mean;
      xx += d.dx * d.dx;
      xy += d.dx * d.dy;
      yy += d.dy * d.dy;
    }
    final angle = atan2(2 * xy, xx - yy) / 2;
    final u = Offset.fromDirection(angle), v = _normal(u);
    final xs = p.map((q) => _dot(q, u)), ys = p.map((q) => _dot(q, v));
    final left = xs.reduce(min),
        right = xs.reduce(max),
        top = ys.reduce(min),
        bottom = ys.reduce(max);
    final center = u * ((left + right) / 2) + v * ((top + bottom) / 2);
    final a = (right - left) / 2, b = (bottom - top) / 2;
    if (min(a, b) * 2 * scale < HoldConfig.minCurve) return null;
    var turn = 0.0, travel = 0.0;
    Offset? last;
    for (final point in p) {
      final d = point - center;
      final q = Offset(_dot(d, u) / a, _dot(d, v) / b);
      if ((q.distance - 1).abs() > HoldConfig.ellipseError) return null;
      if (last != null) {
        final delta = atan2(_dot(_normal(last), q), _dot(last, q));
        turn += delta;
        travel += delta.abs();
      }
      last = q;
    }
    if ((turn.abs() - 2 * pi).abs() > HoldConfig.turnError ||
        travel > 2 * pi + HoldConfig.turnError)
      return null;
    final circle = (a - b).abs() <= HoldConfig.circleError * max(a, b);
    final r = (a + b) / 2;
    return HoldGeometry(
      circle ? .circle : .ellipse,
      [center],
      radii: circle ? Offset(r, r) : Offset(a, b),
      rotation: angle,
    );
  }

  HoldGeometry? _parabola(List<Offset> p) {
    final a = p.first, b = p.last;
    final width = (b - a).distance;
    if (width * scale < HoldConfig.minCurve) return null;
    final u = (b - a) / width, v = _normal(u);
    final depths = p.map((q) => _dot(q - a, v)).toList();
    final depth = depths.reduce((x, y) => x.abs() > y.abs() ? x : y);
    if (depth.abs() * scale < HoldConfig.minCurve) return null;
    // Compare at equal arc fractions and also measure the distance
    // to a U with straight sides and a rounded base.
    // A tall U spends much longer on the sides than a quadratic does.
    final radius = min(width / 2, depth.abs());
    final straight = depth.abs() - radius;
    var error = 0.0, roundedError = 0.0;
    var furthestX = 0.0;
    for (var i = 0; i < p.length; i++) {
      final t = i / (p.length - 1);
      final x = _dot(p[i] - a, u) / width, y = depths[i] / depth;
      if (x < -HoldConfig.curveError ||
          x > 1 + HoldConfig.curveError ||
          y < -HoldConfig.curveError)
        return null;
      if (furthestX - x > HoldConfig.curveError) return null;
      furthestX = max(furthestX, x);
      final side = (x - .5).abs() * 2;
      final bottom = max(0.0, (y * depth.abs() - straight) / radius);
      roundedError += pow(sqrt(side * side + bottom * bottom) - 1, 2);
      error += pow(x - t, 2) + pow(y - 4 * t * (1 - t), 2);
    }
    if (sqrt(error / p.length) > HoldConfig.curveError &&
        sqrt(roundedError / p.length) > HoldConfig.roundedError)
      return null;
    return _fitParabola(p);
  }

  // Samples are spaced by arc length, not by the Bezier parameter. Alternate
  // least squares for the control point with projection onto the fitted curve.
  HoldGeometry _fitParabola(List<Offset> p) {
    final a = p.first, b = p.last;
    final times = List.generate(p.length, (i) => i / (p.length - 1));
    var control = Offset.zero;
    for (var pass = 0; pass < 16; pass++) {
      var numerator = Offset.zero;
      var denominator = 0.0;
      for (var i = 1; i < p.length - 1; i++) {
        final t = times[i], s = 1 - t, w = 2 * s * t;
        numerator += (p[i] - a * (s * s) - b * (t * t)) * w;
        denominator += w * w;
      }
      if (denominator == 0) break;
      control = numerator / denominator;
      for (var i = 1; i < p.length - 1; i++) {
        final t = times[i], s = 1 - t;
        final tangent = ((control - a) * s + (b - control) * t) * 2;
        if (tangent.distanceSquared == 0) continue;
        final residual =
            p[i] - a * (s * s) - control * (2 * s * t) - b * (t * t);
        times[i] = (t + _dot(residual, tangent) / tangent.distanceSquared)
            .clamp(times[i - 1], times[i + 1]);
      }
    }
    return HoldGeometry(.parabola, [a, (a + b) / 4 + control / 2, b]);
  }
}
