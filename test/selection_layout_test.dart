import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/editor/selection_layout.dart';
import 'package:saber/components/toolbar/dock_layout.dart';
import 'package:saber/data/editor/dock_position.dart';

void main() {
  const menu = Size(322, 46);
  test('selection menu prefers centered above, then below', () {
    for (final y in [10.0, 220.0, 470.0]) {
      final frame = Rect.fromLTWH(320, y, 160, 24);
      final bar = SelectionLayout(
        const Size(800, 500),
        frame,
        Rect.zero,
        null,
      ).bar(menu);
      expect(bar.center.dx, frame.center.dx);
      expect(y == 10 ? bar.top - frame.bottom : frame.top - bar.bottom, 12);
    }
  });
  test('edge and split-screen placement avoids dock and handles', () {
    for (final size in [const Size(320, 240), const Size(800, 600)]) {
      final viewport = Offset.zero & size;
      for (final pos in DockPosition.values.take(4)) {
        final dock = DockLayout.target(size, pos, 15);
        for (final point in [
          viewport.topLeft,
          viewport.topRight,
          viewport.center,
          viewport.bottomLeft,
          viewport.bottomRight,
        ]) {
          final frame = Rect.fromCenter(center: point, width: 56, height: 24);
          final rotation = Rect.fromCenter(
            center: frame.bottomRight + const Offset(46, 46),
            width: 44,
            height: 44,
          );
          final bar = SelectionLayout(size, frame, dock, rotation).bar(menu);
          expect(bar.isEmpty, isFalse);
          expect(bar.intersect(viewport), bar);
          expect(
            [dock, rotation, frame].any(bar.overlaps),
            isFalse,
            reason: '$bar $frame $dock $rotation',
          );
        }
      }
    }
  });
}
