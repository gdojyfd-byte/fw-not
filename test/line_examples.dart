// flutter test test/line_examples.dart
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/fw_panel.dart';
import 'package:saber/components/toolbar/line_choices.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/hold_geometry.dart';
import 'package:saber/data/tools/ink_pattern.dart';
import 'package:saber/i18n/strings.g.dart';

import 'planet_lasso_test.dart' show mark;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    FlavorConfig.setup();
    await LocaleSettings.setLocaleRaw('tr');
    await loadAppFonts();
  });
  testWidgets('six styles with pen samples and corrected shapes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1220, 768);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: CustomPaint(painter: _Examples()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('build/line-examples.png')
          .writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  });
}

class _Examples extends CustomPainter {
  final page = EditorPage();
  @override
  void paint(Canvas canvas, Size size) {
    const dark = FwPanelTheme.surface;
    const purple = Color(0xff5330c0);
    canvas.drawColor(Colors.white, BlendMode.src);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 1220, 84), Paint()..color = dark);
    void label(String text, double x, double y, Color color) {
      final p = TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontFamily: 'AtkinsonHyperlegibleNext',
            fontSize: 22,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      p.paint(canvas, Offset(x, y - p.height / 2));
      p.dispose();
    }

    for (final (title, x) in [
      ('Çizgi türü', 32.0),
      ('İnce', 315.0),
      ('Kalın', 554.0),
      ('El yazısı', 785.0),
      ('Şekil', 1056.0),
    ]) {
      label(title, x, 42, FwPanelTheme.foreground);
    }
    for (final style in InkPattern.values) {
      final y = 141.0 + style.index * 114;
      canvas.save();
      canvas.translate(0, y);
      if (style.index.isOdd)
        canvas.drawRect(
          const Rect.fromLTWH(0, -57, 1220, 114),
          Paint()..color = const Color(0xfff6f5fb),
        );
      label(style.label, 32, 0, dark);
      void shape(HoldGeometry geometry, double width, Color color) {
        final stroke = mark(page, [])..pattern = style;
        stroke.options.size = width;
        stroke.setGeometry(geometry);
        stroke.paintLive(canvas, Paint()..color = color);
      }

      for (final x in [242.0, 482.0]) {
        shape(
          HoldGeometry(.line, [Offset(x, 0), Offset(x + 192, 0)]),
          x == 242 ? 2.2 : 8.5,
          dark,
        );
      }
      final script = Path()
        ..moveTo(726, 15)
        ..cubicTo(770, 5, 760, -31, 744, -6)
        ..cubicTo(718, 37, 788, 22, 792, -28)
        ..cubicTo(794, -68, 733, 73, 822, -7)
        ..cubicTo(844, -33, 842, 26, 815, 19)
        ..cubicTo(794, 11, 822, -18, 836, -12)
        ..cubicTo(824, 31, 855, 26, 874, -26)
        ..cubicTo(891, -82, 816, 76, 894, -6)
        ..cubicTo(911, -26, 879, 18, 904, 16)
        ..quadraticBezierTo(915, 16, 936, -3);
      final metric = script.computeMetrics().first;
      final writing = mark(page, [])
        ..pattern = style
        ..pressureEnabled = true;
      writing.options
        ..size = 3.1
        ..simulatePressure = false
        ..thinning = .55;
      for (double d = 0; d < metric.length; d += 1.5) {
        writing.addPoint(
          metric.getTangentForOffset(d)!.position,
          .5 + .33 * sin(d / 15),
        );
      }
      writing.paintLive(canvas, Paint()..color = purple);
      shape(
        switch (style.index % 4) {
          0 => HoldGeometry(.triangle, const [
            Offset(1076, -37),
            Offset(1162, 34),
            Offset(993, 34),
          ]),
          1 => HoldGeometry(.rectangle, const [
            Offset(1008, -31),
            Offset(1148, -31),
            Offset(1148, 31),
            Offset(1008, 31),
          ]),
          2 => HoldGeometry(.ellipse, const [
            Offset(1076, 0),
          ], radii: const Offset(81, 36)),
          _ => HoldGeometry(.parabola, const [
            Offset(995, -34),
            Offset(1076, 34),
            Offset(1157, -34),
          ]),
        },
        3.6,
        purple,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Examples oldDelegate) => false;
}
