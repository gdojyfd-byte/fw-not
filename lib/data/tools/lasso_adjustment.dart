import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/tools/select.dart';

/// Defers a possible selection drag until tap and hold can be distinguished.
class LassoAdjustment {
  new(
    this.down,
    this.page,
    this.selection,
    this.target,
    this.remove,
    this.refresh,
  ) {
    _timer = Timer(kLongPressTimeout, () {
      if (!remove) _apply();
    });
  }
  final PointerDownEvent down;
  final EditorPage page;
  final SelectResult selection;
  final Stroke target;
  final bool remove;
  final void Function() refresh;
  late final Timer _timer;
  var applied = false;

  static Stroke? hit(EditorPage page, Offset point, double tolerance) {
    // Prefer actual ink before allowing a little finger imprecision.
    for (final extra in [0.0, tolerance]) {
      for (final s in page.strokes.reversed) {
        if (s.locked || s.isEmpty) continue;
        final radius = extra + s.options.size / 2;
        final hit = switch (s) {
          CircleStroke(geometry: null) =>
            ((point - s.center).distance - s.radius).abs() <= radius,
          RectangleStroke() =>
            s.rect.inflate(radius).contains(point) &&
                !s.rect.deflate(radius).contains(point),
          _ => s.hitsInk(point, extra) || s.lowQualityPath.contains(point),
        };
        if (hit) return s;
      }
    }
    return null;
  }

  void _apply() {
    if (Select.currentSelect.selectResult != selection ||
        !Select.currentSelect.doneSelecting ||
        !page.strokes.contains(target))
      return;
    bool member(Stroke s) =>
        !s.locked &&
        (s == target || target.groupId != null && s.groupId == target.groupId);
    final strokes = selection.strokes;
    if (remove) {
      strokes.removeWhere(member);
    } else {
      for (final s in page.strokes.where(member)) {
        if (!strokes.contains(s)) strokes.add(s);
      }
    }
    if (target.groupId != null) {
      for (final image in page.images) {
        if (image.locked || image.groupId != target.groupId) continue;
        if (remove) {
          selection.images.remove(image);
        } else if (!selection.images.contains(image)) {
          selection.images.add(image);
        }
      }
    }
    applied = true;
    page.redrawStrokes();
    refresh();
  }

  void finish({bool tap = false}) {
    if (tap && remove && _timer.isActive) _apply();
    _timer.cancel();
  }
}
