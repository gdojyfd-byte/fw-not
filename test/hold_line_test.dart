import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/hold_geometry.dart';
import 'package:saber/data/tools/hold_line.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  testGoldens('Editor holds, adjusts, lifts and undoes one line', (
    tester,
  ) async {
    setupMockPathProvider();
    setupMockPrinting();
    FlavorConfig.setup();
    await tester.runAsync(FileManager.init);
    await tester.pumpWidget(
      TranslationProvider(
        child: ScreenshotApp(
          device: GoldenScreenshotDevices.androidPhone.device,
          home: Editor(),
        ),
      ),
    );
    final editor = tester.state<EditorState>(find.byType(Editor));
    addTearDown(editor.cancelAutosaveAndMarkSaved);
    editor.currentTool = Pen.fountainPen();
    await tester.pumpAndSettle();
    expect(stows.autoStraightenLines.value, isTrue);
    expect(stows.holdToStraighten.value, isTrue);
    final page = editor.coreInfo.pages.first;
    final start = tester.getCenter(find.byType(Editor)) - const Offset(70, 0);

    Future<TestGesture> draw() async {
      final gesture = await tester.startGesture(
        start,
        kind: PointerDeviceKind.stylus,
      );
      for (var i = 1; i <= 120; i++) {
        await gesture.moveTo(start + Offset(i.toDouble(), i == 60 ? 2 : 0));
      }
      await tester.pump();
      return gesture;
    }

    final quick = await draw();
    expect(editor.currentPointerKind, PointerDeviceKind.stylus);
    expect(editor.dragPageIndex, 0);
    final raw = Pen.currentStroke!;
    final original = raw.points.map((p) => (p.dx, p.dy)).toList();
    expect(original.length, greaterThan(3));
    expect(raw.isStraightLine(), isTrue);
    await quick.up();
    expect(page.strokes.single.points.map((p) => (p.dx, p.dy)), original);
    await tester.pump(HoldLine.delay);
    expect(page.strokes.single.length, greaterThan(3));
    editor.undo();
    await tester.pump();

    final gesture = await draw();
    final stroke = Pen.currentStroke!;
    final first = stroke.points.first;
    final freehandPath = stroke.highQualityPath;
    await tester.pump(const Duration(milliseconds: 699));
    expect(stroke.length, greaterThan(3));
    await tester.pump(const Duration(milliseconds: 1));
    expect(stroke.length, 3);
    expect(stroke.highQualityPath, isNot(same(freehandPath)));
    expect(stroke.points.last.dy, first.dy);
    expect(page.strokes, isEmpty);

    // Between 3 and 5 degrees: the old snap on lift would move this tip.
    final tip = page.renderBox!.localToGlobal(first) + const Offset(120, 8);
    await gesture.moveTo(tip);
    expect((stroke.points.first - first).distance, 0);
    final expected = page.renderBox!.globalToLocal(tip);
    expect((stroke.points.last - expected).distance, lessThan(0.001));
    final beforeLift = [...stroke.points];
    final bounds = stroke.highQualityPath.getBounds();
    await gesture.up();
    await tester.pump();
    expect(page.strokes.single.points, beforeLift);
    expect(stroke.highQualityPath.getBounds(), bounds);
    final restored = Stroke.fromJson(
      stroke.toJson(),
      fileVersion: 13,
      pageIndex: 0,
      page: page,
    );
    expect(restored.length, 3);
    expect((restored.points.last - expected).distance, lessThan(0.001));
    editor.undo();
    await tester.pump();
    expect(page.strokes, isEmpty);

    // A second contact must not change the stylus position, finish the
    // active stroke or cancel its timer, even if the palm is cancelled.
    final pen = await draw();
    await pen.moveTo(start + const Offset(120, 80));
    final active = Pen.currentStroke!;
    await tester.pump(const Duration(milliseconds: 400));
    final palm = await tester.startGesture(start + const Offset(30, 100));
    await palm.moveBy(const Offset(20, 30));
    await palm.cancel();
    await tester.pump(const Duration(milliseconds: 300));
    expect(Pen.currentStroke, same(active));
    expect(active.geometry?.kind, GeometryKind.polyline);
    final fixed = active.geometry!.anchors.take(2).toList();
    final finger = await tester.startGesture(start + const Offset(40, 90));
    await pen.moveTo(start + const Offset(90, 65));
    await finger.up();
    expect(active.geometry!.anchors.take(2), fixed);
    final finalInk = active.positions;
    await pen.up();
    await tester.pump();
    expect(page.strokes.single.positions, finalInk);
    editor.undo();
    await tester.pump();
    expect(page.strokes, isEmpty);

    final triangle = await draw();
    await triangle.moveTo(start + const Offset(120, 80));
    await triangle.moveTo(start + const Offset(25, 55));
    await tester.pump(HoldLine.delay);
    await triangle.moveTo(start);
    await triangle.moveTo(start + const Offset(-16, 48));
    await triangle.up();
    await tester.pump();
    final closed = page.strokes.single.geometry!;
    expect(closed.kind, GeometryKind.triangle);
    editor.undo();
    await tester.pump();
    expect(page.strokes, isEmpty);
    editor.redo();
    await tester.pump();
    expect(page.strokes.single.geometry!.anchors, closed.anchors);
    editor.undo();
    await tester.pump();

    final cancelled = await draw();
    final interrupted = Pen.currentStroke!;
    await cancelled.cancel();
    await tester.pump(HoldLine.delay);
    expect(interrupted.geometry, isNull);
    if (page.strokes.isNotEmpty) editor.undo();
    await tester.pump();

    final fingerDrawing = stows.editorFingerDrawing.value;
    stows.editorFingerDrawing.value = true;
    addTearDown(() => stows.editorFingerDrawing.value = fingerDrawing);
    final touch = await tester.startGesture(start);
    for (var i = 1; i <= 12; i++) {
      await touch.moveTo(start + Offset(10.0 * i, 0));
    }
    final fingerStroke = Pen.currentStroke!;
    await tester.pump(const Duration(milliseconds: 500));
    final second = await tester.startGesture(start + const Offset(10, 100));
    await tester.pump(HoldLine.delay);
    expect(fingerStroke.geometry, isNull);
    await second.up();
    await touch.up();
    await tester.pumpAndSettle();
    if (page.strokes.isNotEmpty) editor.undo();
    await tester.pump(const Duration(seconds: 1));

    stows.holdToStraighten.value = false;
    addTearDown(() => stows.holdToStraighten.value = true);
    final legacy = await draw();
    await legacy.up();
    await tester.pump();
    expect(page.strokes.single.length, 3);
  });

  late HoldLine hold;
  late Stroke stroke;
  late int redraws;
  void begin() {
    redraws = 0;
    Pen.ballpointPen().onDragStart(Offset.zero, EditorPage(), 0, null);
    stroke = Pen.currentStroke!;
    hold = HoldLine(stroke, Offset.zero, () => redraws++);
  }

  void move(double x, double y, {double zoom = 1}) {
    final screen = Offset(x, y);
    hold.update(screen, screen / zoom, null);
  }

  tearDown(() => Pen.currentStroke = null);

  testWidgets('handwriting, backtracking and short marks remain untouched', (
    tester,
  ) async {
    for (final samples in [
      [(12, 0), (27, 0), (39, 0)],
      [(0, 20), (12, 5), (20, 20), (32, 5), (45, 20)],
      [(90, 1), (20, 0), (100, 0)],
      [(50, 6), (100, 0)],
    ]) {
      begin();
      for (final (x, y) in samples) {
        move(x.toDouble(), y.toDouble());
      }
      final raw = [...stroke.points];
      await tester.pump(HoldLine.delay);
      expect(stroke.points, raw);
      expect(redraws, 0);
    }
  });

  testWidgets('screen-space length and jitter survive zoom', (tester) async {
    for (final zoom in [0.5, 4.0]) {
      begin();
      move(39, 0, zoom: zoom);
      await tester.pump(HoldLine.delay);
      expect(redraws, 0);
      move(40, 0, zoom: zoom);
      await tester.pump(const Duration(milliseconds: 500));
      move(43, 0, zoom: zoom);
      await tester.pump(const Duration(milliseconds: 200));
      expect(redraws, 1);
    }
  });

  testWidgets('slight curves, constant width and reversible axis snap', (
    tester,
  ) async {
    for (final deviation in [2.6, 5.0]) {
      begin();
      move(50, deviation);
      move(100, 0);
      await tester.pump(HoldLine.delay);
      expect(redraws, 1);
      expect(stroke.options.thinning, 0);
      expect(stroke.options.simulatePressure, isFalse);
      move(3, -100);
      expect(stroke.points.last.dx, 0);
      move(7, -100);
      expect(stroke.points.last.dx, 7);
      move(-100, 3);
      expect(stroke.points.last.dy, 0);
      expect(stroke.points.first.distance, 0);
    }
  });

  testWidgets('motion restarts the timer and interruption cancels it', (
    tester,
  ) async {
    begin();
    move(80, 0);
    await tester.pump(const Duration(milliseconds: 600));
    move(90, 0);
    await tester.pump(const Duration(milliseconds: 100));
    expect(redraws, 0);
    hold.cancel();
    move(120, 0);
    await tester.pump(HoldLine.delay);
    expect(redraws, 0);
  });
}
