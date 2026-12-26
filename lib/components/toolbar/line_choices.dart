import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/pattern_trace.dart';
import 'package:saber/components/toolbar/fw_panel.dart';
import 'package:saber/data/tools/ink_pattern.dart';
import 'package:saber/i18n/strings.g.dart';

extension LineLabel on InkPattern {
  String get label {
    final l = t.editor.fwSelection;
    return switch (this) {
      .solid => l.solid,
      .dotted => l.dotted,
      .longDash => l.longDash,
      .shortDash => l.shortDash,
      .dashDot => l.dashDot,
      .mixed => l.mixed,
    };
  }
}

class const LineChoices({
  super.key,
  required final InkPattern? selected,
  required final ValueChanged<InkPattern> onSelect,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Column(
      spacing: 6,
      children: [
        for (var row = 0; row < 2; row++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 5,
              children: [
                for (final style in InkPattern.values.skip(row * 3).take(3))
                  Expanded(child: _option(style)),
              ],
            ),
          ),
      ],
    ),
  );
  Widget _option(InkPattern style) {
    final active = selected == style;
    final color = active ? FwPanelTheme.foreground : FwPanelTheme.label;
    return Semantics(
      button: true,
      selected: active,
      child: Material(
        color: active ? FwPanelTheme.fill : FwPanelTheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: FwPanelTheme.inset,
          side: BorderSide(color: FwPanelTheme.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => onSelect(style),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 3),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CustomPaint(
                  size: const Size(68, 18),
                  painter: LineSample(style, color),
                ),
                Text(
                  style.label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    color: color,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class LineSample extends CustomPainter {
  const new(this.style, this.color);
  final InkPattern style;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final width = min(2.7, size.width / 19);
    if (width <= 0) return;
    final path = PatternTrace.path(
      [PointVector(width, y, .5), PointVector(size.width - width, y, .5)],
      StrokeOptions(size: width, thinning: 0),
      style,
    );
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(LineSample old) =>
      old.style != style || old.color != color;
}
