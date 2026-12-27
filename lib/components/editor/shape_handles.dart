import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/toolbar/color_bar.dart';
import 'package:saber/components/toolbar/dock_layout.dart';
import 'package:saber/data/tools/hold_shape_config.dart';
import 'package:saber/data/tools/shape_edit.dart';
import 'package:saber/i18n/strings.g.dart';

/// Lives outside the transformed page so hit targets and the menu stay in
/// logical screen pixels. Only the handle centres follow the page transform.
class ShapeHandles extends StatefulWidget {
  const new({
    super.key,
    required this.stroke,
    required this.pageBox,
    required this.onDismiss,
    required this.onCommit,
    required this.onColor,
    required this.onCopy,
    required this.onDelete,
    required this.redraw,
  });
  final Stroke stroke;
  final RenderBox pageBox;
  final VoidCallback onDismiss, onDelete, redraw;
  final ValueChanged<Stroke> onCommit;
  final ValueChanged<Color> onColor;
  final ValueChanged<bool> onCopy;

  @override
  State<ShapeHandles> createState() => _ShapeHandlesState();
}

class _ShapeHandlesState extends State<ShapeHandles> {
  int? pointer;
  late int index;
  late Offset start;
  late Offset screenStart;
  Stroke? before;
  var changed = false;

  void down(PointerDownEvent event, List<Offset> centres) {
    if (pointer != null) return;
    var distance = HoldConfig.handleRadius;
    int? nearest;
    for (var i = 0; i < centres.length; i++) {
      final d = (event.position - centres[i]).distance;
      if (d <= distance) {
        nearest = i;
        distance = d;
      }
    }
    if (nearest == null) {
      widget.onDismiss();
      return;
    }
    index = nearest;
    pointer = event.pointer;
    screenStart = event.position;
    start = widget.pageBox.globalToLocal(event.position);
    before = widget.stroke.copy();
  }

  void move(PointerMoveEvent event) {
    if (event.pointer != pointer) return;
    final original = before!.editableGeometry!;
    final delta = widget.pageBox.globalToLocal(event.position) - start;
    if (!changed &&
        (event.position - screenStart).distance <= HoldConfig.jitter)
      return;
    final next = original.moved(index, original.handles[index] + delta);
    changed = (next.handles[index] - original.handles[index]).distance > 1e-9;
    if (changed) {
      widget.stroke.setGeometry(next);
    } else {
      widget.stroke.restoreShape(before!);
    }
    widget.redraw();
    setState(() {});
  }

  void finish(PointerEvent event) {
    if (event.pointer != pointer) return;
    if (changed) {
      if (event is PointerCancelEvent) {
        widget.stroke.restoreShape(before!);
        widget.redraw();
      } else {
        widget.onCommit(before!);
      }
    }
    pointer = null;
    before = null;
    changed = false;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final box = context.findRenderObject() as RenderBox;
      final geometry = widget.stroke.editableGeometry!;
      final screen = geometry.handles
          .map(widget.pageBox.localToGlobal)
          .toList();
      final centres = screen.map(box.globalToLocal).toList();
      final ink = widget.stroke.highQualityPath.getBounds();
      final bounds = Rect.fromPoints(
        box.globalToLocal(widget.pageBox.localToGlobal(ink.topLeft)),
        box.globalToLocal(widget.pageBox.localToGlobal(ink.bottomRight)),
      );
      const width = 176.0;
      const height = 44.0;
      final bottom = bounds.bottom + HoldConfig.handleRadius;
      final y = bottom + height <= limits.maxHeight
          ? bottom
          : bounds.top - height - HoldConfig.handleRadius;
      final menu = DockLayout.avoid(
        DockLayout.of(context),
        limits.biggest,
        const Size(width, height),
        Offset(bounds.center.dx - width / 2, y),
      );
      final labels = MaterialLocalizations.of(context);
      return Stack(
        fit: StackFit.expand,
        children: [
          Listener(
            behavior: HitTestBehavior.opaque,
            onPointerDown: (e) => down(e, screen),
            onPointerMove: move,
            onPointerUp: finish,
            onPointerCancel: finish,
            child: Stack(
              children: [
                for (var i = 0; i < centres.length; i++)
                  Positioned(
                    left: centres[i].dx - 6,
                    top: centres[i].dy - 6,
                    child: Container(
                      key: ValueKey('shape-handle-$i'),
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.blue,
                        border: Border.all(color: Colors.white, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          if (!changed)
            Positioned(
              left: menu.dx,
              top: menu.dy,
              width: width,
              height: height,
              child: Material(
                elevation: 4,
                borderRadius: BorderRadius.circular(16),
                child: Row(
                  children: [
                    Expanded(
                      child: PopupMenuButton<Color>(
                        tooltip: t.editor.colors.colorPicker,
                        icon: Icon(Icons.palette, color: widget.stroke.color),
                        onSelected: widget.onColor,
                        itemBuilder: (_) => [
                          for (final option in ColorBar.colorPresets)
                            PopupMenuItem(
                              value: option.color,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.circle, color: option.color),
                                  const SizedBox(width: 8),
                                  Text(option.name),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: IconButton(
                        tooltip: labels.cutButtonLabel,
                        icon: const Icon(Icons.content_cut),
                        onPressed: () => widget.onCopy(true),
                      ),
                    ),
                    Expanded(
                      child: IconButton(
                        tooltip: labels.copyButtonLabel,
                        icon: const Icon(Icons.content_copy),
                        onPressed: () => widget.onCopy(false),
                      ),
                    ),
                    Expanded(
                      child: IconButton(
                        tooltip: t.editor.selectionBar.delete,
                        icon: const Icon(Icons.delete_outline),
                        onPressed: widget.onDelete,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}
