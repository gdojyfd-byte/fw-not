import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/dock_icon.dart';
import 'package:saber/components/toolbar/fw_panel.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';

class const LassoOptions({super.key, required final VoidCallback close})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      stows.lassoTypes,
      stows.lassoRect,
      stows.lassoLocked,
      stows.lassoTouch,
      stows.lassoCapture,
      stows.accentColor,
    ]),
    builder: (context, _) {
      final l = t.editor.fwSelection, bar = t.editor.toolbar;
      final light = FwPanelTheme.label;
      Widget pair(
        String heading,
        String a,
        String b,
        bool first,
        ValueChanged<bool> set,
      ) => Column(
        crossAxisAlignment: .start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(heading, style: TextStyle(color: light)),
          ),
          Row(
            children: [
              Expanded(
                child: FwChoice(
                  label: a,
                  active: first,
                  press: () => set(true),
                ),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: FwChoice(
                  label: b,
                  active: !first,
                  press: () => set(false),
                ),
              ),
            ],
          ),
        ],
      );
      Widget toggle(String label, bool value, ValueChanged<bool> set) => Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: FwPanelTheme.foreground),
            ),
          ),
          Switch(value: value, onChanged: set),
        ],
      );
      final rect = stows.lassoRect.value,
          touch = stows.lassoTouch.value,
          mask = stows.lassoTypes.value;
      final labels = [l.pens, l.pencil, l.marker, l.shape, l.photo];
      const icons = [
        DockIcon.pen,
        DockIcon.pencil,
        DockIcon.marker,
        DockIcon.shape,
        DockIcon.photo,
      ];
      return FwPanel(
        key: const ValueKey('lasso-settings'),
        title: l.lasso,
        close: close,
        preview: CustomPaint(
          size: const Size(double.infinity, 64),
          painter: _Preview(rect, touch, light),
        ),
        child: Column(
          mainAxisSize: .min,
          crossAxisAlignment: .stretch,
          children: [
            pair(
              l.form,
              l.free,
              l.rect,
              !rect,
              (v) => stows.lassoRect.value = !v,
            ),
            pair(
              l.rule,
              bar.lassoTouch,
              bar.lassoInside,
              touch,
              (v) => stows.lassoTouch.value = v,
            ),
            toggle(
              l.include,
              stows.lassoLocked.value,
              (v) => stows.lassoLocked.value = v,
            ),
            toggle(
              l.capture,
              stows.lassoCapture.value,
              (v) => stows.lassoCapture.value = v,
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(l.types, style: TextStyle(color: light)),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              alignment: WrapAlignment.spaceBetween,
              children: [
                for (var i = 0; i < 5; i++)
                  FwChoice(
                    key: ValueKey(icons[i]),
                    label: labels[i],
                    active: mask & (1 << i) != 0,
                    press: () {
                      final next = mask ^ (1 << i);
                      if (next != 0) stows.lassoTypes.value = next;
                    },
                    icon: icons[i],
                  ),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class _Preview extends CustomPainter {
  new(this.rect, this.touch, this.color);
  final bool rect, touch;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = Rect.fromCenter(
      center: center,
      width: min(110, size.width * .55),
      height: 49,
    );
    final path = Path();
    if (rect) {
      path.addRect(r);
    } else {
      path.addOval(r);
    }
    final pen = Paint()..color = color.withValues(alpha: .14);
    canvas.drawPath(path, pen);
    canvas.drawPath(
      path,
      pen
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawLine(
      center - Offset(size.width * .34, -12),
      center + const Offset(29, -12),
      pen
        ..color = touch
            ? FwPanelTheme.foreground
            : FwPanelTheme.label.withValues(alpha: .7)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4,
    );
  }

  @override
  bool shouldRepaint(_Preview old) =>
      old.rect != rect || old.touch != touch || old.color != color;
}
