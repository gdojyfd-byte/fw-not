import 'dart:math';

import 'package:flutter/widgets.dart';

/// All coordinates are logical pixels in the safe editor viewport.
class SelectionLayout {
  const new(this.size, this.frame, this.dock, this.rotation);
  final Size size;
  final Rect frame, dock;
  final Rect? rotation;

  static Iterable<Rect> _outside(Rect area, Rect obstacle) sync* {
    if (!area.overlaps(obstacle) || obstacle.isEmpty) {
      yield area;
      return;
    }
    yield Rect.fromLTRB(area.left, area.top, area.right, obstacle.top);
    yield Rect.fromLTRB(area.left, obstacle.bottom, area.right, area.bottom);
    yield Rect.fromLTRB(area.left, area.top, obstacle.left, area.bottom);
    yield Rect.fromLTRB(obstacle.right, area.top, area.right, area.bottom);
  }

  Iterable<Rect> get free {
    Iterable<Rect> areas = [(Offset.zero & size).deflate(4)];
    for (final obstacle in [if (!dock.isEmpty) dock.inflate(4), ?rotation]) {
      areas = areas
          .expand((r) => _outside(r, obstacle))
          .where((r) => !r.isEmpty);
    }
    return areas;
  }

  Rect bar(Size desired) {
    Rect? best;
    var score = double.infinity;
    void consider(Rect area, double penalty) {
      if (area.height < 46 || area.width < 46) return;
      final w = min(area.width, desired.width),
          h = min(area.height, desired.height);
      final x = (frame.center.dx - w / 2)
          .clamp(area.left, max(area.left, area.right - w))
          .toDouble();
      final y = (frame.top - 12 - h)
          .clamp(area.top, max(area.top, area.bottom - h))
          .toDouble();
      final r = Rect.fromLTWH(x, y, w, h);
      final cost =
          penalty +
          (desired.width - w) * 4 +
          (desired.height - h) * 4 +
          (x + w / 2 - frame.center.dx).abs() +
          min(
            (r.bottom - frame.top + 12).abs(),
            (r.top - frame.bottom - 12).abs(),
          );
      if (cost < score) {
        best = r;
        score = cost;
      }
    }

    for (final area in free) {
      for (final r in _outside(area, frame.inflate(12))) {
        consider(
          r,
          r.bottom <= frame.top
              ? 0
              : r.top >= frame.bottom
              ? 1
              : 500,
        );
      }
      // A selection larger than the viewport can surround the whole screen.
      consider(area.intersect(frame.deflate(23)), 10000);
      consider(area, 20000);
    }
    return best ?? Rect.zero;
  }
}

class SelectionMenuLayout extends InheritedWidget {
  const new({super.key, required this.layout, required super.child});
  final SelectionLayout layout;

  static SelectionLayout of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SelectionMenuLayout>()!.layout;

  @override
  bool updateShouldNotify(SelectionMenuLayout oldWidget) =>
      layout != oldWidget.layout;
}
