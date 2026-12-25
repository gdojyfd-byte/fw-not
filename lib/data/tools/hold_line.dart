import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:sbn/tool_id.dart';

/// Tracks one gesture. Distances for the hold are in logical screen pixels,
/// while the stroke itself stays in page coordinates.
class HoldLine {
  static const delay = Duration(milliseconds: 700);
  static const jitter = 4.0;
  static const minLength = 40.0;
  static const maxDeviation = 0.05;
  static const snapAngle = 3 * pi / 180;

  static bool appliesTo(ToolId tool, bool enabled) =>
      enabled && (tool == .fountainPen || tool == .ballpointPen);

  new(this.stroke, this.screenStart, this.redraw);

  final Stroke stroke;
  final Offset screenStart;
  final void Function() redraw;
  Timer? _timer;
  Offset? _anchor;
  var _straight = false;
  var _cancelled = false;

  void update(Offset screen, Offset position, double? pressure) {
    if (_straight) {
      stroke.moveLineEnd(position, snapAngle: snapAngle);
      return;
    }

    stroke.addPoint(position, pressure);
    if (_cancelled) return;
    if ((screen - screenStart).distance < minLength) {
      _timer?.cancel();
      _anchor = null;
      return;
    }
    if (_anchor != null && (screen - _anchor!).distance <= jitter) return;
    _anchor = screen;
    _timer?.cancel();
    _timer = Timer(delay, () {
      if (Pen.currentStroke != stroke || !stroke.followsLine(maxDeviation)) {
        return;
      }
      _straight = true;
      // StrokeOptions.copyWith shares the pen's taper settings.
      stroke.options
        ..start = stroke.options.start.copyWith(customTaper: null)
        ..end = stroke.options.end.copyWith(customTaper: null)
        ..thinning = 0
        ..simulatePressure = false;
      stroke.convertToLine(snapAngle: snapAngle);
      stroke.markPolygonNeedsUpdating();
      redraw();
    });
  }

  void cancel() {
    _timer?.cancel();
    _cancelled = true;
  }
}
