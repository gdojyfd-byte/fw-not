import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/pattern_trace.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pen_feel.dart';

/// Replay synthetic pen input without touching Pen.currentStroke or history.
class InkPreview extends CustomPainter {
  new(this.pen, this.feel);
  final Pen pen;
  final PenFeel feel;

  @override
  void paint(Canvas canvas, Size size) {
    final options = pen.options.detached(complete: true);
    if (!pen.pressureEnabled) options.simulatePressure = false;
    final ink = InkDynamics(feel, pen.toolId == .fountainPen, 1);
    final samples = <PointVector>[];
    final scale = min(1.0, size.height / (options.size + 36));
    for (var i = 0; i <= 120; i++) {
      final u = i / 120;
      final t = feel.liveliness == null ? u : u + .10 * sin(2 * pi * u);
      final point = Offset(
        10 + (size.width / scale - 20) * t,
        size.height / (2 * scale) + sin(t * 4 * pi) * 13 + .6 * sin(i * 1.6),
      );
      final p = pen.pressureEnabled ? .5 + sin(2 * pi * t) * .37 : null;
      if (feel.active) {
        final us = feel.liveliness == null
            ? i * 5000
            : ((size.width / scale - 20) * 1e6 / (120 * 1300) * i).round();
        ink.add(samples, options, point, p, Duration(microseconds: us));
      } else {
        if (p != null) options.simulatePressure = false;
        samples.add(PointVector.fromOffset(offset: point, pressure: p));
      }
    }
    if (feel.active) ink.finish(options);
    if (pen.pattern != .solid) {
      canvas.save();
      canvas.scale(scale);
      canvas.drawPath(
        PatternTrace.path(samples, options, pen.pattern),
        Paint()..color = pen.color,
      );
      canvas.restore();
      return;
    }
    final outline = getStroke(samples, options: options);
    if (outline.isEmpty) return;
    canvas.save();
    canvas.scale(scale);
    canvas.drawPath(
      Stroke.smoothPathFromPolygon(outline),
      Paint()..color = pen.color,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(InkPreview oldDelegate) => true;
}
