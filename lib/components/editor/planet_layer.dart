import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_canvas_painter.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/hold_shape_config.dart';
import 'package:saber/data/tools/planet_lasso.dart';
import 'package:saber/data/tools/select.dart';

enum _Phase { hold, release, selected, erase }

/// Only mounted over interactive pages. The underlying note and the export
/// renderer never see this layer.
class PlanetLayer extends StatefulWidget {
  const new({super.key, required this.page});
  final EditorPage page;
  @override
  State<PlanetLayer> createState() => PlanetLayerState();
}

class PlanetLayerState extends State<PlanetLayer>
    with SingleTickerProviderStateMixin {
  late final _clock =
      AnimationController(
        vsync: this,
        animationBehavior: AnimationBehavior.preserve,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed && _phase != _Phase.hold)
          clear();
      });
  PlanetLoop? _loop;
  late _Phase _phase;
  SelectResult? _contents;
  Stroke? _slash;
  var _fraction = 0.0;
  var _scale = 1.0;
  var _reduced = false;

  void clear() {
    _clock.stop();
    if (_loop != null)
      setState(() {
        _loop = null;
        _contents = null;
        _slash = null;
      });
  }

  void _play(_Phase phase, int ms) {
    _reduced = MediaQuery.disableAnimationsOf(context);
    setState(() => _phase = phase);
    _clock.duration = Duration(milliseconds: _reduced ? 140 : ms);
    _clock.forward(from: 0);
  }

  void hold(PlanetLoop loop, double scale) {
    _loop = loop;
    _scale = scale;
    _slash = null;
    _contents = null;
    _play(_Phase.hold, HoldConfig.selectionDelay.inMilliseconds);
  }

  void release() {
    if (_loop == null || _phase != _Phase.hold) return;
    _fraction = _clock.value;
    _play(_Phase.release, 150);
  }

  void complete(
    PlanetLoop loop,
    SelectResult contents,
    double scale, {
    Stroke? slash,
  }) {
    _loop = loop;
    _scale = scale;
    _slash = slash;
    _contents = contents;
    if (slash != null) {
      _play(_Phase.erase, 750);
    } else {
      _play(_Phase.selected, 650);
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loop = _loop;
    if (loop == null) return const SizedBox.shrink();
    final contents = _contents;
    final dark =
        Theme.brightnessOf(context) == Brightness.dark &&
        stows.editorAutoInvert.value;
    final center = loop.path.getBounds().center;
    final erase = _phase == _Phase.erase;
    final metric = loop.path.computeMetrics().first;
    return IgnorePointer(
      child: RepaintBoundary(
        child: AnimatedBuilder(
          animation: _clock,
          child: contents == null ? null : _snapshot(context, contents, dark),
          builder: (context, child) {
            final t = _clock.value;
            final collapse = _reduced
                ? 0.0
                : pow(((t - .18) / .56).clamp(0.0, 1.0), 2).toDouble();
            final alpha = _reduced
                ? 1 - t
                : erase
                ? 1 - collapse
                : sin(pi * t).clamp(0.0, 1.0) * .64;
            return Stack(
              fit: StackFit.expand,
              children: [
                if (child != null && alpha > 0)
                  Opacity(
                    opacity: alpha,
                    child: Transform(
                      origin: center,
                      transform: Matrix4.identity()
                        ..rotateZ(2.4 * collapse)
                        ..scaleByDouble(1 - collapse, 1 - collapse, 1, 1),
                      child: child,
                    ),
                  ),
                CustomPaint(
                  painter: _OrbitPainter(
                    loop.path,
                    metric,
                    _phase,
                    t,
                    _fraction,
                    _scale,
                    _slash,
                    dark,
                    _reduced,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // Capture the selected display list once. Transform its boundary as a
  // single unit, even when the selection contains hundreds of strokes.
  Widget _snapshot(BuildContext context, SelectResult selection, bool invert) {
    final page = widget.page;
    final snapshot = RepaintBoundary(
      child: CustomPaint(
        isComplex: true,
        foregroundPainter: CanvasPainter(
          strokes: selection.strokes,
          laserStrokes: const [],
          currentStroke: null,
          currentSelection: null,
          primaryColor: Colors.deepPurple,
          page: page,
          pageIndex: selection.pageIndex,
          totalPages: 1,
          showPageIndicator: false,
          currentScale: _scale,
          invert: invert,
          defaultTextStyle: const TextStyle(),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            for (final image in selection.images)
              Positioned.fromRect(
                rect: image.dstRect,
                child: ClipRect(
                  child: SizedOverflowBox(
                    size: image.srcRect.size,
                    child: Transform.translate(
                      offset: -image.srcRect.topLeft,
                      child: image.buildImageWidget(
                        context: context,
                        overrideBoxFit: null,
                        isBackground: false,
                        invert: invert && image.invertible,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
    if (_phase == _Phase.erase) return snapshot;
    return ImageFiltered(
      imageFilter: ui.ImageFilter.blur(sigmaX: 3 / _scale, sigmaY: 3 / _scale),
      child: ColorFiltered(
        colorFilter: const ColorFilter.mode(Color(0xff9867ff), BlendMode.srcIn),
        child: snapshot,
      ),
    );
  }
}

class _OrbitPainter extends CustomPainter {
  new(
    this.loop,
    this.metric,
    this.phase,
    this.t,
    this.fraction,
    this.scale,
    this.slash,
    this.dark,
    this.reduced,
  );
  final Path loop;
  final ui.PathMetric metric;
  final _Phase phase;
  final double t, fraction, scale;
  final Stroke? slash;
  final bool dark, reduced;
  static const _violet = Color(0xffa78bff);
  @override
  void paint(Canvas canvas, Size size) {
    final box = loop.getBounds();
    final center = box.center;
    final color = dark ? const Color(0xffc9b8ff) : const Color(0xff7349ce);
    void trace(Path path, double width, double opacity) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color.withValues(alpha: opacity)
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke
          ..strokeWidth = width / scale,
      );
    }

    if (reduced) {
      trace(loop, 2, phase == _Phase.hold ? t : 1 - t);
      return;
    }
    if (phase == _Phase.hold || phase == _Phase.release) {
      final h = phase == _Phase.hold ? t : fraction;
      final alpha = phase == _Phase.hold ? min(1.0, h * 6) : 1 - t;
      final d = metric.length * Curves.easeInOutCubic.transform(h);
      trace(metric.extractPath(0, d), 4, alpha);
      _planet(
        canvas,
        metric.getTangentForOffset(d)!.position,
        (13 + 4 * min(1.0, h * 3)) / scale,
        h,
        alpha,
      );
      return;
    }
    final fade = sin(pi * t).clamp(0.0, 1.0);
    for (var i = 0; i < 26; i++) {
      final a = i * 2.4;
      final r = .13 + .36 * ((i * 17) % 27) / 27;
      final p =
          center + Offset(box.width * r * cos(a), box.height * r * sin(a));
      final b = (1.4 + i % 4) * fade / scale;
      final paint = Paint()
        ..color = color.withValues(alpha: fade)
        ..strokeWidth = 1.4 / scale;
      canvas.drawLine(p - Offset(b, 0), p + Offset(b, 0), paint);
      canvas.drawLine(p - Offset(0, b), p + Offset(0, b), paint);
    }
    if (phase == _Phase.selected) {
      trace(loop, 4 * (1 - t) + 1.5, 1 - t);
      _planet(
        canvas,
        metric.getTangentForOffset(metric.length * t * .07)!.position,
        17 / scale,
        t,
        min(1.0, (1 - t) * 4),
      );
      return;
    }
    final arrive = Curves.easeOutCubic.transform(min(1.0, t * 4));
    final pull = Curves.easeInCubic.transform(
      ((t - .22) / .52).clamp(0.0, 1.0),
    );
    final bye = Curves.easeOutCubic.transform(
      ((t - .72) / .28).clamp(0.0, 1.0),
    );
    final tip = Offset.lerp(slash!.lastPosition, center, arrive)!;
    if (arrive < 1) {
      trace(
        Path()..addPolygon([
          Offset.lerp(slash!.firstPosition, center, arrive)!,
          tip,
        ], false),
        4,
        1 - arrive,
      );
    }
    if (pull < 1) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(.9 * pull);
      canvas.scale(1 - pull);
      canvas.translate(-center.dx, -center.dy);
      trace(loop, 3, 1 - pull);
      canvas.restore();
    }
    _planet(
      canvas,
      tip,
      (16 + 22 * sin(t * pi)) * (1 - bye) / scale,
      t * 4,
      1 - bye,
    );
    if (bye > 0)
      trace(
        Path()..addOval(
          Rect.fromCircle(center: center, radius: (20 + 110 * bye) / scale),
        ),
        2,
        1 - bye,
      );
  }

  void _planet(Canvas c, Offset p, double r, double spin, double alpha) {
    if (r <= 0 || alpha <= 0) return;
    c.save();
    c.translate(p.dx, p.dy);
    c.rotate(-.42);
    Color tint(Color v) => v.withValues(alpha: alpha);
    c.drawCircle(
      Offset.zero,
      2.3 * r,
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, 2.3 * r, [
          _violet.withValues(alpha: .62 * alpha),
          _violet.withValues(alpha: 0),
        ]),
    );
    void ring(double a) => c.drawArc(
      Rect.fromCenter(center: Offset.zero, width: 3.24 * r, height: .97 * r),
      a,
      pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .14 * r
        ..color = tint(const Color(0xffe2d6ff)),
    );
    ring(pi);
    final disk = Path()
      ..addOval(Rect.fromCircle(center: Offset.zero, radius: r));
    c.drawPath(
      disk,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset(-.4 * r, -.45 * r),
          1.35 * r,
          [
            tint(const Color(0xffefe6ff)),
            tint(const Color(0xffa583ff)),
            tint(const Color(0xff4a2aa8)),
          ],
          [0, .4, 1],
        ),
    );
    c.save();
    c.clipPath(disk);
    for (var k = -1; k <= 1; k++) {
      final band = Path()
        ..addPolygon([
          for (var i = -12; i <= 12; i++)
            Offset(
              i * r / 10,
              r * (k * .42 + sin(i * .4 + spin * 2 + k) * .07),
            ),
        ], false);
      c.drawPath(
        band,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .12 * r
          ..color = (k == 0 ? const Color(0xff4624a0) : Colors.white)
              .withValues(alpha: .26 * alpha),
      );
    }
    c.restore();
    ring(0);
    c.restore();
  }

  @override
  bool shouldRepaint(_OrbitPainter oldDelegate) => true;
}
