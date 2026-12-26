import 'dart:async';
import 'dart:math';
import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/selection_layout.dart';
import 'package:saber/components/toolbar/dock_icon.dart';
import 'package:saber/components/toolbar/floating_dock.dart';
import 'package:saber/components/toolbar/fw_panel.dart';
import 'package:saber/components/toolbar/line_choices.dart';
import 'package:saber/data/tools/ink_pattern.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/data/tools/selection_transform.dart';
import 'package:saber/i18n/strings.g.dart';

enum SelectionAction {
  pattern,
  color,
  width,
  angle,
  correct,
  flipX,
  flipY,
  front,
  back,
  copy,
  cut,
  lock,
  group,
  share,
  points,
}

class SelectionBar extends StatefulWidget {
  const new({
    super.key,
    required this.duplicateSelection,
    required this.deleteSelection,
    required this.action,
  });
  final VoidCallback duplicateSelection, deleteSelection;
  final void Function(SelectionAction, num?) action;
  @override
  State<SelectionBar> createState() => SelectionBarState();
}

class SelectionBarState extends State<SelectionBar> {
  var tab = '';
  bool get panelOpen => tab.isNotEmpty;
  var mouseHover = false;
  Timer? _closing;
  @override
  void dispose() {
    _closing?.cancel();
    super.dispose();
  }

  final portal = OverlayPortalController();
  Offset anchor = Offset.zero;

  void open(String value, [BuildContext? button]) {
    if (button != null) {
      final box = button.findRenderObject()! as RenderBox;
      anchor = box.localToGlobal(
        box.size.center(Offset.zero),
        ancestor: context.findRenderObject(),
      );
    }
    _closing?.cancel();
    setState(() => tab = value);
    if (value.isEmpty) {
      if (MediaQuery.disableAnimationsOf(context)) {
        portal.hide();
      } else {
        _closing = Timer(FwPanelTheme.duration, portal.hide);
      }
    } else {
      portal.show();
    }
  }

  void run(SelectionAction action, [num? value]) {
    open('');
    widget.action(action, value);
  }

  @override
  Widget build(BuildContext context) {
    final s = Select.currentSelect.selectResult;
    final l = t.editor.fwSelection, b = t.editor.selectionBar;
    final editable = !s.locked, ink = editable && s.strokes.isNotEmpty;
    final accent = FwPanelTheme.label;
    final layout = SelectionMenuLayout.of(context);
    const count = 7;
    final target = layout.bar(
      Size(
        count * 46.0,
        !editable
            ? 186
            : !s.canRotate
            ? 105
            : 46,
      ),
    );
    final buttonSize = Size((target.width / count).clamp(36.0, 46.0), 46);
    Widget icon(String label, DockIcon glyph, VoidCallback? press) =>
        RawTooltip(
          semanticsTooltip: label,
          hoverDelay: const Duration(milliseconds: 500),
          tooltipBuilder: (context, animation) => !mouseHover
              ? const SizedBox.shrink()
              : FadeTransition(
                  opacity: animation,
                  child: Material(
                    color: FwPanelTheme.surface,
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        label,
                        style: const TextStyle(color: FwPanelTheme.foreground),
                      ),
                    ),
                  ),
                ),
          triggerMode: TooltipTriggerMode.manual,
          child: IconButton(
            style: IconButton.styleFrom(
              minimumSize: buttonSize,
              maximumSize: buttonSize,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.standard,
              padding: EdgeInsets.zero,
              foregroundColor: FwPanelTheme.foreground,
              disabledForegroundColor: FwPanelTheme.label.withValues(alpha: .6),
            ),
            onPressed: press,
            icon: DockGlyph(glyph),
          ),
        );
    Widget row(String text, SelectionAction command, {bool enabled = true}) =>
        TextButton(
          style: TextButton.styleFrom(
            alignment: Alignment.centerLeft,
            minimumSize: const Size(240, 44),
            foregroundColor: accent,
            disabledForegroundColor: FwPanelTheme.label.withValues(alpha: .65),
          ),
          onPressed: enabled ? () => run(command) : null,
          child: Text(text),
        );
    final points =
        s.images.isEmpty && s.strokes.singleOrNull?.editableGeometry != null;
    final grouped = s.commonGroup != null;
    Widget hint(String message) => Padding(
      padding: const EdgeInsets.all(8),
      child: Text(
        message,
        style: const TextStyle(color: FwPanelTheme.foreground, fontSize: 13),
      ),
    );
    Widget menuButton(
      String label,
      DockIcon glyph,
      String name,
      bool enabled,
    ) => Builder(
      builder: (button) =>
          icon(label, glyph, enabled ? () => open(name, button) : null),
    );
    final quick = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          menuButton(l.color, .colors, 'color', ink),
          menuButton(l.width, .width, 'width', ink),
          menuButton(l.angle, .angle, 'angle', editable && s.canRotate),
          icon(
            l.correct,
            .shape,
            ink && s.strokes.length == 1 ? () => run(.correct) : null,
          ),
          icon(b.duplicate, .copy, editable ? widget.duplicateSelection : null),
          icon(b.delete, .trash, editable ? widget.deleteSelection : null),
          menuButton(l.more, .more, 'more', editable),
        ],
      ),
    );
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tab == 'pattern')
          LineChoices(
            selected: s.strokes
                .where((s) => InkPattern.supports(s.toolId))
                .map((s) => s.pattern)
                .toSet()
                .singleOrNull,
            onSelect: (pattern) => run(.pattern, pattern.index),
          ),
        if (tab == 'more') ...[
          if (s.strokes.any((s) => InkPattern.supports(s.toolId)))
            TextButton(
              style: TextButton.styleFrom(
                alignment: Alignment.centerLeft,
                minimumSize: const Size(240, 44),
              ),
              onPressed: () => open('pattern'),
              child: Text(l.lineStyle),
            ),
          row(l.flipX, .flipX, enabled: s.images.isEmpty),
          row(l.flipY, .flipY, enabled: s.images.isEmpty),
          row(l.front, .front),
          row(l.back, .back),
          row(l.copy, .copy),
          row(l.cut, .cut),
          row(l.lock, .lock),
          row(
            grouped ? l.ungroup : l.group,
            .group,
            enabled: grouped || s.strokes.length + s.images.length > 1,
          ),
          row(l.share, .share),
          if (points) row(b.editPoints, .points),
        ],
        if (tab == 'color')
          Wrap(
            children: [
              for (final c in {
                Colors.black,
                Colors.white,
                FloatingDock.purple,
                Colors.red,
                Colors.orange,
                Colors.blue,
                Colors.teal,
              })
                IconButton(
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(46),
                    maximumSize: const Size.square(46),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    visualDensity: VisualDensity.standard,
                  ),
                  onPressed: () => run(.color, c.toARGB32()),
                  icon: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(color: FwPanelTheme.foreground),
                    ),
                  ),
                ),
            ],
          ),
        if (tab == 'width' || tab == 'angle')
          Wrap(
            children: [
              for (final v
                  in tab == 'width'
                      ? [1, 2, 3, 5, 8, 12, 16, 24]
                      : [-90, -45, -15, -5, 5, 15, 45, 90, 180])
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: FwPanelTheme.foreground,
                    minimumSize: const Size(54, 44),
                  ),
                  onPressed: () => run(
                    tab == 'width'
                        ? SelectionAction.width
                        : SelectionAction.angle,
                    v,
                  ),
                  child: Text(tab == 'width' ? '$v px' : '$v°'),
                ),
            ],
          ),
      ],
    );
    return OverlayPortal.overlayChildLayoutBuilder(
      controller: portal,
      overlayChildBuilder: (context, info) {
        final origin = MatrixUtils.transformPoint(
          info.childPaintTransform,
          Offset.zero,
        );
        final area = layout.popup(target, anchor);
        final title = switch (tab) {
          'pattern' => l.lineStyle,
          'width' => l.width,
          'angle' => l.angle,
          'color' => l.color,
          _ => l.more,
        };
        return Stack(
          children: [
            if (tab.isNotEmpty)
              Positioned.fill(
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (_) => open(''),
                ),
              ),
            Positioned.fromRect(
              rect: area.shift(origin),
              child: PanelTransition(
                child: tab.isEmpty
                    ? null
                    : PanelPlacement(
                        width: area.width,
                        anchor: anchor - area.topLeft,
                        child: FwPanel(
                          title: title,
                          close: () => open(''),
                          preview: tab == 'more' || s.strokes.isEmpty
                              ? null
                              : FwPreview(
                                  ink: s.strokes.first.color,
                                  child: CustomPaint(
                                    size: const Size(double.infinity, 44),
                                    painter: _InkSample(s),
                                  ),
                                ),
                          child: body,
                        ),
                      ),
              ),
            ),
          ],
        );
      },
      child: Stack(
        children: [
          Positioned.fromRect(
            rect: target,
            child: Align(
              alignment: target.bottom <= layout.frame.top
                  ? Alignment.bottomCenter
                  : Alignment.topCenter,
              child: MouseRegion(
                onHover: (event) {
                  final mouse =
                      event.kind == PointerDeviceKind.mouse &&
                      event.buttons == 0;
                  if (mouse != mouseHover) setState(() => mouseHover = mouse);
                },
                onExit: (_) {
                  if (mouseHover) setState(() => mouseHover = false);
                },
                child: TweenAnimationBuilder<double>(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 150),
                  tween: Tween(begin: 0, end: 1),
                  builder: (context, value, child) =>
                      Opacity(opacity: value, child: child),
                  child: FwSurface(
                    key: const ValueKey('selection-quick'),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: .min,
                        crossAxisAlignment: .stretch,
                        children: [
                          quick,
                          if (!editable) ...[
                            hint(l.locked),
                            row(l.unlock, .lock),
                            row(l.copy, .copy),
                          ] else if (!s.canRotate)
                            hint(l.blocked),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _InkSample extends CustomPainter {
  const new(this.selection);
  final SelectResult selection;
  @override
  void paint(Canvas canvas, Size size) {
    final bounds = selection.bounds;
    if (bounds.isEmpty) return;
    final scale = min(
      (size.width - 16) / bounds.width,
      (size.height - 12) / bounds.height,
    );
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    canvas.translate(-bounds.center.dx, -bounds.center.dy);
    for (final stroke in selection.strokes) {
      final paint = Paint()..color = stroke.color;
      if (stroke.pattern == .solid) {
        canvas.drawPath(stroke.highQualityPath, paint);
      } else {
        stroke.paintPattern(canvas, paint);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_InkSample old) => true;
}
