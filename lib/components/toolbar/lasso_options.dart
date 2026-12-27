import 'package:material_ui/material_ui.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';

class LassoOptions extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: stows.lassoTouch,
    builder: (context, _) => SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final touch in [true, false])
            Semantics(
              selected: stows.lassoTouch.value == touch,
              child: SizedBox(
                width: 224,
                child: TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 48),
                    backgroundColor: stows.lassoTouch.value == touch
                        ? ColorScheme.of(context).primaryContainer
                        : null,
                    foregroundColor: stows.lassoTouch.value == touch
                        ? ColorScheme.of(context).onPrimaryContainer
                        : ColorScheme.of(context).onSurface,
                  ),
                  onPressed: () => stows.lassoTouch.value = touch,
                  child: Row(
                    children: [
                      CustomPaint(
                        size: const Size(32, 24),
                        painter: _Example(
                          touch,
                          ColorScheme.of(context).primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          touch
                              ? t.editor.toolbar.lassoTouch
                              : t.editor.toolbar.lassoInside,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _Example extends CustomPainter {
  new(this.touch, this.color);
  final bool touch;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(const Offset(16, 12), 10, pen);
    canvas.drawLine(
      touch ? const Offset(1, 19) : const Offset(12, 15),
      const Offset(20, 9),
      pen..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_Example oldDelegate) =>
      oldDelegate.touch != touch || oldDelegate.color != color;
}
