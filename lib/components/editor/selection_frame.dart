import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/selection_layout.dart';
import 'package:saber/components/toolbar/dock_layout.dart';
import 'package:saber/components/toolbar/floating_dock.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/data/tools/selection_transform.dart';

class SelectionFrame extends StatefulWidget {
  const new({
    super.key,
    required this.result,
    required this.page,
    required this.commit,
    required this.press,
    required this.release,
    required this.cancel,
    required this.ratio,
    required this.viewport,
    required this.menu,
  });
  final SelectResult result;
  final EditorPage page;
  final ValueChanged<SelectionSnapshot> commit;
  final ValueChanged<PointerDownEvent> press;
  final ValueChanged<PointerEvent> release;
  final VoidCallback cancel;
  final bool ratio;
  final Listenable viewport;
  final Widget menu;
  @override
  State<SelectionFrame> createState() => _SelectionFrameState();
}

class _SelectionFrameState extends State<SelectionFrame> {
  Timer? _settle;
  @override
  void initState() {
    super.initState();
    widget.viewport.addListener(_pan);
  }

  void _pan() {
    _settle?.cancel();
    _settle = Timer(const Duration(milliseconds: 80), () {
      setState(() => _settle = null);
    });
  }

  @override
  void dispose() {
    widget.viewport.removeListener(_pan);
    _settle?.cancel();
    super.dispose();
  }

  PointerDownEvent? down;
  late Rect initial;
  late Offset start;
  late SelectionSnapshot before;
  late Path oldPath;
  late Alignment? handle;
  var changed = false;
  double rotation = 0;
  RenderBox get box => widget.page.renderBox!;
  static const rotate = Alignment(0, -2);
  void begin(PointerDownEvent event, Alignment? h, Rect frame) {
    if (down != null || widget.result.locked) return;
    down = event;
    handle = h;
    widget.press(event);
    initial = frame;
    start = box.globalToLocal(event.position);
    before = SelectionSnapshot(widget.result);
    oldPath = widget.result.path;
  }

  void move(PointerMoveEvent event) {
    if (event.pointer != down?.pointer) return;
    if (!changed && (event.position - down!.position).distance < 3) return;
    if (!changed) widget.cancel();
    changed = true;
    final p = box.globalToLocal(event.position), delta = p - start;
    final h = handle;
    final SelectionTransform transform;
    if (h == null) {
      transform = SelectionTransform(initial.center, translation: delta);
    } else if (h == rotate) {
      rotation = SelectionTransform.snap(
        (p - initial.center).direction - (start - initial.center).direction,
      );
      transform = SelectionTransform(initial.center, angle: rotation);
    } else {
      var x = max(.05, 1 + h.x * delta.dx / initial.width),
          y = max(.05, 1 + h.y * delta.dy / initial.height);
      if (widget.ratio) {
        x = y = (x - 1).abs() > (y - 1).abs() ? x : y;
      }
      transform = SelectionTransform((-h).withinRect(initial), dx: x, dy: y);
    }
    before.apply(transform);
    widget.result.path = Path()..addRect(widget.result.bounds.inflate(4));
    widget.page.redrawStrokes();
    setState(() {});
  }

  void finish(PointerEvent event) {
    if (event.pointer != down?.pointer) return;

    down = null;
    if (changed) {
      if (event is PointerCancelEvent) {
        before.restore();
        widget.result.path = oldPath;
        widget.page.redrawStrokes();
      } else {
        widget.commit(before);
      }
    } else {
      widget.release(event);
    }
    setState(() {
      changed = false;
      rotation = 0;
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      if (widget.result.isEmpty || widget.page.renderBox?.attached != true)
        return const SizedBox.shrink();
      final overlay = context.findRenderObject()! as RenderBox;
      Offset local(Offset p) => overlay.globalToLocal(box.localToGlobal(p));
      final ink = widget.result.bounds;
      final r = Rect.fromPoints(
        local(ink.topLeft),
        local(ink.bottomRight),
      ).inflate(14);
      final frame = Rect.fromCenter(
        center: r.center,
        width: max(100, r.width),
        height: max(100, r.height),
      );
      final pageRect = Rect.fromPoints(
        box.globalToLocal(overlay.localToGlobal(frame.topLeft)),
        box.globalToLocal(overlay.localToGlobal(frame.bottomRight)),
      );
      final hidden = changed || _settle != null;
      final layout = SelectionLayout(
        limits.biggest,
        frame,
        DockLayout.of(context),
        widget.result.canRotate
            ? Rect.fromCenter(
                center: frame.topCenter - const Offset(0, 46),
                width: 44,
                height: 44,
              )
            : null,
      );
      const color = FloatingDock.purple;
      Widget target(Alignment? h, Widget child) => Listener(
        key: ValueKey('selection-$h'),
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => begin(e, h, pageRect),
        onPointerMove: move,
        onPointerUp: finish,
        onPointerCancel: finish,
        child: child,
      );
      return Stack(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            builder: (context, value, child) =>
                Opacity(opacity: value, child: child),
            child: Stack(
              children: [
                Positioned.fromRect(
                  rect: frame,
                  child: target(
                    null,
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          width: 1.6,
                          color: FloatingDock.lavender,
                        ),
                        color: const Color(0x147c5cff),
                        boxShadow: const [
                          BoxShadow(color: Color(0x227c5cff), blurRadius: 16),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!widget.result.locked)
                  for (final h in [
                    Alignment.topLeft,
                    Alignment.topCenter,
                    Alignment.topRight,
                    Alignment.centerLeft,
                    Alignment.centerRight,
                    Alignment.bottomLeft,
                    Alignment.bottomCenter,
                    Alignment.bottomRight,
                    if (widget.result.canRotate) rotate,
                  ])
                    Positioned.fromRect(
                      rect: Rect.fromCenter(
                        center: h == rotate
                            ? frame.topCenter - const Offset(0, 46)
                            : h.withinRect(frame),
                        width: 44,
                        height: 44,
                      ),
                      child: target(
                        h,
                        Center(
                          child: Container(
                            width: h == rotate ? 30 : 14,
                            height: h == rotate ? 30 : 14,
                            decoration: BoxDecoration(
                              color: h == rotate ? color : Colors.white,
                              shape: BoxShape.circle,
                              border: Border.all(width: 3, color: color),
                            ),
                            child: h == rotate
                                ? const Center(
                                    child: Text(
                                      '↻',
                                      style: TextStyle(
                                        color: Colors.white,
                                        fontSize: 19,
                                        height: 1,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                if (changed && handle == rotate)
                  Positioned(
                    left: frame.center.dx + 26,
                    top: frame.top - 60,
                    child: Material(
                      color: FloatingDock.surface,
                      child: Text(
                        '${(rotation * 180 / pi).round()}°',
                        style: const TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              ignoring: hidden,
              child: AnimatedOpacity(
                opacity: hidden ? 0 : 1,
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : Duration(milliseconds: hidden ? 100 : 150),
                child: SelectionMenuLayout(layout: layout, child: widget.menu),
              ),
            ),
          ),
        ],
      );
    },
  );
}
