import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:one_dollar_unistroke_recognizer/one_dollar_unistroke_recognizer.dart';
import 'package:path_drawing/path_drawing.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_rectangle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/extensions/color_extensions.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/laser_pointer.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/data/tools/shape_pen.dart';

class CanvasPainter extends CustomPainter {
  new({
    super.repaint,
    this.invert = false,
    required this.strokes,
    required this.laserStrokes,
    required this.currentStroke,
    required this.currentSelection,
    required this.primaryColor,
    required this.page,
    required this.showPageIndicator,
    required this.pageIndex,
    required this.totalPages,
    required this.currentScale,
    required this.defaultTextStyle,
  }) : strokeCount = strokes.length;

  // The page mutates the list in place, so retain the previous count.
  final int strokeCount;
  final bool invert;
  final List<Stroke> strokes;
  final List<LaserStroke> laserStrokes;
  final Stroke? currentStroke;
  final SelectResult? currentSelection;
  final Color primaryColor;
  final EditorPage page;
  final bool showPageIndicator;
  final int pageIndex;
  final int totalPages;
  final double currentScale;
  final TextStyle defaultTextStyle;

  @override
  void paint(Canvas canvas, Size size) {
    _paintInk(canvas, size, strokes);
    // Keep idle pages and exports on the original, single paint pass.
    if (currentStroke == null && currentSelection == null)
      paintOverlay(canvas, size);
  }

  void _paintInk(Canvas canvas, Size size, List<Stroke> strokes) {
    final canvasRect = Offset.zero & size;

    if (strokes.any((s) => s.layer != null)) {
      // Keep adjacent highlighters in a shared blend layer after reordering.
      var start = 0;
      while (start < strokes.length) {
        final marker = strokes[start].toolId == .highlighter;
        var end = start + 1;
        while (end < strokes.length &&
            (strokes[end].toolId == .highlighter) == marker) {
          end++;
        }
        final run = strokes.getRange(start, end);
        if (marker) {
          _drawHighlighterStrokes(canvas, canvasRect, run);
        } else {
          _drawNonHighlighterStrokes(canvas, run);
        }
        start = end;
      }
    } else {
      _drawHighlighterStrokes(canvas, canvasRect, strokes);
      _drawNonHighlighterStrokes(canvas, strokes);
    }
  }

  void paintOverlay(Canvas canvas, Size size) {
    for (final stroke in laserStrokes) _drawLaserStroke(canvas, stroke);
    _drawCurrentStroke(canvas);
    _drawDetectedShape(canvas);
    _drawSelection(canvas);
    _drawPageIndicator(canvas, size);
  }

  @override
  bool shouldRepaint(CanvasPainter oldDelegate) {
    return (currentStroke == null) != (oldDelegate.currentStroke == null) ||
        laserStrokes.isNotEmpty ||
        oldDelegate.laserStrokes.isNotEmpty ||
        invert != oldDelegate.invert ||
        strokeCount != oldDelegate.strokeCount ||
        strokes != oldDelegate.strokes ||
        currentSelection != oldDelegate.currentSelection ||
        primaryColor != oldDelegate.primaryColor ||
        page != oldDelegate.page ||
        showPageIndicator != oldDelegate.showPageIndicator ||
        pageIndex != oldDelegate.pageIndex ||
        totalPages != oldDelegate.totalPages ||
        currentScale != oldDelegate.currentScale;
  }

  void _drawHighlighterStrokes(
    Canvas canvas,
    Rect canvasRect,
    Iterable<Stroke> strokes,
  ) {
    final layerPaint = Paint()
      ..blendMode = invert ? BlendMode.lighten : BlendMode.darken
      ..color = Colors.white.withAlpha(Highlighter.alpha);
    bool needToRestoreCanvasLayer = false;

    Color? lastColor;
    for (final stroke in strokes) {
      if (stroke.toolId != .highlighter) continue;

      final color = stroke.color.withValues(alpha: 1).withInversion(invert);

      if (color != lastColor) {
        // new layer for each color
        if (needToRestoreCanvasLayer) canvas.restore();
        canvas.saveLayer(canvasRect, layerPaint);

        needToRestoreCanvasLayer = true;
        lastColor = color;
      }

      canvas.drawPath(_selectPath(stroke), Paint()..color = color);
    }

    if (needToRestoreCanvasLayer) canvas.restore();
  }

  void _drawNonHighlighterStrokes(Canvas canvas, Iterable<Stroke> strokes) {
    late final paint = Paint();

    for (final stroke in strokes) {
      if (stroke.toolId == .highlighter) continue;

      final color = stroke.color.withInversion(invert);
      paint.color = color;
      paint.shader = null;
      paint.maskFilter = null;
      if (stroke.toolId == .pencil) {
        if (shouldUsePencilShader(stroke.options.size)) {
          paint.color = Colors.white;
          paint.shader = page.pencilShader
            ..setFloat(0, color.r)
            ..setFloat(1, color.g)
            ..setFloat(2, color.b);
          paint.maskFilter = _getPencilMaskFilter(stroke.options.size);
        } else {
          // Fast imitation of pencil when zoomed out
          final background = invert ? Colors.black : Colors.white;
          paint.color = Color.lerp(background, color, 0.6)!;
        }
      }

      late final shapePaint = Paint()
        ..color = paint.color
        ..style = .stroke
        ..strokeWidth = stroke.options.size;

      if (stroke.pattern != .solid) {
        stroke.paintPattern(canvas, paint);
      } else if (stroke is CircleStroke && stroke.geometry == null) {
        canvas.drawCircle(stroke.center, stroke.radius, shapePaint);
      } else if (stroke is RectangleStroke) {
        final strokeSize = stroke.options.size;
        canvas.drawRRect(
          RRect.fromRectAndRadius(stroke.rect, Radius.circular(strokeSize / 4)),
          shapePaint,
        );
      } else {
        canvas.drawPath(_selectPath(stroke), paint);
      }
    }
  }

  void _drawCurrentStroke(Canvas canvas) {
    if (currentStroke == null) return;

    if (currentStroke! is LaserStroke) {
      return _drawLaserStroke(canvas, currentStroke as LaserStroke);
    }

    final color = currentStroke!.color.withInversion(invert);
    final paint = Paint();

    paint.color = color;
    paint.shader = null;
    paint.maskFilter = null;
    if (currentStroke!.toolId == .pencil) {
      paint.color = Colors.white;
      paint.shader = page.pencilShader
        ..setFloat(0, color.r)
        ..setFloat(1, color.g)
        ..setFloat(2, color.b);
      paint.maskFilter = _getPencilMaskFilter(currentStroke!.options.size);
    }

    // Current stroke always uses high quality
    currentStroke!.paintLive(canvas, paint);
  }

  void _drawLaserStroke(Canvas canvas, LaserStroke stroke) {
    canvas.drawPath(
      _selectPath(stroke),
      Paint()
        ..color = stroke.color.withInversion(invert)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.solid,
          stroke.options.size * 0.4,
        ),
    );
    canvas.drawPath(stroke.innerPath, Paint()..color = const Color(0xDDffffff));
  }

  void _drawDetectedShape(Canvas canvas) {
    final shape = ShapePen.detectedShape;
    if (shape == null) return;

    final color = currentStroke?.color.withInversion(invert) ?? Colors.black;
    final shapePaint = Paint()
      ..color = Color.lerp(color, primaryColor, 0.5)!.withValues(alpha: 0.7)
      ..style = .stroke
      ..strokeWidth = currentStroke?.options.size ?? 3;

    switch (shape.name) {
      case null:
        break;
      case DefaultUnistrokeNames.line:
        var (firstPoint, lastPoint) = shape.convertToLine();
        (firstPoint, lastPoint) = Stroke.snapLine(
          firstPoint is PointVector
              ? firstPoint
              : PointVector.fromOffset(offset: firstPoint),
          lastPoint is PointVector
              ? lastPoint
              : PointVector.fromOffset(offset: lastPoint),
        );
        canvas.drawLine(firstPoint, lastPoint, shapePaint);
      case DefaultUnistrokeNames.rectangle:
        final rect = shape.convertToRect();
        canvas.drawRect(rect, shapePaint);
      case DefaultUnistrokeNames.circle:
        final (center, radius) = shape.convertToCircle();
        canvas.drawCircle(center, radius, shapePaint);
      case DefaultUnistrokeNames.triangle:
      case DefaultUnistrokeNames.star:
        final polygon = shape.convertToCanonicalPolygon();
        canvas.drawPath(Path()..addPolygon(polygon, true), shapePaint);
    }
  }

  void _drawSelection(Canvas canvas) {
    if (currentSelection == null) return;

    if (currentSelection!.orbit) {
      canvas.drawPath(
        currentSelection!.path,
        Paint()
          ..color = invert ? const Color(0xffc9b8ff) : const Color(0xff7144cf)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5 / currentScale,
      );
      return;
    }
    // draw translucent fill
    canvas.drawPath(
      currentSelection!.path,
      Paint()..color = primaryColor.withValues(alpha: 0.1),
    );

    // draw dashed stroke
    canvas.drawPath(
      dashPath(
        // Close a paint-only copy. The next sample must still extend the
        // original freehand contour from its last point.
        Path.from(currentSelection!.path)..close(),
        dashArray: CircularIntervalList([10, 10]),
      ),
      Paint()
        ..color = primaryColor
        ..strokeWidth = 3
        ..style = .stroke,
    );
  }

  static const double _pageIndicatorFontSize = 20;
  static const double _pageIndicatorPadding = 5;
  void _drawPageIndicator(Canvas canvas, Size pageSize) {
    if (!showPageIndicator) return;

    final style = ui.ParagraphStyle(
      textAlign: .end,
      textDirection: .ltr,
      maxLines: 1,
    );

    final builder = ui.ParagraphBuilder(style)
      ..pushStyle(
        ui.TextStyle(
          color: Colors.black.withInversion(invert).withValues(alpha: 0.5),
          fontSize: _pageIndicatorFontSize,
          fontFamily: defaultTextStyle.fontFamily,
          fontFamilyFallback: defaultTextStyle.fontFamilyFallback,
        ),
      )
      ..addText('${pageIndex + 1} / $totalPages');

    final paragraph = builder.build();
    paragraph.layout(
      ui.ParagraphConstraints(
        width: pageSize.width - 2 * _pageIndicatorPadding,
      ),
    );

    canvas.drawParagraph(
      paragraph,
      Offset(
        _pageIndicatorPadding,
        pageSize.height - _pageIndicatorPadding - _pageIndicatorFontSize * 1.2,
      ),
    );
  }

  static MaskFilter _getPencilMaskFilter(double size) =>
      MaskFilter.blur(BlurStyle.normal, min(size * 0.2, 3));
  bool shouldUsePencilShader(double strokeSize) =>
      currentScale >= _zoomThreshold && (strokeSize * currentScale) >= 3;

  static const _zoomThreshold = 0.9;
  Path _selectPath(Stroke stroke) => switch (currentScale) {
    < _zoomThreshold => stroke.lowQualityPath,
    _ => stroke.highQualityPath,
  };
}

/// Only this boundary is dirtied by a pen sample. Non-ink changes (selection,
/// laser, undo) still repaint both layers from the page notifier.
class LiveInkPainter extends CustomPainter {
  new(this.base) : super(repaint: Listenable.merge([base, base.page.liveInk]));
  final CanvasPainter base;

  @override
  void paint(Canvas canvas, Size size) => base.paintOverlay(canvas, size);

  @override
  bool shouldRepaint(LiveInkPainter oldDelegate) => true;
}

/// Retain static runs on both sides of a selection, preserving page order.
class _SelectionRun extends CustomPainter {
  new(this.base, this.strokes, bool moving)
    : super(
        repaint: moving ? Listenable.merge([base, base.page.liveInk]) : base,
      );
  final CanvasPainter base;
  final List<Stroke> strokes;

  @override
  void paint(Canvas canvas, Size size) => base._paintInk(canvas, size, strokes);

  @override
  bool shouldRepaint(_SelectionRun oldDelegate) => true;
}

class InkLayers extends StatelessWidget {
  const new({
    super.key,
    required this.painter,
    this.selected = const [],
    required this.background,
    required this.child,
  });
  final CanvasPainter painter;
  final List<Stroke> selected;

  Iterable<Widget> _runs() sync* {
    final active = selected.toSet();
    final ink = painter.strokes;
    // Without explicit layers the page paints all highlighters first.
    final ordered = ink.any((s) => s.layer != null)
        ? ink
        : [
            ...ink.where((s) => s.toolId == .highlighter),
            ...ink.where((s) => s.toolId != .highlighter),
          ];
    var start = 0;
    while (start < ordered.length) {
      final moving = active.contains(ordered[start]);
      var end = start + 1;
      while (end < ordered.length && active.contains(ordered[end]) == moving) {
        end++;
      }
      yield Positioned.fill(
        child: IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              painter: _SelectionRun(
                painter,
                ordered.sublist(start, end),
                moving,
              ),
              isComplex: !moving,
              willChange: moving,
            ),
          ),
        ),
      );
      start = end;
    }
  }

  final CustomPainter? background;
  final Widget child;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: Stack(
      alignment: Alignment.topLeft,
      clipBehavior: Clip.none,
      children: [
        RepaintBoundary(
          child: CustomPaint(
            painter: background,
            foregroundPainter: selected.isEmpty ? painter : null,
            isComplex: true,
            child: child,
          ),
        ),
        if (selected.isNotEmpty) ..._runs(),
        if (painter.currentStroke != null ||
            painter.currentSelection != null ||
            selected.isNotEmpty)
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: LiveInkPainter(painter),
                  willChange: true,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
