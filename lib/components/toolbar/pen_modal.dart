import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/pen_cursor_region.dart';
import 'package:saber/components/toolbar/ink_preview.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pen_cursor.dart';
import 'package:saber/data/tools/pen_feel.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/i18n/strings.g.dart';

class PenModal<T extends Pen> extends StatefulWidget {
  const new({super.key, required this.getTool, required this.setTool});

  /// Gets the current/last-used tool of type [T],
  /// e.g. [Pen.currentPen] or [Highlighter.currentHighlighter].
  final T Function() getTool;

  /// Sets a pen to be the current pen.
  final void Function(Pen) setTool;

  @override
  State<PenModal<T>> createState() => _PenModalState<T>();
}

class _PenModalState<T extends Pen> extends State<PenModal<T>> {
  @override
  Widget build(BuildContext context) {
    final pen = widget.getTool();
    final labels = t.editor.penOptions;
    final fountain = pen.toolId == .fountainPen;
    final preference = stows.penFeels[pen.toolId]!;
    final feel = preference.value;
    final screen = MediaQuery.sizeOf(context);

    final side = stows.dockPosition.vertical;
    void update(PenFeel next) => setState(() => preference.value = next);
    return Center(
      widthFactor: 1,
      heightFactor: 1,
      child: SizedBox(
        width: side
            ? (screen.width * .47).clamp(210.0, 340.0)
            : screen.width.clamp(0.0, 460.0),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: screen.height * (side ? .82 : .60),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (screen.height >= 260)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: ColoredBox(
                      color: pen.color.computeLuminance() > .7
                          ? Colors.blueGrey.shade800
                          : Colors.grey.shade100,
                      child: CustomPaint(
                        painter: InkPreview(pen, feel),
                        child: const SizedBox(
                          width: double.infinity,
                          height: 58,
                        ),
                      ),
                    ),
                  ),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (pen is! Highlighter && pen is! Pencil)
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            children: [
                              _PenSelector(
                                isSelected:
                                    Pen.currentPen.icon == Pen.fountainPenIcon,
                                onPressed: () => setState(() {
                                  widget.setTool(Pen.fountainPen());
                                }),
                                tooltip: t.editor.pens.fountainPen,
                                icon: SvgPicture.asset(
                                  'assets/images/scribble_fountain.svg',
                                  width: 32,
                                  height: 32 / 508 * 374,
                                  theme: SvgTheme(
                                    currentColor:
                                        Pen.currentPen.icon ==
                                            Pen.fountainPenIcon
                                        ? ColorScheme.of(context).secondary
                                        : ColorScheme.of(context).onSurface,
                                  ),
                                ),
                              ),
                              _PenSelector(
                                isSelected:
                                    Pen.currentPen.icon == Pen.ballpointPenIcon,
                                onPressed: () => setState(() {
                                  widget.setTool(Pen.ballpointPen());
                                }),
                                tooltip: t.editor.pens.ballpointPen,
                                icon: SvgPicture.asset(
                                  'assets/images/scribble_ballpoint.svg',
                                  width: 32,
                                  height: 32 / 508 * 374,
                                  theme: SvgTheme(
                                    currentColor:
                                        Pen.currentPen.icon ==
                                            Pen.ballpointPenIcon
                                        ? ColorScheme.of(context).secondary
                                        : ColorScheme.of(context).onSurface,
                                  ),
                                ),
                              ),
                              _PenSelector(
                                isSelected:
                                    Pen.currentPen.icon ==
                                    ShapePen.shapePenIcon,
                                onPressed: () => setState(() {
                                  widget.setTool(ShapePen());
                                }),
                                tooltip: t.editor.pens.shapePen,
                                icon: const FaIcon(ShapePen.shapePenIcon),
                              ),
                            ],
                          ),
                        if (fountain)
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final (name, preset) in [
                                (labels.natural, PenFeel.natural),
                                (labels.fountain, PenFeel.fountain),
                              ])
                                ChoiceChip(
                                  label: Text(name),
                                  selected: feel.matches(preset),
                                  onSelected: (_) => update(preset),
                                ),
                            ],
                          ),
                        _slider(
                          labels.size,
                          pen.options.size,
                          (v) {
                            setState(() => pen.options.size = v);
                            widget.setTool(pen);
                          },
                          min: pen.sizeMin,
                          max: pen.sizeMax,
                          divisions: pen.sizeStepsBetweenMinAndMax,
                          unit: '',
                        ),
                        _slider(
                          labels.sharpness,
                          feel.sharpness,
                          (v) => update(feel.adjust(sharpness: v)),
                        ),
                        if (fountain)
                          _slider(
                            labels.sensitivity,
                            feel.pressure,
                            (v) => update(feel.adjust(pressure: v)),
                          ),
                        if (fountain && feel.liveliness != null)
                          _slider(
                            labels.liveliness,
                            feel.liveliness!,
                            (v) => update(feel.adjust(liveliness: v)),
                          ),
                        _slider(
                          labels.stability,
                          feel.stability,
                          (v) => update(feel.adjust(stability: v)),
                        ),
                        SwitchListTile.adaptive(
                          contentPadding: EdgeInsets.zero,
                          title: Text(labels.drawHold),
                          value:
                              stows.holdToStraighten.value &&
                              stows.holdShapes.value,
                          onChanged: (value) => setState(() {
                            stows.holdToStraighten.value = value;
                            stows.holdShapes.value = value;
                          }),
                        ),
                        const Divider(),
                        _cursorSettings(pen),
                        TextButton.icon(
                          icon: const Icon(Icons.restore),
                          label: Text(labels.reset),
                          onPressed: () {
                            stows.penCursors[pen.toolId]!.value =
                                const PenCursor();
                            update(
                              fountain ? PenFeel.natural : PenFeel.original,
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _cursorSettings(Pen pen) {
    final labels = t.editor.penOptions;
    final pref = stows.penCursors[pen.toolId]!;
    final config = pref.value;
    void change(PenCursor value) => setState(() => pref.value = value);
    Widget choice(
      String left,
      String right,
      bool selected,
      ValueChanged<bool> select,
    ) => SegmentedButton<bool>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(value: false, label: Text(left)),
        ButtonSegment(value: true, label: Text(right)),
      ],
      selected: {selected},
      onSelectionChanged: (values) => select(values.single),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SwitchListTile.adaptive(
          contentPadding: EdgeInsets.zero,
          title: Text(labels.cursor),
          value: config.enabled,
          onChanged: (value) => change(config.copyWith(enabled: value)),
        ),
        if (config.enabled) ...[
          ColoredBox(
            color: Colors.blueGrey.shade200,
            child: ClipRect(
              child: CustomPaint(
                painter: TipPainter(
                  config,
                  pen.color,
                  config.diameter(pen.options.size, 1),
                ),
                child: SizedBox(
                  width: double.infinity,
                  height:
                      config.diameter(pen.options.size, 1).clamp(42, 200) + 8,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          choice(
            labels.matchPen,
            labels.fixed,
            config.fixed,
            (value) => change(config.copyWith(fixed: value)),
          ),
          if (config.fixed)
            _slider(
              labels.diameter,
              config.pixels,
              (v) => change(config.copyWith(pixels: v)),
              min: 2,
              max: 40,
              divisions: 38,
              unit: ' px',
            )
          else
            _slider(
              labels.diameter,
              config.factor,
              (v) => change(config.copyWith(factor: v)),
              min: .5,
              max: 2,
              divisions: 150,
            ),
          choice(
            labels.cursorBlack,
            labels.inkColor,
            config.useInk,
            (value) => change(config.copyWith(useInk: value)),
          ),
          _slider(
            labels.opacity,
            config.opacity,
            (v) => change(config.copyWith(opacity: v)),
            min: .2,
            divisions: 80,
          ),
        ],
      ],
    );
  }

  Widget _slider(
    String label,
    double value,
    ValueChanged<double> onChanged, {
    double min = 0,
    double max = 1,
    int divisions = 100,
    String unit = '%',
  }) {
    final display = unit == '%' ? (value * 100).round() : value.round();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Expanded(child: Text(label)),
            Text('$display$unit'),
          ],
        ),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions,
          label: '$display$unit',
          onChanged: onChanged,
          semanticFormatterCallback: (v) =>
              unit == '%' ? '${(v * 100).round()}%' : v.round().toString(),
        ),
      ],
    );
  }
}

class const _PenSelector({
  required final bool isSelected,
  required final void Function() onPressed,
  required final String tooltip,
  required final Widget icon,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      isSelected: isSelected,
      style: IconButton.styleFrom(
        foregroundColor: isSelected
            ? ColorScheme.of(context).secondary
            : ColorScheme.of(context).onSurface,
        backgroundColor: isSelected
            ? ColorScheme.of(context).secondary.withValues(alpha: 0.1)
            : Colors.transparent,
        shape: const CircleBorder(),
      ),
      tooltip: tooltip,
      icon: icon,
    );
  }
}
