import 'dart:math';

import 'package:flutter/widgets.dart';

/// All coordinates are logical pixels in the safe editor viewport.
class SelectionLayout {
  const new(this.size, this.frame, this.dock, this.rotation);
  final Size size;
  final Rect frame, dock;
  final Rect? rotation;

  /// When the page is zoomed so far that neither end of an axis is
  /// reachable, keep the frame controls on the visible part of the ink.
  /// Transforms still use the complete page-space bounds.
  static Rect visibleFrame(Rect ink, Size size, Rect dock) {
    final viewport = Offset.zero & size;
    if (!ink.overlaps(viewport)) return ink;
    final areas = _outside(viewport, dock.isEmpty ? dock : dock.inflate(4));
    final room = areas.reduce(
      (a, b) => a.width * a.height > b.width * b.height ? a : b,
    );
    final horizontal =
        ink.left < room.left && ink.right > room.right && room.width > 120;
    final vertical =
        ink.top < room.top && ink.bottom > room.bottom && room.height > 180;
    return Rect.fromLTRB(
      horizontal ? room.left + 22 : ink.left,
      vertical ? room.top + 62 : ink.top,
      horizontal ? room.right - 22 : ink.right,
      vertical ? room.bottom - 56 : ink.bottom,
    );
  }

  static Rect? rotateTarget(Size size, Rect frame, Rect dock) {
    final viewport = (Offset.zero & size).deflate(2);
    final corners = [
      Alignment.bottomRight,
      Alignment.bottomLeft,
      Alignment.topRight,
      Alignment.topLeft,
    ];
    for (final offset in [
      const Offset(33, 33),
      const Offset(46, 0),
      const Offset(0, 46),
    ]) {
      for (final corner in corners) {
        final p =
            corner.withinRect(frame) +
            Offset(corner.x * offset.dx, corner.y * offset.dy);
        final r = Rect.fromCenter(center: p, width: 44, height: 44);
        if (viewport.contains(r.topLeft) &&
            viewport.contains(r.bottomRight) &&
            !dock.overlaps(r))
          return r;
      }
    }
    return null;
  }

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

  /// Find a scrollable area touching the invoking button. Prefer the side
  /// away from the ink, even when it cannot fit the entire list.
  Rect popup(Rect bar, Offset button) {
    Rect? best;
    var score = double.infinity;
    void consider(Rect area, double penalty) {
      if (area.width < 128 || area.height < 88) return;
      final width = min(272.0, area.width);
      final left = (button.dx - width / 2)
          .clamp(area.left, max(area.left, area.right - width))
          .toDouble();
      final r = Rect.fromLTWH(left, area.top, width, area.height);
      final nearest = Offset(
        button.dx.clamp(r.left, r.right),
        button.dy.clamp(r.top, r.bottom),
      );
      final cost =
          penalty +
          (nearest - button).distance +
          (272 - width) * 2 +
          max(0, 510 - r.height);
      if (cost < score) {
        best = r;
        score = cost;
      }
    }

    for (final area in free) {
      for (final side in _outside(area, bar.inflate(8))) {
        for (final r in _outside(side, frame.inflate(10))) {
          consider(r, 0);
        }
        consider(side, 500);
      }
      consider(area, 1000);
    }
    return best ??
        free.fold(
          Rect.zero,
          (a, b) => a.width * a.height > b.width * b.height ? a : b,
        );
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
