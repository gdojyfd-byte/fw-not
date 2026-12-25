import 'dart:math';
import 'dart:ui';

import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/tools/hold_shape_config.dart';
import 'package:saber/data/tools/select.dart';
import 'package:sbn/tool_id.dart';

/// A temporary selection boundary. Nothing here is serialized with the ink.
class PlanetLoop {
  new _(this.stroke, this.vertices, this.path);
  final Stroke stroke;
  final List<Offset> vertices;
  final Path path;
  static const minimum = 64.0;
  static const window = Duration(seconds: 5);
  static const undoDuration = Duration(seconds: 4);
  static const outside = 8.0;

  static bool pen(ToolId id) => id == .fountainPen || id == .ballpointPen;

  static PlanetLoop? detect(Stroke stroke, double scale) {
    if (!pen(stroke.toolId) || stroke.length < 4 || scale <= 0) return null;
    final bounds = stroke.sampleBounds;
    if (bounds.shortestSide * scale < minimum) return null;
    final points = stroke.positions;
    final gap = min(HoldConfig.close / scale, bounds.shortestSide * .3);
    var loop = points;
    if ((points.last - points.first).distance > gap) {
      // A stroke may run past its start. Keep the enclosed region, excluding
      // both tails. Bound the intersection search for high-rate pointers.
      final trim = _trimCrossing(points);
      if (trim == null) return null;
      loop = trim;
    }
    final path = Path()..addPolygon(loop, true);
    final box = path.getBounds();
    if (box.shortestSide * scale < minimum) return null;
    var twiceArea = 0.0;
    for (var i = 0; i < loop.length; i++) {
      twiceArea += _cross(loop[i], loop[(i + 1) % loop.length]);
    }
    // Retracing a line or drawing a figure eight isn't a single enclosure.
    if (twiceArea.abs() < box.width * box.height * .35) return null;
    return PlanetLoop._(stroke, loop, path);
  }

  static double _cross(Offset a, Offset b) => a.dx * b.dy - a.dy * b.dx;

  static List<Offset>? _trimCrossing(List<Offset> p) {
    final step = max(1, p.length ~/ 240);
    for (var i = 0; i < p.length ~/ 4; i += step) {
      final a = p[i], d = p[i + step] - a;
      for (var j = p.length - 1; j > p.length * .75; j -= step) {
        final b = p[j], e = p[j - step] - b;
        final det = _cross(d, e);
        if (det.abs() < 1e-9) continue;
        final t = _cross(b - a, e) / det, u = _cross(b - a, d) / det;
        if (t >= 0 && t <= 1 && u >= 0 && u <= 1) {
          return [a + d * t, ...p.sublist(i + step, j - step + 1)];
        }
      }
    }
    return null;
  }

  SelectResult? contents(EditorPage page) {
    final result = Select.inside(
      path,
      stroke.pageIndex,
      page.strokes.where((s) => s != stroke),
      page.images.where(
        (image) => image is! PdfEditorImage && image != page.backgroundImage,
      ),
    );
    return result.isEmpty ? null : result;
  }

  // Count transitions across the actual gesture, including samples either
  // side of a vertex. Tangencies do not change containment.
  bool cuts(List<Offset> line, double scale) {
    if (line.length < 2 ||
        (line.length > 2 && !Stroke.followsLine(line, HoldConfig.lineError)) ||
        path.contains(line.first) ||
        path.contains(line.last))
      return false;
    final crossings = <double>[];
    var length = 0.0;
    for (var i = 1; i < line.length; i++) {
      final a = line[i - 1], d = line[i] - a;
      if (d.distanceSquared == 0) continue;
      for (var j = 0; j < vertices.length; j++) {
        final b = vertices[j], c = vertices[(j + 1) % vertices.length];
        final v = _cross(d, b - a), w = _cross(d, c - a);
        if ((v > 0) == (w > 0)) continue;
        final t = _cross(b - a, c - b) / (w - v);
        if (t >= 0 && t < 1) crossings.add(length + t * d.distance);
      }
      length += d.distance;
    }
    crossings.sort();
    if (crossings.length != 2) return false;
    return crossings.first * scale >= outside &&
        (length - crossings.last) * scale >= outside &&
        crossings.last - crossings.first >= path.getBounds().shortestSide * .35;
  }
}
