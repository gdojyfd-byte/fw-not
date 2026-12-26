import 'dart:math';
import 'dart:ui';

import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/data/tools/ink_pattern.dart';

/// Canvas and PDF consume exactly the same filled primitives.
abstract interface class PatternSink {
  void disc(Offset center, double radius);
  void strip(Offset p, Offset q, Offset s, Offset t);
}

class _CanvasSink implements PatternSink {
  new(this.path);
  final Path path;
  @override
  void disc(Offset center, double radius) =>
      path.addOval(Rect.fromCircle(center: center, radius: radius));
  @override
  void strip(Offset p, Offset q, Offset s, Offset t) {
    path
      ..moveTo(p.dx - s.dx, p.dy - s.dy)
      ..lineTo(q.dx - t.dx, q.dy - t.dy)
      ..lineTo(q.dx + t.dx, q.dy + t.dy)
      ..lineTo(p.dx + s.dx, p.dy + s.dy)
      ..close();
  }
}

/// One centerline, one continuous phase, independent of zoom and sample rate.
/// Only visual ink is interrupted. Recognition and hit testing use the original
/// full path. Each painted span uses the pressure at its two interpolated ends.
class PatternTrace {
  new(this.style, this.width);
  final InkPattern style;
  final double width;
  final _fixed = Path();
  final _cursor = _Cursor();
  var _through = 0;
  Path? _tip;

  void append() => _tip = null;

  void paint(
    Canvas canvas,
    Paint paint,
    List<PointVector> points,
    StrokeOptions options,
  ) {
    if (points.isEmpty || width <= 0) return;
    // InkDynamics can smooth the last 16 samples and replace the tip. Keep a
    // margin and do not freeze the pressure ramp of very short strokes.
    if (_tip == null && points.length - _through > 56 && points.length > 1) {
      final until = points.length - 24;
      if (_through > 0 || (points[until] - points.first).distance > width * 2) {
        _cursor.trace(
          points,
          options,
          style,
          _through,
          until,
          _CanvasSink(_fixed),
        );
        _through = until;
      }
    }
    if (_through > 0) canvas.drawPath(_fixed, paint);
    if (_tip == null) {
      _tip = Path();
      _cursor.copy().trace(
        points,
        options,
        style,
        _through,
        points.length - 1,
        _CanvasSink(_tip!),
      );
    }
    canvas.drawPath(_tip!, paint);
  }

  static Path path(
    List<PointVector> points,
    StrokeOptions options,
    InkPattern style,
  ) {
    final path = Path();
    write(points, options, style, _CanvasSink(path));
    return path;
  }

  static void write(
    List<PointVector> points,
    StrokeOptions options,
    InkPattern style,
    PatternSink sink,
  ) => _Cursor().trace(points, options, style, 0, points.length - 1, sink);
}

class _Cursor {
  var part = 0;
  double used = 0;
  var pressure = .5;

  _Cursor copy() => _Cursor()
    ..part = part
    ..used = used
    ..pressure = pressure;

  void trace(
    List<PointVector> points,
    StrokeOptions options,
    InkPattern style,
    int start,
    int end,
    PatternSink sink,
  ) {
    final w = options.size;
    if (end < 0 || w <= 0 || !w.isFinite) return;
    final pattern = style.intervals;
    double radius(double p) =>
        max(w * .05, w * options.easing(.5 + options.thinning * (p - .5)));
    if (start == 0) {
      pressure = points.first.pressure ?? .5;
      sink.disc(points.first, radius(pressure));
    }
    for (var i = start + 1; i <= end; i++) {
      final a = points[i - 1], b = points[i];
      final delta = b - a;
      final length = delta.distance;
      if (length <= 0 || !length.isFinite) continue;
      final r0 = radius(pressure);
      if (options.simulatePressure && b.pressure == null) {
        final speed = min(1.0, length / w);
        pressure += (1 - speed - pressure) * speed * .275;
      } else {
        pressure = b.pressure ?? .5;
      }
      final r1 = radius(pressure);
      final normal = Offset(-delta.dy, delta.dx) / length;
      var at = 0.0;
      while (at < length) {
        final interval = pattern.isEmpty ? double.infinity : pattern[part] * w;
        final step = min(length - at, max(0.0, interval - used));
        if (part.isEven) {
          final u = at / length, v = (at + step) / length;
          final p = a + delta * u, q = a + delta * v;
          final rp = r0 + (r1 - r0) * u, rq = r0 + (r1 - r0) * v;
          if (step > 0) {
            if (used == 0 && (i > 1 || at > 0)) sink.disc(p, rp);
            sink.strip(p, q, normal * rp, normal * rq);
          }
          sink.disc(q, rq);
        }
        at += step;
        used += step;
        if (used >= interval - 1e-9) {
          part = (part + 1) % pattern.length;
          used = 0;
        }
      }
    }
  }
}
