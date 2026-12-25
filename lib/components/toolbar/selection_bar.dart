import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/dock_icon.dart';
import 'package:saber/components/toolbar/floating_dock.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/data/tools/selection_transform.dart';
import 'package:saber/i18n/strings.g.dart';

enum SelectionAction {
  color,
  width,
  angle,
  correct,
  flipX,
  flipY,
  front,
  back,
  ratio,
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
    required this.editPoints,
    required this.duplicateSelection,
    required this.deleteSelection,
    required this.action,
    required this.ratio,
  });
  final VoidCallback? editPoints;
  final VoidCallback duplicateSelection, deleteSelection;
  final void Function(SelectionAction, num?) action;
  final bool ratio;
  @override
  State<SelectionBar> createState() => _SelectionBarState();
}

class _SelectionBarState extends State<SelectionBar> {
  var tab = '';
  void open(String value) => setState(() => tab = value);
  void run(SelectionAction action, [num? value]) {
    open('');
    widget.action(action, value);
  }

  @override
  Widget build(BuildContext context) {
    final s = Select.currentSelect.selectResult;
    final l = t.editor.fwSelection, b = t.editor.selectionBar;
    final editable = !s.locked, ink = editable && s.strokes.isNotEmpty;
    final accent = Color.lerp(
      stows.accentColor.value ?? FloatingDock.purple,
      Colors.white,
      .52,
    )!;
    Widget icon(String label, DockIcon glyph, VoidCallback? press) => Tooltip(
      message: label,
      triggerMode: TooltipTriggerMode.manual,
      child: IconButton(
        style: IconButton.styleFrom(
          minimumSize: const Size.square(46),
          padding: EdgeInsets.zero,
          foregroundColor: Colors.white,
          disabledForegroundColor: const Color(0xff837995),
        ),
        onPressed: press,
        icon: DockGlyph(glyph),
      ),
    );
    Widget row(
      String text,
      SelectionAction command, {
      bool enabled = true,
      bool active = false,
    }) => TextButton(
      style: TextButton.styleFrom(
        alignment: Alignment.centerLeft,
        minimumSize: const Size(240, 44),
        foregroundColor: active ? Colors.white : accent,
        backgroundColor: active ? FloatingDock.purple : null,
        disabledForegroundColor: const Color(0xff9990aa),
      ),
      onPressed: enabled ? () => run(command) : null,
      child: Text(text),
    );
    final points =
        s.images.isEmpty && s.strokes.singleOrNull?.editableGeometry != null;
    final group = s.strokes.firstOrNull?.groupId;
    final grouped =
        group != null && s.strokes.every((item) => item.groupId == group);
    Widget hint(String message) => Padding(
      padding: const EdgeInsets.all(8),
      child: Text(
        message,
        style: const TextStyle(color: Colors.white, fontSize: 13),
      ),
    );
    final quick = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          icon(l.color, .colors, ink ? () => open('color') : null),
          icon(l.width, .width, ink ? () => open('width') : null),
          icon(
            l.angle,
            .angle,
            editable && s.canRotate ? () => open('angle') : null,
          ),
          icon(
            l.correct,
            .shape,
            ink && s.strokes.length == 1 ? () => run(.correct) : null,
          ),
          icon(b.duplicate, .copy, editable ? widget.duplicateSelection : null),
          icon(b.delete, .trash, editable ? widget.deleteSelection : null),
          icon(l.more, .more, () => open('more')),
          if (widget.editPoints != null)
            icon(b.editPoints, .pencil, editable ? widget.editPoints : null),
        ],
      ),
    );
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tab != '')
          Align(
            alignment: Alignment.centerRight,
            child: icon(
              MaterialLocalizations.of(context).closeButtonLabel,
              .close,
              () => open(''),
            ),
          ),
        if (tab == '') quick,
        if (!editable) ...[
          hint(l.locked),
          row(l.unlock, .lock),
          row(l.copy, .copy),
        ] else ...[
          if (!s.canRotate) hint(l.blocked),
          if (tab == 'more') ...[
            row(l.flipX, .flipX, enabled: s.images.isEmpty),
            row(l.flipY, .flipY, enabled: s.images.isEmpty),
            row(l.front, .front),
            row(l.back, .back),
            row(l.ratio, .ratio, active: widget.ratio),
            row(l.copy, .copy),
            row(l.cut, .cut),
            row(l.lock, .lock),
            row(
              grouped ? l.ungroup : l.group,
              .group,
              enabled: s.strokes.length > 1 && s.images.isEmpty,
            ),
            row(l.share, .share),
            if (points) row(b.editPoints, .points),
            if (widget.editPoints != null && !points)
              TextButton(
                onPressed: widget.editPoints,
                child: Text(b.editPoints, style: TextStyle(color: accent)),
              ),
            for (final touch in [true, false])
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(220, 44),
                  foregroundColor: Colors.white,
                  backgroundColor: stows.lassoTouch.value == touch
                      ? FloatingDock.purple
                      : null,
                ),
                onPressed: () => setState(() => stows.lassoTouch.value = touch),
                child: Text(
                  touch
                      ? t.editor.toolbar.lassoTouch
                      : t.editor.toolbar.lassoInside,
                ),
              ),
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
                    ),
                    onPressed: () => run(.color, c.toARGB32()),
                    icon: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white),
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
                      foregroundColor: Colors.white,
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
      ],
    );
    return TapRegion(
      onTapOutside: (_) {
        if (tab != '') open('');
      },
      child: TweenAnimationBuilder<double>(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 160),
        tween: Tween(begin: 0, end: 1),
        builder: (context, value, child) =>
            Opacity(opacity: value, child: child),
        child: Material(
          color: FloatingDock.surface,
          child: SizedBox(
            width: tab == '' ? (widget.editPoints == null ? 322 : 368) : 266,
            child: SingleChildScrollView(
              child: Padding(
                padding: EdgeInsets.all(tab == '' ? 0 : 8),
                child: body,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
