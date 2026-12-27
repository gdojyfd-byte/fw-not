import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pen_cursor.dart';

/// This layer is a sibling of the canvas. It is neither part of the page's
/// repaint boundary nor a participant in gesture recognition.
class PenCursorRegion extends StatefulWidget {
  const new({
    super.key,
    required this.pen,
    required this.scaleAt,
    required this.child,
  });
  final Pen? pen;
  final double? Function(Offset global) scaleAt;
  final Widget child;

  @override
  State<PenCursorRegion> createState() => _PenCursorRegionState();
}

class _PenCursorRegionState extends State<PenCursorRegion> {
  final _tip = ValueNotifier<({Offset centre, double scale})?>(null);
  int? _stylus;

  void _track(PointerEvent event) {
    if (_stylus != null && _stylus != event.pointer) return;
    if (event.kind != PointerDeviceKind.stylus &&
        event.kind != PointerDeviceKind.mouse) {
      _tip.value = null;
      return;
    }
    if (event is PointerDownEvent && event.kind == PointerDeviceKind.stylus)
      _stylus = event.pointer;
    if (event is PointerUpEvent) _stylus = null;
    final scale = widget.pen == null ? null : widget.scaleAt(event.position);
    _tip.value = scale == null
        ? null
        : (centre: event.localPosition, scale: scale);
  }

  @override
  void didUpdateWidget(PenCursorRegion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pen == null) _tip.value = null;
  }

  @override
  Widget build(BuildContext context) {
    final pen = widget.pen;
    final pref = pen == null ? null : stows.penCursors[pen.toolId];
    return Listener(
      onPointerHover: _track,
      onPointerDown: _track,
      onPointerMove: _track,
      onPointerUp: _track,
      onPointerCancel: (e) {
        if (_stylus != null && _stylus != e.pointer) return;
        _stylus = null;
        _tip.value = null;
      },
      child: ListenableBuilder(
        listenable: Listenable.merge([_tip, pref]),
        child: widget.child,
        builder: (context, child) {
          final tip = _tip.value;
          final config = pref?.value;
          final visible =
              tip != null && config != null && config.enabled && pen != null;
          return MouseRegion(
            cursor: visible ? SystemMouseCursors.none : MouseCursor.defer,
            onExit: (_) => _tip.value = null,
            child: Stack(
              fit: StackFit.expand,
              children: [
                child!,
                if (visible)
                  IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const ValueKey('pen-tip'),
                        painter: TipPainter(
                          config,
                          pen.color,
                          config.diameter(pen.options.size, tip.scale),
                          tip.centre,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  void dispose() {
    _tip.dispose();
    super.dispose();
  }
}

class TipPainter extends CustomPainter {
  const new(this.cursor, this.ink, this.diameter, [this.centre]);
  final PenCursor cursor;
  final Color ink;
  final double diameter;
  final Offset? centre;

  @override
  void paint(Canvas canvas, Size size) {
    final position = centre ?? size.center(Offset.zero);
    final fill = cursor.useInk ? ink : Colors.black;
    canvas.drawCircle(
      position,
      diameter / 2,
      Paint()..color = fill.withValues(alpha: cursor.opacity),
    );
    canvas.drawCircle(
      position,
      diameter / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = .85
        ..color = Colors.white.withValues(alpha: .9 * cursor.opacity),
    );
  }

  @override
  bool shouldRepaint(TipPainter oldDelegate) =>
      oldDelegate.centre != centre ||
      oldDelegate.diameter != diameter ||
      oldDelegate.cursor != cursor ||
      oldDelegate.ink != ink;
}
