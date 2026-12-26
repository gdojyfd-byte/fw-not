import 'dart:math';

import 'package:collection/collection.dart';
import 'package:fixnum/fixnum.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';
import 'package:one_dollar_unistroke_recognizer/one_dollar_unistroke_recognizer.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/live_ink_chunks.dart';
import 'package:saber/components/canvas/pattern_trace.dart';
import 'package:saber/data/extensions/list_extensions.dart';
import 'package:saber/data/extensions/point_extensions.dart';
import 'package:saber/data/tools/hold_geometry.dart';
import 'package:saber/data/tools/ink_pattern.dart';
import 'package:saber/data/tools/pen_feel.dart';
import 'package:sbn/has_size.dart';
import 'package:sbn/tool_id.dart';

class Stroke {
  InkPattern _pattern = InkPattern.solid;
  PatternTrace? _trace;
  InkPattern get pattern => _pattern;
  set pattern(InkPattern value) {
    if (_pattern == value || !InkPattern.supports(toolId)) return;
    _pattern = value;
    _trace = null;
  }

  void writePattern(PatternSink sink) =>
      PatternTrace.write(points, options, pattern, sink);

  void paintPattern(Canvas canvas, Paint paint) {
    if (_trace?.width != options.size)
      _trace = PatternTrace(pattern, options.size);
    _trace!.paint(canvas, paint, points, options);
  }

  int? layer;
  String? groupId;
  var locked = false;

  void _readSelectionFlags(Map<String, dynamic> json) {
    if (json['fwGroup'] case final String id when id.isNotEmpty) groupId = id;
    if (json['fwZ'] case final int z) layer = z;
    locked = json['fwLocked'] == true;
  }

  Map<String, dynamic> get selectionFlags => {
    if (groupId != null) 'fwGroup': groupId,
    if (layer != null) 'fwZ': layer,
    if (locked) 'fwLocked': true,
  };

  static final log = Logger('Stroke');

  @visibleForTesting
  @protected
  final List<PointVector> points = [];

  Offset get firstPosition => points.first;
  Offset get lastPosition => points.last;
  List<Offset> get positions => List.unmodifiable(points);
  HoldGeometry? _geometry;
  HoldGeometry? get geometry => _geometry?.shift(firstPosition);

  var _invalidGeometry = false;

  // PR #2 saved a three-sample line with a repeated end, uniform pressure
  // and disabled width dynamics. Never infer a shape from a damaged record.
  HoldGeometry? get editableGeometry {
    if (_geometry != null) return geometry;
    if (_invalidGeometry ||
        points.length != 3 ||
        (toolId != .fountainPen && toolId != .ballpointPen) ||
        !options.isComplete ||
        options.simulatePressure ||
        options.thinning != 0 ||
        options.start.taperEnabled ||
        options.end.taperEnabled ||
        points.first.pressure == null ||
        points.any((p) => !p.isFinite || p.pressure != points.first.pressure) ||
        (points[1] - points[2]).distanceSquared != 0 ||
        (points.first - points.last).distanceSquared == 0)
      return null;
    return HoldGeometry(.line, [points.first, points.last]);
  }

  bool hitsGeometry(Offset position, double tolerance) {
    if (_geometry == null && editableGeometry == null) return false;
    return hitsInk(position, tolerance);
  }

  Rect? _sampleBounds;
  Rect get sampleBounds =>
      _sampleBounds ??= (Path()..addPolygon(points, false)).getBounds();

  bool hitsInk(Offset position, double tolerance) {
    final radius = tolerance + options.size / 2;
    if (!sampleBounds.inflate(radius).contains(position)) return false;
    for (var i = 1; i < points.length; i++) {
      final v = position - points[i - 1], d = points[i] - points[i - 1];
      final t = d.distanceSquared == 0
          ? 0.0
          : ((v.dx * d.dx + v.dy * d.dy) / d.distanceSquared).clamp(0.0, 1.0);
      if ((v - d * t).distanceSquared <= radius * radius) return true;
    }
    return false;
  }

  // Preserve object identity for earlier add, move and colour history entries.
  void mapSamples(Stroke source, Offset Function(Offset) transform) {
    points.clear();
    for (final sample in source.points) {
      final p = transform(sample);
      points.add(PointVector(p.dx, p.dy, sample.pressure));
    }
    markPolygonNeedsUpdating();
  }

  void restoreShape(Stroke snapshot) {
    points
      ..clear()
      ..addAll(snapshot.points);
    pattern = snapshot.pattern;
    _geometry = snapshot._geometry;
    options
      ..thinning = snapshot.options.thinning
      ..simulatePressure = snapshot.options.simulatePressure
      ..isComplete = snapshot.options.isComplete
      ..smoothing = snapshot.options.smoothing
      ..streamline = snapshot.options.streamline
      ..start = snapshot.options.start
      ..end = snapshot.options.end;
    markPolygonNeedsUpdating();
  }

  void setGeometry(HoldGeometry value) {
    if (_geometry == null) {
      // copyWith on StrokeOptions shares the original pen's taper settings.
      options
        ..start = options.start.copyWith(customTaper: null)
        ..end = options.end.copyWith(customTaper: null)
        ..thinning = 0
        ..simulatePressure = false
        ..smoothing = 0
        ..streamline = 0
        ..isComplete = true;
      options.start.taperEnabled = false;
      options.end.taperEnabled = false;
    }
    points
      ..clear()
      ..addAll(value.samples().map((p) => PointVector(p.dx, p.dy, .5)));
    _geometry = value.shift(-firstPosition);
    markPolygonNeedsUpdating();
  }

  bool get isEmpty => points.isEmpty;
  int get length => points.length;

  int pageIndex;
  HasSize page;
  final ToolId toolId;

  static const defaultColor = Colors.black;
  static const defaultPressureEnabled = true;

  Color color;
  bool pressureEnabled;
  final StrokeOptions options;

  List<Offset>? _lowQualityPolygon, _highQualityPolygon;
  List<Offset> get lowQualityPolygon =>
      _lowQualityPolygon ??= getPolygon(quality: .low);
  List<Offset> get highQualityPolygon =>
      _highQualityPolygon ??= getPolygon(quality: .high);

  Path? _lowQualityPath, _highQualityPath;
  Path get lowQualityPath =>
      _lowQualityPath ??= getPath(lowQualityPolygon, smooth: false);
  Path get highQualityPath => _highQualityPath ??= getPath(highQualityPolygon);

  void shift(Offset offset) {
    if (offset == .zero) return;

    _sampleBounds = _sampleBounds?.shift(offset);
    _trace = null;
    points.shift(offset);
    _lowQualityPolygon?.shift(offset);
    _highQualityPolygon?.shift(offset);
    _lowQualityPath = _lowQualityPath?.shift(offset);
    _highQualityPath = _highQualityPath?.shift(offset);
  }

  void markPolygonNeedsUpdating() {
    _trace = null;
    _invalidateOutline();
  }

  void _invalidateOutline() {
    _sampleBounds = null;
    _lowQualityPolygon = null;
    _highQualityPolygon = null;
    _lowQualityPath = null;
    _highQualityPath = null;
  }

  new({
    required this.color,
    required this.pressureEnabled,
    required this.options,
    required this.pageIndex,
    required this.page,
    required this.toolId,
  });

  factory fromJson(
    Map<String, dynamic> json, {
    required int fileVersion,
    required int pageIndex,
    required HasSize page,
  }) {
    assert(json['i'] == pageIndex || json['i'] == null);
    switch (json['shape'] as String?) {
      case null:
        break;
      case 'circle':
        return CircleStroke.fromJson(
          json,
          fileVersion: fileVersion,
          pageIndex: pageIndex,
          page: page,
        ).._readSelectionFlags(json);
      case 'rect':
        return RectangleStroke.fromJson(
          json,
          fileVersion: fileVersion,
          pageIndex: pageIndex,
          page: page,
        ).._readSelectionFlags(json);
      default:
        log.severe('Unknown shape: ${json['shape']}');
    }

    final ToolId toolId = .parsePenType(json['ty'], fallback: .fountainPen);

    final options = StrokeOptions.fromJson(json);
    final pressureEnabled = json['pe'] ?? defaultPressureEnabled;
    if (toolId == .shapePen) {
      // Set smoothing and streamline to 0 for ShapePen
      // to mitigate https://github.com/saber-notes/saber/issues/1587
      options.smoothing = 0;
      options.streamline = 0;
    }

    final Color color;
    switch (json['c']) {
      case (final int value):
        color = Color(value);
      case (final Int64 value):
        color = Color(value.toInt());
      case null:
        color = defaultColor;
      default:
        throw Exception(
          'Invalid color value: (${json['c'].runtimeType}) ${json['c']}',
        );
    }

    final offset = Offset(json['ox'] ?? 0, json['oy'] ?? 0);
    final pointsJson = json['p'] as List<dynamic>;
    final Iterable<PointVector> points;
    if (fileVersion >= 13) {
      points = pointsJson.map(
        (point) => PointExtensions.fromBsonBinary(json: point, offset: offset),
      );
    } else {
      points = pointsJson.map(
        // ignore: deprecated_member_use_from_same_package
        (point) => PointExtensions.fromJson(
          json: Map<String, dynamic>.from(point),
          offset: offset,
        ),
      );
    }

    final stroke =
        Stroke(
            color: color,
            pressureEnabled: pressureEnabled,
            options: options,
            pageIndex: pageIndex,
            page: page,
            toolId: toolId,
          )
          .._readSelectionFlags(json)
          ..pattern = InkPattern.read(json['fwLine'])
          ..points.addAll(points);
    stroke._geometry = HoldGeometry.read(json['fwGeom'], stroke.points);
    stroke._invalidGeometry =
        json.containsKey('fwGeom') && stroke._geometry == null;
    return stroke;
  }
  Map<String, dynamic> toJson() {
    // these json keys should not be the same as the ones in [StrokeOptions.toJson]
    return {
      'shape': null,
      ...selectionFlags,
      if (pattern != .solid) 'fwLine': pattern.name,
      if (_geometry != null) 'fwGeom': _geometry!.toJson(),
      'p': points
          .where((point) => point.isFinite)
          .map((PointVector point) => point.toBsonBinary())
          .toList(),
      'i': pageIndex,
      'ty': toolId.id,
      'pe': pressureEnabled,
      'c': color.toARGB32(),
    }..addAll(options.toJson());
  }

  InkDynamics? _dynamics;
  LiveInkChunks? _chunks;
  InkDynamics? get dynamics => _dynamics;
  set dynamics(InkDynamics? value) {
    _dynamics = value;
    _chunks = null;
  }

  void paintLive(Canvas canvas, Paint paint) {
    if (pattern != .solid) return paintPattern(canvas, paint);
    if (_dynamics?.fountain == true &&
        _geometry == null &&
        paint.color.a == 1 &&
        points.length > 128 &&
        options.streamline == 0 &&
        !options.simulatePressure &&
        !options.end.taperEnabled) {
      (_chunks ??= LiveInkChunks()).draw(
        canvas,
        paint,
        points,
        options,
        smoothPathFromPolygon,
      );
    } else {
      canvas.drawPath(highQualityPath, paint);
    }
  }

  void addSample(Offset point, double? pressure, Duration? time) {
    final filter = dynamics;
    if (filter == null) {
      addPoint(point, pressure);
      return;
    }
    filter.add(points, options, point, pressureEnabled ? pressure : null, time);
    _trace?.append();
    _invalidateOutline();
  }

  void addPoint(Offset point, [double? pressure]) {
    if (!pressureEnabled) {
      pressure = null;
    } else if (pressure != null) {
      options.simulatePressure = false;
    }

    _geometry = null;
    points.add(PointVector(point.dx, point.dy, pressure));
    _trace?.append();
    _invalidateOutline();
  }

  void addPoints(List<Offset> points) {
    for (final point in points) {
      addPoint(point);
    }
  }

  void popFirstPoint() {
    _geometry = null;
    points.removeAt(0);
    markPolygonNeedsUpdating();
  }

  /// Points that are closer than this
  /// threshold multiplied by the stroke's size
  /// will be counted as duplicates.
  static const _optimisePointsThreshold = 0.1;

  /// Removes points that are too close together. See [_optimisePointsThreshold].
  ///
  /// This function is idempotent, so running it multiple times
  /// will not change the result.
  ///
  /// This function does not change [_polygonNeedsUpdating].
  void optimisePoints({double thresholdMultiplier = _optimisePointsThreshold}) {
    if (pattern != .solid || _geometry != null || points.length <= 3) return;

    final minDistance = options.size * thresholdMultiplier;

    // Remove points with null pressure because they were duplicates
    points.removeWhere((point) => point.pressure == null);

    for (int i = 1; i < points.length - 1; i++) {
      final point = points[i];
      final prev = points[i - 1];
      final next = points[i + 1];

      if (prev.distanceSquaredTo(point) < minDistance * minDistance &&
          point.distanceSquaredTo(next) < minDistance * minDistance) {
        points.removeAt(i);
        i--;
      }
    }
  }

  @protected
  List<Offset> getPolygon({required StrokeQuality quality}) {
    if (!pressureEnabled) {
      options.simulatePressure = false;
    }
    final rememberSimulatedPressure =
        pattern == .solid &&
        quality == .high &&
        options.simulatePressure &&
        options.isComplete;

    final polygon = getStroke(
      skipPoints(points, quality.N),
      options: quality.isLowQuality
          ? options.copyWith(
              simulatePressure: false,
              smoothing: 0,
              streamline: 0,
            )
          : options,
      rememberSimulatedPressure: rememberSimulatedPressure,
    );

    if (rememberSimulatedPressure) {
      // Ensure we don't simulate pressure again
      options.simulatePressure = false;
      // Remove points that are too close together
      optimisePoints();
    }

    return polygon;
  }

  /// Returns a [Path] that represents the stroke.
  ///
  /// If [smooth] is true, and the stroke is complete,
  /// the path will be a smooth curve between the points in [polygon].
  ///
  /// Otherwise, the path will use straight lines between each point
  /// in [polygon] for performance.
  @protected
  Path getPath(List<Offset> polygon, {bool smooth = true}) {
    if (smooth && options.isComplete) {
      return smoothPathFromPolygon(polygon);
    }

    return Path()..addPolygon(polygon, true);
  }

  /// Returns a list with every Nth point in [points].
  static List<PointVector> skipPoints(List<PointVector> points, int N) {
    // Nothing is being skipped, just return [points].
    if (N <= 1) return points;

    // If we have too few points, skip less points
    final divided = points.length / N;
    const minDivided = 8;
    if (divided < minDivided) {
      N = (N * divided / minDivided).floor();
      if (N <= 1) return points;
    }

    return [
      for (int i = 0; i < points.length - 1; i += N) points[i],
      points.last,
    ];
  }

  static Path smoothPathFromPolygon(List<Offset> polygon) {
    final path = Path();
    path.moveTo(polygon.first.dx, polygon.first.dy);
    for (int i = 1; i < polygon.length - 1; i++) {
      final p1 = polygon[i];
      final p2 = polygon[i + 1];
      final mid = (p1 + p2) / 2;
      path.quadraticBezierTo(p1.dx, p1.dy, mid.dx, mid.dy);
    }
    return path..close();
  }

  String toSvgPath() {
    String toSvgPoint(Offset point) {
      return '${point.dx} '
          '${page.size.height - point.dy}';
    }

    // Remove NaN points, and convert to SVG coordinates
    final svgPoints = highQualityPolygon
        .where((offset) => offset.isFinite)
        .map(toSvgPoint);

    return svgPoints.isNotEmpty ? 'M${svgPoints.join('L')}' : '';
  }

  double get maxY {
    return points.isEmpty ? 0 : points.map((point) => point.y).reduce(max);
  }

  RecognizedUnistroke? detectShape() {
    if (points.length < 3) return null;
    return recognizeUnistroke(points);
  }

  /// Uses the one_dollar_unistroke_recognizer package
  /// only to recognize straight lines.
  ///
  /// In addition, the line must be sufficiently long
  /// relative to [options.size].
  bool isStraightLine([int minLength = 5]) {
    final samples = dynamics?.raw ?? points;
    if (samples.length < 3) return false;

    final recognized = recognizeUnistroke(
      samples,
      overrideReferenceUnistrokes: default$1Unistrokes
          .where((unistroke) => unistroke.name == DefaultUnistrokeNames.line)
          .toList(),
    );
    if (recognized == null) return false;
    assert(recognized.name == DefaultUnistrokeNames.line);
    if (recognized.score < 0.7) return false;

    final sqrLength = points.first.distanceSquaredTo(points.last);
    final sqrMinLength = minLength * minLength * options.size * options.size;
    return sqrLength >= sqrMinLength;
  }

  /// Bound both perpendicular error and backtracking. A narrow loop or a
  /// retraced letter can stay close to the axis without being a line.
  static bool followsLine(List<Offset> points, double tolerance) {
    if (points.length < 2) return false;
    final start = points.first;
    final dx = points.last.dx - start.dx;
    final dy = points.last.dy - start.dy;
    final lengthSquared = dx * dx + dy * dy;
    if (lengthSquared == 0) return false;
    final limit = tolerance * lengthSquared;
    var furthest = 0.0;
    for (final point in points) {
      final x = point.dx - start.dx;
      final y = point.dy - start.dy;
      final projection = x * dx + y * dy;
      if ((x * dy - y * dx).abs() > limit || furthest - projection > limit) {
        return false;
      }
      furthest = max(furthest, projection);
    }
    return true;
  }

  static const _defaultSnapAngle = 5 * pi / 180;

  /// Replaces the points in this stroke with a straight line.
  ///
  /// If the resulting line is close to horizontal or vertical,
  /// it will be snapped to be exactly horizontal or vertical.
  void convertToLine({double snapAngle = _defaultSnapAngle}) {
    assert(points.length >= 2);

    _geometry = null;
    // Use the average pressure
    final pressure = points.map((point) => point.pressure ?? 0.5).average;
    var firstPoint = PointVector.fromOffset(
      offset: points.first,
      pressure: pressure,
    );
    var lastPoint = PointVector.fromOffset(
      offset: points.last,
      pressure: pressure,
    );

    // Snap to the horizontal or vertical axis
    (firstPoint, lastPoint) = snapLine(
      firstPoint,
      lastPoint,
      snapAngle: snapAngle,
    );

    points.clear();
    points.add(firstPoint);
    points.add(lastPoint);
    points.add(lastPoint);
    options.isComplete = true;
    options.start.taperEnabled = false;
    options.end.taperEnabled = false;
  }

  void moveLineEnd(Offset position, {required double snapAngle}) {
    final end = PointVector.fromOffset(
      offset: position,
      pressure: points.first.pressure,
    );
    final (_, snapped) = snapLine(points.first, end, snapAngle: snapAngle);
    points[1] = points[2] = snapped;
    if (_geometry?.kind == .line) {
      _geometry = HoldGeometry(.line, [Offset.zero, snapped - points.first]);
    }
    markPolygonNeedsUpdating();
  }

  /// Snaps a line to either horizontal or vertical
  /// if the angle is close enough.
  static (PointVector firstPoint, PointVector lastPoint) snapLine(
    PointVector firstPoint,
    PointVector lastPoint, {
    double snapAngle = _defaultSnapAngle,
  }) {
    final dx = (lastPoint.dx - firstPoint.dx).abs();
    final dy = (lastPoint.dy - firstPoint.dy).abs();
    final angle = atan2(dy, dx);

    if (angle < snapAngle) {
      // snap to horizontal
      return (
        firstPoint,
        PointVector(lastPoint.dx, firstPoint.dy, lastPoint.pressure),
      );
    } else if (angle > pi / 2 - snapAngle) {
      // snap to vertical
      return (
        firstPoint,
        PointVector(firstPoint.dx, lastPoint.dy, lastPoint.pressure),
      );
    } else {
      return (firstPoint, lastPoint);
    }
  }

  Stroke copy() =>
      Stroke(
          color: color,
          pressureEnabled: pressureEnabled,
          options: options.detached(),
          pageIndex: pageIndex,
          page: page,
          toolId: toolId,
        )
        ..pattern = pattern
        ..points.addAll(points)
        .._invalidGeometry = _invalidGeometry
        .._geometry = _geometry;
}

class StrokeQuality {
  @visibleForTesting
  const new(this.N);

  /// We use every Nth point for this quality level.
  final int N;

  static const low = StrokeQuality(4);
  static const high = StrokeQuality(1);

  bool get isLowQuality => N > 1;
}
