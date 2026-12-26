import 'dart:math';

import 'package:flutter/widgets.dart';
import 'package:saber/data/editor/dock_position.dart';

class DockEffects extends CustomPainter {
  const new(this.highlight, this.target, this.dock, this.progress);
  final Color highlight;
  final DockPosition? target;
  final Rect dock;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (target != null) {
      final unit = min(1.0, size.shortestSide / 340);
      for (final anchor in DockPosition.values) {
        final selected = anchor == target;
        final area = (Offset.zero & size).deflate(8 * unit);
        final rect = anchor.alignment.inscribe(
          (anchor.corner
                  ? const Size.square(58)
                  : anchor.vertical
                  ? const Size(38, 110)
                  : const Size(110, 38)) *
              unit,
          area,
        );
        final path = Path()
          ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(18)));
        final paint = Paint()
          ..color = highlight.withValues(alpha: selected ? .42 : .13);
        canvas.drawPath(path, paint);
        paint
          ..style = PaintingStyle.stroke
          ..strokeWidth = selected ? 3 : 2
          ..color = selected ? highlight : const Color(0xff856ace);
        if (selected) {
          canvas.drawPath(path, paint);
        } else {
          final contour = path.computeMetrics().first;
          for (double i = 0; i < contour.length; i += 10) {
            canvas.drawPath(contour.extractPath(i, i + 6), paint);
          }
        }
      }
      return;
    }
    final t = ((progress - .32) / .68).clamp(0.0, 1.0);
    if (t <= 0 || t >= 1) return;
    final vertical = dock.height > dock.width;
    final sign = vertical
        ? (dock.center.dx < size.width / 2 ? 1 : -1)
        : (dock.center.dy < size.height / 2 ? 1 : -1);
    final paint = Paint()..color = highlight.withValues(alpha: 1 - t * t);
    for (var i = -2; i <= 2; i++) {
      final length = min(130.0, dock.longestSide * .4);
      final across = i * length * (.33 + t * .16);
      final out =
          sign * (vertical ? dock.width / 2 : dock.height / 2) +
          sign * (5 + t * (i.isEven ? 21 : 33));
      final center =
          dock.center + (vertical ? Offset(out, across) : Offset(across, out));
      final r = sin(pi * t) * (i.isEven ? 7 : 4);
      // Stars follow the inner edge even when the dock is against a corner.
      final star = Path()
        ..moveTo(0, -r)
        ..quadraticBezierTo(0, 0, r * .8, 0)
        ..quadraticBezierTo(0, 0, 0, r)
        ..quadraticBezierTo(0, 0, -r * .8, 0)
        ..quadraticBezierTo(0, 0, 0, -r);
      canvas.drawPath(star.shift(center), paint);
    }
  }

  @override
  bool shouldRepaint(DockEffects old) =>
      old.highlight != highlight ||
      old.target != target ||
      old.dock != dock ||
      old.progress != progress;
}
