import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/pattern_trace.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/ink_pattern.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'planet_lasso_test.dart' show mark, open;

void main() {
  setUpAll(FlavorConfig.setup);
  test('per-pen patterns leave other tools unchanged', () {
    final fountain = Pen.fountainPen(), ball = Pen.ballpointPen();
    expect([fountain.pattern, ball.pattern], everyElement(InkPattern.solid));
    fountain.pattern = .dashDot;
    ball.pattern = .mixed;
    expect(Pen.fountainPen().pattern, InkPattern.dashDot);
    expect(Pen.ballpointPen().pattern, InkPattern.mixed);
    for (final pen in [fountain, ball]) {
      pen.onDragStart(Offset.zero, EditorPage(), 0, .6);
      final stroke = pen.onDragEnd()!;
      expect(stroke.pattern, pen.pattern);
      expect(stroke.copy().pattern, pen.pattern);
      pen.pattern = .solid;
    }
  });
  test('round dots, pressure, phase across a corner, zoom and tiny marks', () {
    final options = StrokeOptions(
      size: 4,
      thinning: .5,
      simulatePressure: false,
    );
    Path trace(List<PointVector> points, InkPattern pattern) =>
        PatternTrace.path(points, options, pattern);
    for (final style in InkPattern.values) {
      expect(trace([const PointVector(0, 0, .5)], style).getBounds().width, 4);
      expect(
        trace([
          PointVector.zero,
          const PointVector(.2, .5),
        ], style).contains(Offset.zero),
        isTrue,
      );
    }
    final path = trace([
      const PointVector(0, 0, .5),
      const PointVector(10, 0, .5),
      const PointVector(10, 64, .5),
    ], .longDash);
    expect(path.contains(const Offset(10, 12)), isTrue);
    expect(path.contains(const Offset(10, 20)), isFalse);
    expect(path.contains(const Offset(10, 28)), isTrue);
    final dots = trace([
      const PointVector(0, 0, .1),
      const PointVector(96, 0, .9),
    ], .dotted);
    expect(dots.contains(const Offset(0, 1.7)), isFalse);
    expect(dots.contains(const Offset(86.4, 1.7)), isTrue);
    expect(dots.contains(const Offset(4.8, 0)), isFalse);
    expect(
      dots
          .transform((Matrix4.identity()..scaleByDouble(3, 3, 1, 1)).storage)
          .contains(const Offset(14.4, 0)),
      isFalse,
    );
  });
  test(
    'live cache agrees with complete trace and keeps the start stationary',
    () async {
      for (final style in InkPattern.values.skip(1)) {
        final ink = mark(EditorPage(), [])..pattern = style;
        ink.options
          ..size = 4
          ..thinning = 0;
        Future<List<int>> pixels() async {
          final recorder = ui.PictureRecorder();
          ink.paintLive(Canvas(recorder), Paint()..color = Colors.black);
          final pic = recorder.endRecording();
          final image = await pic.toImage(310, 12);
          final data = await image.toByteData();
          pic.dispose();
          image.dispose();
          return [
            for (int x = 0; x < 310; x++) data!.getUint8((6 * 310 + x) * 4 + 3),
          ];
        }

        for (int i = 0; i <= 100; i++) ink.addPoint(Offset(i.toDouble(), 6));
        final first = await pixels();
        for (int i = 101; i <= 300; i++) {
          ink.addPoint(Offset(i.toDouble(), 6));
          final recorder = ui.PictureRecorder();
          ink.paintLive(Canvas(recorder), Paint());
          recorder.endRecording().dispose();
        }
        final live = await pixels();
        expect(live.take(76), first.take(76));
        ink.markPolygonNeedsUpdating();
        expect(await pixels(), live);
      }
    },
  );
  testGoldens('change selected pen types together and undo in one step', (
    tester,
  ) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final center = page.renderBox!.globalToLocal(
      tester.getCenter(find.byType(Editor)),
    );
    final a = mark(page, [center, center + const Offset(70, 15)]);
    final b = mark(page, [
      center,
      center + const Offset(-70, 30),
    ], tool: .ballpointPen)..pattern = .shortDash;
    final marker = mark(page, [
      center,
      center + const Offset(10, -20),
    ], tool: .highlighter);
    page.strokes.addAll([a, b, marker]);
    final select = Select.currentSelect;
    editor.currentTool = select;
    select.selectResult = SelectResult(
      pageIndex: 0,
      pageIndexStart: 0,
      strokes: [a, b, marker],
      images: [],
      path: Path()..addRect(a.sampleBounds.inflate(30)),
    );
    select.doneSelecting = true;
    tester.element(find.byType(Editor)).markNeedsBuild();
    await tester.pumpAndSettle();
    final l = t.editor.fwSelection;
    await tester.tap(find.byTooltip(l.more));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.lineStyle));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(l.dotted));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.dotted));
    await tester.pumpAndSettle();
    expect([a.pattern, b.pattern], everyElement(InkPattern.dotted));
    expect(marker.pattern, InkPattern.solid);
    editor.undo();
    expect([a.pattern, b.pattern], [InkPattern.solid, InkPattern.shortDash]);
    editor.redo();
    expect([a.pattern, b.pattern], everyElement(InkPattern.dotted));
  });
}
