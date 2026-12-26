import 'dart:math';
import 'dart:ui';

import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/tools/hold_shape_config.dart';
import 'package:saber/data/tools/select.dart';
import 'package:sbn/tool_id.dart';

enum LassoIssue { open, small, moved, empty, curved, short, late }

/// Screen-space movement. A single wobble may be quite large. Several
/// successive steps in the same direction indicate writing even at low speed.
class PlanetHold {
  new(this.start, {required bool touch})
    : limit = touch ? 14 : 10,
      _last = start;
  final Offset start;
  final double limit;
  Offset _last;
  var _travel = 0.0;
  var _steps = 0;

  bool moved(Offset position) {
    final distance = (position - start).distance;
    if (distance > limit) return true;
    final step = (position - _last).distance;
    if (step < 1) return false;
    _last = position;
    _travel += step;
    _steps++;
    return _steps >= 3 && distance >= limit * .55 && distance >= .9 * _travel;
  }
}

/// A temporary selection boundary. Nothing here is serialized with the ink.
class PlanetLoop {
  new _(this.stroke, this.vertices, this.path);
  final Stroke stroke;
  final List<Offset> vertices;
  final Path path;
  static const minimum = 48.0;
  static const window = Duration(seconds: 8);
  static const undoDuration = Duration(seconds: 4);
  static const outside = 3.0;
  static const penRadius = 8.0;
  static const freshRadius = 14.0;
  static const touchRadius = 16.0;
  static const writingPause = Duration(milliseconds: 800);
  static const previewDelay = Duration(milliseconds: 200);
  static const dotSize = 5.0;
  static const lineError = .15;
  static const turn = 290 * pi / 180;
  static const gapRatio = .60;

  static bool pen(ToolId id) => id == .fountainPen || id == .ballpointPen;

  // Retain only recognized raw boundaries, for the lifetime of the stroke.
  // A translation never changes the original input or the note format.
  static final _boundaries = Expando<List<Offset>>();

  static PlanetLoop? detect(Stroke stroke, double scale, {List<Offset>? raw}) {
    if (stroke.geometry != null ||
        !pen(stroke.toolId) ||
        scale <= 0 ||
        stroke.isEmpty)
      return null;
    final source = raw ?? _boundaries[stroke];
    if (source == null && stroke.sampleBounds.shortestSide * scale < minimum)
      return null;
    final input = source ?? stroke.positions;
    if (input.length < 4) return null;
    final shift = stroke.firstPosition - input.first;
    final points = shift == Offset.zero
        ? input
        : [for (final point in input) point + shift];
    final bounds = source == null
        ? stroke.sampleBounds
        : (Path()..addPolygon(points, false)).getBounds();
    if (bounds.shortestSide * scale < minimum) return null;
    final gap = (points.last - points.first).distance;
    final near = gap <= min(HoldConfig.close / scale, bounds.shortestSide * .3);
    // Signed winding cancels backtracking. In particular, a slow, noisy C
    // cannot gain angle by repeatedly moving back and forth.
    var angle = 0.0;
    var prev = points.first - bounds.center;
    for (var i = 1; i < points.length; i++) {
      final v = points[i] - bounds.center;
      angle += atan2(_cross(prev, v), prev.dx * v.dx + prev.dy * v.dy);
      prev = v;
    }
    final almost = angle.abs() >= turn && gap <= gapRatio * bounds.shortestSide;
    final loop = near || almost
        ? points
        : _trimCrossing(points, minimum / scale);
    if (loop == null) return null;
    final path = Path()..addPolygon(loop, true);
    final box = path.getBounds();
    if (box.shortestSide * scale < minimum) return null;
    var twiceArea = 0.0;
    for (var i = 0; i < loop.length; i++) {
      twiceArea += _cross(loop[i], loop[(i + 1) % loop.length]);
    }
    if (twiceArea.abs() < box.width * box.height * .35) return null;
    if (raw != null) _boundaries[stroke] = raw;
    return PlanetLoop._(stroke, loop, path);
  }

  static double _cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;

  // Search the entire stroke, prioritizing long loops over small local
  // crossings. Bound the search on high-rate devices, keeping original ink.
  static List<Offset>? _trimCrossing(List<Offset> p, double minimumSide) {
    final step = max(1, (p.length / 320).ceil());
    final last = p.length - 1;
    for (var i = 0; i + step < last; i += step) {
      final a = p[i], d = p[i + step] - a;
      for (var j = last; j - step > i + step; j -= step) {
        final b = p[j], e = p[j - step] - b;
        if ((a.dx - b.dx).abs() > d.dx.abs() + e.dx.abs() ||
            (a.dy - b.dy).abs() > d.dy.abs() + e.dy.abs())
          continue;
        final det = _cross(d, e);
        if (det.abs() < 1e-9) continue;
        final t = _cross(b - a, e) / det, u = _cross(b - a, d) / det;
        if (t >= 0 && t <= 1 && u >= 0 && u <= 1) {
          final candidate = [a + d * t, ...p.sublist(i + step, j - step + 1)];
          if ((Path()..addPolygon(candidate, true)).getBounds().shortestSide >=
              minimumSide)
            return candidate;
        }
      }
    }
    return null;
  }

  SelectResult? contents(
    EditorPage page, {
    Set<Stroke> ignore = const {},
    bool touch = false,
    bool erase = false,
    LassoFilter filter = const LassoFilter(),
  }) {
    final ink = page.strokes.where((s) => s != stroke && !ignore.contains(s));
    final result = Select.inside(
      path,
      stroke.pageIndex,
      ink,
      page.images.where(
        (image) => image is! PdfEditorImage && image != page.backgroundImage,
      ),
      touch: !erase && touch,
      expandGroups: !erase,
      filter: erase ? const LassoFilter() : filter,
    );
    return result.isEmpty ? null : result;
  }

  bool cuts(List<Offset> line, double scale) => cutIssue(line, scale) == null;

  static double _distance(Offset point, Offset a, Offset b) {
    final edge = b - a;
    if (edge.distanceSquared == 0) return (point - a).distance;
    final d = point - a;
    final t = (d.dx * edge.dx + d.dy * edge.dy) / edge.distanceSquared;
    return (d - edge * t.clamp(0.0, 1.0)).distance;
  }

  LassoIssue? cutIssue(List<Offset> line, double scale, {Duration? duration}) {
    if (line.length < 2 || !Stroke.followsLine(line, lineError))
      return LassoIssue.curved;
    // A G can sweep through 290 degrees, but its bar ends deep inside
    // the enclosure. Keep it selectable without interpreting a strike as
    // an erase command. A real crossing has already had its tails removed.
    final bounds = path.getBounds();
    if ([
      vertices.first,
      vertices.last,
    ].any((v) => (v - bounds.center).distance < bounds.shortestSide * .2))
      return LassoIssue.open;
    // Chord speed is independent of polling frequency. Unknown timing keeps
    // the strict pen-on-ink rule, as does ordinary handwriting.
    final us = duration?.inMicroseconds ?? 0;
    final speed = us <= 0
        ? 0
        : ((line.last - line.first).distance *
                  scale *
                  Duration.microsecondsPerSecond /
                  us)
              .round();
    final fast = speed >= 1000;
    final allowance = fast
        ? min(24.0, 12 + (speed - 1000) * .002) / scale
        : 0.0;
    bool reachesEdge(Offset point) {
      if (!fast) return stroke.hitsInk(point, 0);
      for (var j = 0; j < vertices.length; j++) {
        if (_distance(
              point,
              vertices[j],
              vertices[(j + 1) % vertices.length],
            ) <=
            allowance + 1e-6)
          return true;
      }
      return false;
    }

    var central = false;
    var first = double.infinity, last = double.negativeInfinity;
    var length = 0.0;
    for (var i = 1; i < line.length; i++) {
      final a = line[i - 1], d = line[i] - a;
      if (d.distanceSquared == 0) continue;
      if (_distance(bounds.center, a, line[i]) <= bounds.shortestSide * .25)
        central = true;
      for (var j = 0; j < vertices.length; j++) {
        final b = vertices[j], c = vertices[(j + 1) % vertices.length];
        final v = _cross(d, b - a), w = _cross(d, c - a);
        if ((v > 0) == (w > 0)) continue;
        final t = _cross(b - a, c - b) / (w - v);
        if (t >= 0 && t <= 1) {
          final at = length + t * d.distance;
          first = min(first, at);
          last = max(last, at);
        }
      }
      length += d.distance;
    }
    // Require a real crossing on at least one side. A fast stroke may
    // miss the opposite edge, but it must still traverse the middle.
    if (!central || !first.isFinite) return LassoIssue.short;
    final margin = fast ? 1e-6 : outside;
    final before = first * scale >= margin && !path.contains(line.first);
    final after =
        (length - last) * scale >= margin && !path.contains(line.last);
    if (!before && !after) return LassoIssue.short;
    if (!before) {
      if (!reachesEdge(line.first)) return LassoIssue.short;
      first = 0;
    }
    if (!after) {
      if (!reachesEdge(line.last)) return LassoIssue.short;
      last = length;
    }
    if (last - first < path.getBounds().shortestSide * .35)
      return LassoIssue.short;
    // A tangent (or two exterior grazes) must not delete the contents.
    var offset = 0.0;
    for (var i = 1; i < line.length; i++) {
      final a = line[i - 1], b = line[i], distance = (b - a).distance;
      if (distance == 0) continue;
      final lo = max(first, offset), hi = min(last, offset + distance);
      if (hi > lo &&
          path.contains(
            Offset.lerp(a, b, ((hi + lo) / 2 - offset) / distance)!,
          ))
        return null;
      offset += distance;
    }
    return LassoIssue.short;
  }
}
