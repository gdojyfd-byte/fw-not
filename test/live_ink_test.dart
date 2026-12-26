import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_canvas_painter.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/pen_feel.dart';
import 'package:saber/data/tools/stroke_properties.dart';

class _CountPaint extends CustomPainter {
  var paints = 0;
  @override
  void paint(Canvas canvas, Size size) {
    paints++;
  }

  @override
  bool shouldRepaint(_CountPaint oldDelegate) => false;
}

class _CountStroke extends Stroke {
  new(EditorPage page, double x)
    : super(
        color: Colors.black,
        pressureEnabled: false,
        options: StrokeOptions(size: 4, isComplete: true),
        pageIndex: 0,
        page: page,
        toolId: .fountainPen,
      ) {
    addPoint(Offset(x, 20), .5);
    addPoint(Offset(x, 60), .5);
  }
  var paints = 0;
  @override
  Path get highQualityPath {
    paints++;
    return super.highQualityPath;
  }
}

void main() {
  setUpAll(() {
    FlavorConfig.setup();
    StrokeOptionsExtension.setDefaults();
  });
  testWidgets('only selected runs paint during transform', (tester) async {
    final page = EditorPage();
    final ink = [for (var i = 0; i < 101; i++) _CountStroke(page, i * 6.0)];
    page.strokes.addAll(ink);
    final background = _CountPaint();
    final active = ink[50];
    await tester.pumpWidget(
      InkLayers(
        selected: [active],
        background: background,
        painter: CanvasPainter(
          repaint: page,
          strokes: page.strokes,
          laserStrokes: [],
          currentStroke: null,
          currentSelection: null,
          primaryColor: Colors.blue,
          page: page,
          showPageIndicator: false,
          pageIndex: 0,
          totalPages: 1,
          currentScale: 1,
          defaultTextStyle: const TextStyle(),
        ),
        child: const SizedBox.expand(),
      ),
    );
    for (var i = 0; i < 12; i++) {
      active.shift(const Offset(1, 1));
      page.redrawLiveInk();
      await tester.pump();
    }
    expect(background.paints, 1);
    expect(active.paints, 13);
    expect(ink.where((s) => s != active).map((s) => s.paints), everyElement(1));
  });
  for (final invert in [false, true]) {
    testWidgets(
      'isolate live frames and keep ink across lift and undo, invert $invert',
      (tester) async {
        final page = EditorPage();
        final background = _CountPaint();
        final key = GlobalKey();
        final ink = Stroke(
          color: Colors.black,
          pressureEnabled: true,
          options: StrokeOptions(size: 5),
          pageIndex: 0,
          page: page,
          toolId: .fountainPen,
        )..dynamics = InkDynamics(PenFeel.natural, true, 1);
        Widget surface(Stroke? live) => RepaintBoundary(
          key: key,
          child: InkLayers(
            background: background,
            painter: CanvasPainter(
              repaint: page,
              strokes: page.strokes,
              laserStrokes: [],
              currentStroke: live,
              currentSelection: null,
              invert: invert,
              primaryColor: Colors.blue,
              page: page,
              showPageIndicator: false,
              pageIndex: 0,
              totalPages: 1,
              currentScale: 1,
              defaultTextStyle: const TextStyle(),
            ),
            child: const SizedBox.expand(),
          ),
        );
        Future<List<int>> pixels() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          return (await tester.runAsync(() async {
            final image = await boundary.toImage();
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!.buffer.asUint8List();
            image.dispose();
            return bytes;
          }))!;
        }

        void add(int i) => ink.addSample(
          Offset(10 + 2.0 * i, 100 + 12 * sin(i * .045)),
          .5 + .1 * sin(i * .03),
          Duration(microseconds: i * 4167),
        );
        add(0);
        await tester.pumpWidget(surface(ink));
        final initial = background.paints;
        for (var i = 1; i <= 360; i++) {
          add(i);
          if (i % 6 == 0) {
            page.redrawLiveInk();
            await tester.pump();
          }
        }
        expect(background.paints, initial);
        final before = await pixels();
        ink.dynamics = null;
        ink.markPolygonNeedsUpdating();
        page.insertStroke(ink);
        await tester.pumpWidget(surface(null));
        final after = await pixels();
        var diff = 0;
        for (var x = 15; x <= 725; x++) {
          final y = (100 + 12 * sin((x - 10) * .045 / 2)).round();
          final index = (800 * y + x) * 4;
          expect(before[index + 3], greaterThan(240));
          expect(after[index + 3], greaterThan(240));
          expect(after[index], invert ? 255 : 0);
        }
        for (var i = 3; i < before.length; i += 4)
          diff += (before[i] - after[i]).abs();
        expect(diff / 255, lessThan(25));
        page.strokes.clear();
        page.redrawStrokes();
        await tester.pump();
        expect((await pixels()).every((v) => v == 0), isTrue);
        await tester.pumpWidget(const SizedBox());
        page.dispose();
      },
    );
  }
}
