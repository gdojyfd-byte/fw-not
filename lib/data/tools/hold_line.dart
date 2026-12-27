import 'dart:async';
import 'dart:math';
import 'dart:ui';

import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/tools/hold_geometry.dart';
import 'package:saber/data/tools/hold_recognizer.dart';
import 'package:saber/data/tools/hold_shape_config.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:sbn/tool_id.dart';

/// Tracks one gesture. Distances for the hold are in logical screen pixels,
/// while the stroke itself stays in page coordinates.
class HoldLine {
  static const delay = HoldConfig.delay;

  static bool appliesTo(ToolId tool, bool enabled) =>
      enabled && (tool == .fountainPen || tool == .ballpointPen);

  new(
    this.stroke,
    this.screenStart,
    this.redraw, {
    this.lines = true,
    this.shapes = false,
  });

  final Stroke stroke;
  late final _raw = <Offset>[stroke.firstPosition];
  final Offset screenStart;
  final void Function() redraw;
  final bool lines, shapes;
  Timer? _timer;
  Offset? _anchor;
  var _cancelled = false;
  var _extent = 0.0, _scale = 1.0;
  HoldGeometry? _locked;
  Offset? _cornerOffset;
  var _initialRadius = 0.0;
  late Offset _tip;
  late double _distance;

  void update(
    Offset screen,
    Offset position,
    double? pressure, [
    Duration? time,
  ]) {
    if (_locked != null) {
      if (!_cancelled) _drag(_locked!, position);
      return;
    }
    _raw.add(position);
    stroke.addSample(position, pressure, time);
    if (_cancelled) return;
    _tip = position;
    _distance = (screen - screenStart).distance;
    // Measure zoom away from the origin. Closed paths end near zero.
    if (_distance > _extent) {
      _extent = _distance;
      final length = (position - stroke.firstPosition).distance;
      if (length > 0) _scale = _extent / length;
    }
    if (_distance < HoldConfig.minLength &&
        (!shapes || _extent < HoldConfig.minEdge)) {
      _timer?.cancel();
      _anchor = null;
      return;
    }
    if (_anchor != null && (screen - _anchor!).distance <= HoldConfig.jitter)
      return;
    _anchor = screen;
    _timer?.cancel();
    _timer = Timer(delay, _recognize);
  }

  void _recognize() {
    if (Pen.currentStroke != stroke || _cancelled) return;
    final straight =
        _distance >= HoldConfig.minLength &&
        Stroke.followsLine(_raw, HoldConfig.lineError);
    if (straight && !lines) return;
    final geometry = straight
        ? HoldGeometry(.line, [
            stroke.firstPosition,
            snapEdge(stroke.firstPosition, _tip),
          ])
        : shapes
        ? HoldRecognizer(_scale).recognize(_raw)
        : null;
    if (geometry == null) return;
    _locked = geometry;

    if (geometry.kind.oval)
      _initialRadius = (_tip - geometry.anchors.first).distance;
    stroke.setGeometry(geometry);
    redraw();
  }

  void _drag(HoldGeometry original, Offset tip) {
    final a = original.anchors;
    if (original.kind == .line) {
      stroke.moveLineEnd(tip, snapAngle: HoldConfig.snap);
    } else if (original.kind.oval) {
      final factor =
          max(1 / _scale, (tip - a.first).distance) /
          max(1 / _scale, _initialRadius);
      stroke.setGeometry(
        HoldGeometry(
          original.kind,
          a,
          radii: original.radii * factor,
          rotation: original.rotation,
        ),
      );
    } else if (original.kind == .parabola) {
      stroke.setGeometry(original.moveParabolaPoint(2, tip));
    } else {
      if (original.kind.closed) {
        // Subtract the initial dead zone once. Persist the grab offset so
        // subsequent changes of direction are tracked one-to-one.
        if (_cornerOffset == null) {
          final delta = tip - _tip;
          final slop = HoldConfig.closedDragSlop / _scale;
          if (delta.distance <= slop) return;
          _cornerOffset = a.first - _tip - delta * (slop / delta.distance);
        }
        stroke.setGeometry(
          original.moveCorner(0, tip + _cornerOffset!, align: true),
        );
        return;
      }

      final fixed = a.sublist(0, a.length - 1);
      if (fixed.length >= 3 &&
          (tip - fixed.first).distance * _scale <= HoldConfig.close) {
        final closed = HoldGeometry(polygonKind(fixed.length), fixed);
        _locked = closed;
        _cornerOffset = Offset.zero;
        stroke.setGeometry(closed.moveCorner(0, tip, align: true));
      } else {
        stroke.setGeometry(
          HoldGeometry(.polyline, [...fixed, snapEdge(fixed.last, tip)]),
        );
      }
    }
  }

  void cancel() {
    _timer?.cancel();
    _cancelled = true;
  }
}
