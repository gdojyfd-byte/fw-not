import 'package:flutter/widgets.dart';
import 'package:path_drawing/path_drawing.dart';

/// FW's 24-unit line drawings. The same stroke weight is used on both axes.
enum DockIcon {
  shape('M3 20L11 4L21 20Z M3 20H21'),
  width('M3 5H21 M3 11H21 M3 12H21 M3 17H21 M3 18H21 M3 19H21'),
  angle('M3 19L17 4 M3 19H22 M13 19Q13 15 10 12'),
  copy('M8 8H21V21H8Z M4 15H3V3H15V5'),
  trash('M3 6H21 M9 6V3H15V6 M6 6L7 21H17L18 6 M10 10V17 M14 10V17'),
  more('M5 11V13 M12 11V13 M19 11V13'),
  close('M6 6L18 18 M6 18L18 6'),
  undo('M8 4L3 9L8 14 M3 9H14C23 9 23 20 14 20H11'),
  redo('M16 4L21 9L16 14 M21 9H10C1 9 1 20 10 20H13'),
  lasso(
    'M8 15C1 13 2 6 9 5C21 3 25 13 16 15Q13 16 8 15 '
    'C4 15 4 20 8 19Q11 19 10 22',
  ),
  pen(
    'M3 21L6 10L14 6L18 10L14 18Z M3 21L10 14 M13 5L15 3L21 9L19 11 '
    'M11 12A1 1 0 1 0 11 14A1 1 0 1 0 11 12',
  ),
  pencil('M3 21L5 15L16 4Q18 2 20 4Q22 6 20 8L9 19Z M5 15L9 19 M14 6L18 10'),
  marker('M5 16L6 12L15 3L21 9L12 18L8 19Z M4 17L3 20H6 M4 22H19'),
  colors(
    'M15 20C8 23 2 16 3 10C5 1 18 1 21 9Q23 15 17 14Q12 13 15 20Z '
    'M7 12h.2 M10 8h.2 M15 8h.2',
  ),
  laser('M3 18L11 10L14 13L6 21Z M15 9L17 7 M14 5V2 M19 10H22 M19 5L21 3'),
  eraser('M3 14L13 4Q14 3 15 4L21 10L11 20H8Z M8 9L16 17 M10 20H21'),
  photo(
    'M5 4H19Q21 4 21 6V18Q21 20 19 20H5Q3 20 3 18V6Q3 4 5 4Z '
    'M3 16L9 10L15 16L18 13L21 16 M15 8A1 1 0 1 0 17 8A1 1 0 1 0 15 8',
  ),
  text('M4 8V5H20V8 M12 5V19 M8 19H16'),
  finger(
    'M10 12V5C10 2 13 2 13 5V11Q16 9 17 12Q20 11 20 15L19 19'
    'Q18 21 16 21H11L5 15Q4 12 7 13L10 15Z M6 7Q5 4 7 2',
  ),
  fullscreen('M4 10V4H10 M14 4H20V10 M20 14V20H14 M10 20H4V14'),
  exit('M10 4V10H4 M20 10H14V4 M14 20V14H20 M4 14H10V20'),
  export('M12 15V3 M7 8L12 3L17 8 M4 13V19Q4 21 6 21H18Q20 21 20 19V13');

  new(this.data);
  final String data;
  static final _paths = <DockIcon, Path>{};
  Path get path => _paths.putIfAbsent(this, () => parseSvgPathData(data));
}

class DockGlyph extends StatelessWidget {
  const new(this.icon, {super.key, this.ink});
  final DockIcon icon;
  final Color? ink;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size.square(24),
    painter: _GlyphPainter(icon, IconTheme.of(context).color!, ink),
  );
}

class _GlyphPainter extends CustomPainter {
  const new(this.icon, this.color, this.ink);
  final DockIcon icon;
  final Color color;
  final Color? ink;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = 1.85;
    if (icon == DockIcon.colors && ink != null) {
      canvas.drawCircle(
        const Offset(12, 12),
        9,
        pen..color = const Color(0xffddd5ef),
      );
      canvas.drawCircle(
        const Offset(12, 12),
        8.5,
        pen
          ..style = PaintingStyle.fill
          ..color = ink!,
      );
      return;
    }
    canvas.drawPath(icon.path, pen);
    if (ink != null) {
      const a = Offset(5, 27), b = Offset(19, 27);
      canvas.drawLine(
        a,
        b,
        pen
          ..color = const Color(0x80ffffff)
          ..strokeWidth = 4,
      );
      canvas.drawLine(
        a,
        b,
        pen
          ..color = ink!
          ..strokeWidth = 3,
      );
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      icon != old.icon || color != old.color || ink != old.ink;
}
