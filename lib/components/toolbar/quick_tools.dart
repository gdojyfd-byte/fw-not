import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/color_bar.dart';
import 'package:saber/components/toolbar/fw_panel.dart';
import 'package:saber/components/toolbar/line_choices.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/ink_pattern.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';

class const QuickTools({
  super.key,
  required final Tool tool,
  required final Axis axis,
  required final Color Function(Color) swatch,
  required final ValueChanged<Color> setColor,
  required final ValueChanged<int> selectWidth,
  required final ValueChanged<int> editWidth,
  required final VoidCallback patterns,
  required final VoidCallback settings,
}) extends StatelessWidget {
  Widget button(
    String name,
    Widget icon,
    VoidCallback tap, {
    bool active = false,
    VoidCallback? hold,
    Key? key,
  }) => Semantics(
    button: true,
    selected: active,
    child: Tooltip(
      message: name,
      triggerMode: TooltipTriggerMode.manual,
      child: InkWell(
        key: key,
        borderRadius: FwPanelTheme.inset,
        onTap: () {
          if (Pen.currentStroke == null) tap();
        },
        onLongPress: hold == null
            ? null
            : () {
                if (Pen.currentStroke == null) hold();
              },
        child: Container(
          alignment: Alignment.center,
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: active ? FwPanelTheme.fill : null,
            borderRadius: FwPanelTheme.inset,
          ),
          child: icon,
        ),
      ),
    ),
  );

  Widget get divider => SizedBox(
    width: axis == Axis.horizontal ? 9 : 23,
    height: axis == Axis.vertical ? 9 : 23,
    child: Center(
      child: ColoredBox(
        color: FwPanelTheme.line,
        child: SizedBox(
          width: axis == Axis.horizontal ? 1 : 23,
          height: axis == Axis.vertical ? 1 : 23,
        ),
      ),
    ),
  );

  List<Widget> penTools(Pen pen) {
    final slots = stows.quickWidths[pen.toolId]!;
    final colors = <Color>{
      for (final s in stows.recentColors.chronological.value.reversed)
        Color(int.parse(s)),
      pen.color.withAlpha(255),
      for (final preset in ColorBar.colorPresets) preset.color,
    };
    return [
      if (InkPattern.supports(pen.toolId)) ...[
        button(
          t.editor.fwSelection.lineStyle,
          CustomPaint(
            size: const Size(36, 18),
            painter: LineSample(pen.pattern, FwPanelTheme.label),
          ),
          patterns,
        ),
        divider,
      ],
      for (final (i, slot) in slots.indexed)
        button(
          '${t.editor.penOptions.size} ${slot.value.round()}',
          Icon(
            Icons.circle,
            size: 5 + 23 * slot.value / pen.sizeMax,
            color: FwPanelTheme.foreground,
          ),
          () => selectWidth(i),
          key: ValueKey('quick-width-$i'),
          active: pen.options.size == slot.value,
          hold: () => editWidth(i),
        ),
      divider,
      for (final color in colors.take(3))
        button(
          ColorBar.findColorName(color),
          DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: swatch(color),
              border: Border.all(color: FwPanelTheme.label, width: 1.4),
            ),
            child: const SizedBox.square(dimension: 24),
          ),
          () => setColor(color),
          active: color == pen.color.withAlpha(255),
        ),
      divider,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final labels = t.editor.fwSelection;
    final align = stows.dockPosition.alignment;
    return Align(
      alignment: axis == Axis.vertical
          ? Alignment(align.x, 0)
          : Alignment(0, align.y),
      child: FwSurface(
        key: const ValueKey('fw-quick'),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          child: SingleChildScrollView(
            primary: false,
            scrollDirection: axis,
            padding: const EdgeInsets.all(4),
            child: Flex(
              direction: axis,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (tool case final Pen pen) ...penTools(pen),
                if (tool is Select)
                  ValueListenableBuilder(
                    valueListenable: stows.lassoRect,
                    builder: (context, rect, _) => Flex(
                      direction: axis,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        button(
                          labels.free,
                          const Icon(Icons.gesture),
                          () => stows.lassoRect.value = false,
                          active: !rect,
                        ),
                        button(
                          labels.rect,
                          const Icon(Icons.crop_square),
                          () => stows.lassoRect.value = true,
                          active: rect,
                        ),
                        divider,
                      ],
                    ),
                  ),
                if (tool is Eraser)
                  ValueListenableBuilder(
                    valueListenable: stows.disableEraserAfterUse,
                    builder: (context, auto, _) => button(
                      t.settings.prefLabels.disableEraserAfterUse,
                      const Icon(Icons.auto_mode),
                      () => stows.disableEraserAfterUse.value = !auto,
                      active: auto,
                    ),
                  )
                else
                  button(
                    labels.allSettings,
                    const Icon(Icons.tune_rounded),
                    settings,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
