import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/editor/selection_layout.dart';
import 'package:saber/components/toolbar/dock_layout.dart';
import 'package:saber/data/editor/dock_position.dart';

void main() {
  test(
    'rotation prefers bottom right, falls back away from edges and dock',
    () {
      const size = Size(500, 400);
      const frame = Rect.fromLTWH(200, 150, 100, 80);
      final first = SelectionLayout.rotateTarget(size, frame, Rect.zero)!;
      expect(first.size, const Size.square(44));
      expect(first.left, greaterThan(frame.right));
      expect(first.top, greaterThan(frame.bottom));
      expect(
        SelectionLayout.rotateTarget(size, frame, first)!.right,
        lessThan(frame.left),
      );
      final nearEdge = frame.shift(const Offset(195, 165));
      final other = SelectionLayout.rotateTarget(size, nearEdge, Rect.zero)!;
      expect(other.right, lessThan(nearEdge.left));
      expect(other.bottom, lessThan(nearEdge.top));
    },
  );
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
