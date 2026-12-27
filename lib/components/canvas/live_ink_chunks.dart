import 'dart:ui';

import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/data/tools/pen_feel.dart';

/// Display-only cache for long opaque, pressure-sampled strokes. A flat
/// overlapping join is safe on straight runs of nearly constant width.
/// Keep using the ordinary renderer through bends and pressure transitions.
class LiveInkChunks {
  final _fixed = <Path>[];
  var _start = 0;
  var _search = 96;

  void draw(
    Canvas canvas,
    Paint paint,
    List<PointVector> samples,
    StrokeOptions options,
    Path Function(List<Offset>) smooth,
  ) {
    // Never commit samples that the stabilizer may still adjust.
    while (_search + 32 < samples.length) {
      final i = _search++;
      if (!_straight(samples, i, options.size)) continue;
      _fixed.add(smooth(_outline(samples, options, i + 3, false)));
      _start = i - 2;
      _search = i + 96;
    }
    for (final path in _fixed) {
      canvas.drawPath(path, paint);
    }
    canvas.drawPath(
      smooth(_outline(samples, options, samples.length, true)),
      paint,
    );
  }

  bool _straight(List<PointVector> points, int i, double size) {
    final chord = points[i + 4] - points[i - 4];
    final length = chord.distance;
    if (length < size * 2) return false;
    final axis = chord / length;
    for (var j = i - 3; j <= i + 4; j++) {
      final step = points[j] - points[j - 1];
      if (step.dx * axis.dx + step.dy * axis.dy <= 0 ||
          (step.dx * axis.dy - step.dy * axis.dx).abs() > .14 * step.distance ||
          (points[j].pressure! - points[i].pressure!).abs() > .06)
        return false;
    }
    return true;
  }

  List<Offset> _outline(
    List<PointVector> samples,
    StrokeOptions options,
    int end,
    bool last,
  ) {
    final part = options.detached();
    if (_start > 0) {
      part.start = StrokeEndOptions.start(cap: false, taperEnabled: false);
    }
    if (!last) part.end = StrokeEndOptions.end(cap: false, taperEnabled: false);
    // Interior runs already have input history. Disable the library's
    // initial short-stroke trimming there, preserving the actual pen width.
    final points = getStrokePoints(
      samples.sublist(_start, end),
      options: _start == 0 ? part : part.copyWith(size: 0),
    );
    return getStrokeOutlinePoints(points, options: part);
  }
}
