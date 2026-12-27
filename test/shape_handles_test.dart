import 'dart:ui' show PointerDeviceKind;

import 'package:bson/bson.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/inner_canvas.dart';
import 'package:saber/components/canvas/interactive_canvas.dart';
import 'package:saber/components/editor/shape_handles.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/hold_geometry.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/shape_edit.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  testGoldens('edit saved shapes using pen, mouse and touch', (tester) async {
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
    final page = editor.coreInfo.pages.first;
    final box = page.renderBox!;
    final centre = tester.getCenter(find.byType(Editor));
    final origin = box.globalToLocal(centre - const Offset(70, 0));
    final end = box.globalToLocal(centre + const Offset(70, 0));
    final pen = Pen.ballpointPen();
    pen.onDragStart(origin, page, 0, .5);
    pen.onDragUpdate(end, .5);
    final stroke = pen.onDragEnd()!;
    stroke.options
      ..simulatePressure = false
      ..thinning = 0;
    stroke.convertToLine();
    page.insertStroke(stroke);
    page.redrawStrokes();
    await tester.pump();
    final handles = find.byType(ShapeHandles);
    Finder point(int i) => find.byKey(ValueKey('shape-handle-$i'));
    Stroke reopen(Stroke s) => Stroke.fromJson(
      BsonCodec.deserialize(BsonCodec.serialize(s.toJson())),
      fileVersion: 13,
      pageIndex: 0,
      page: page,
    );
    expect(reopen(stroke).geometry, isNull);
    expect(reopen(stroke).editableGeometry?.kind, GeometryKind.line);
    expect((stroke.copy()..options.thinning = .5).editableGeometry, isNull);
    expect((stroke.copy()..addPoint(end)).editableGeometry, isNull);

    Future<void> select(Offset position, PointerDeviceKind kind) async {
      await tester.pump(const Duration(milliseconds: 800));
      final press = await tester.startGesture(position, kind: kind);
      await tester.pump(const Duration(milliseconds: 499));
      expect(handles, findsNothing);
      await tester.pump(const Duration(milliseconds: 1));
      expect(handles, findsOneWidget);
      await press.up();
      await tester.pump();
      expect(page.strokes, hasLength(1));
    }

    await select(centre, PointerDeviceKind.stylus);
    expect(stroke.toJson().containsKey('fwGeom'), isFalse);
    expect(editor.history.canUndo, isFalse);
    await tester.tapAt(centre + const Offset(0, -100));
    await tester.pump();
    expect(handles, findsNothing);
    expect(page.strokes, hasLength(1));

    final quick = await tester.startGesture(
      centre,
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump(const Duration(milliseconds: 100));
    await quick.up();
    await tester.pump(const Duration(milliseconds: 500));
    expect(handles, findsNothing);
    expect(page.strokes, hasLength(2));
    editor.undo();
    await tester.pump();

    await tester.pump(const Duration(milliseconds: 800));
    final writing = await tester.startGesture(
      centre,
      kind: PointerDeviceKind.stylus,
    );
    await tester.pump();
    bool visible() => tester
        .widgetList<InnerCanvas>(find.byType(InnerCanvas))
        .any((c) => c.currentStroke != null);
    expect(visible(), isFalse);
    await writing.moveBy(const Offset(0, 6));
    await tester.pump();
    expect(visible(), isTrue);
    await writing.up();
    await tester.pump();
    expect(handles, findsNothing);
    editor.undo();
    await tester.pump();

    for (final kind in [
      PointerDeviceKind.stylus,
      PointerDeviceKind.mouse,
      PointerDeviceKind.touch,
    ]) {
      await select(centre, kind);
      expect(point(0), findsOneWidget);
      expect(point(1), findsOneWidget);
      expect(point(2), findsNothing);
      final tip = tester.getCenter(point(1));
      final drag = await tester.startGesture(
        tip + const Offset(0, 17),
        kind: kind,
      );
      await drag.moveBy(const Offset(10, -5));
      await drag.moveBy(const Offset(5, -16));
      await tester.pump();
      expect(
        (tester.getCenter(point(1)) - tip - const Offset(15, -21)).distance,
        lessThan(.01),
      );
      await drag.up();
      await tester.pump();
      expect(reopen(stroke).geometry?.kind, GeometryKind.line);
      editor.undo();
      await tester.pump();
      expect(stroke.geometry, isNull);
      expect(stroke.editableGeometry!.anchors.last, end);
      editor.redo();
      await tester.pump();
      expect(stroke.geometry, isNotNull);
      editor.undo();
      await tester.pump();
    }
    // Vary the page transform while keeping the hit distance in screen units.
    final viewer = tester.widget<InteractiveCanvasViewer>(
      find.byType(InteractiveCanvasViewer),
    );
    final controller = viewer.transformationController!;
    final initial = controller.value.clone();
    final viewport = tester.renderObject<RenderBox>(
      find.byType(InteractiveCanvasViewer),
    );
    final pivot = viewport.globalToLocal(centre);
    for (final factor in [.7, 1.35]) {
      controller.value = Matrix4.identity()
        ..translateByDouble(pivot.dx, pivot.dy, 0, 1)
        ..scaleByDouble(factor, factor, 1, 1)
        ..translateByDouble(-pivot.dx, -pivot.dy, 0, 1)
        ..multiply(initial);
      await tester.pumpAndSettle();
      await select(
        box.localToGlobal((origin + end) / 2),
        PointerDeviceKind.stylus,
      );
      final tip = tester.getCenter(point(1));
      final drag = await tester.startGesture(tip - const Offset(0, 20));
      await drag.moveBy(const Offset(7, 6));
      await tester.pump();
      expect(
        (tester.getCenter(point(1)) - tip - const Offset(7, 6)).distance,
        lessThan(.01),
      );
      await drag.cancel();
      await tester.pump();
      expect(stroke.geometry, isNull);
      await tester.tapAt(tip - const Offset(0, 24));
      await tester.pump();
      expect(handles, findsNothing);
    }
    controller.value = initial;
    await tester.pumpAndSettle();
    final mid = box.globalToLocal(centre - const Offset(0, 60));
    stroke.setGeometry(HoldGeometry(.triangle, [origin, mid, end]));
    await select(centre, PointerDeviceKind.stylus);
    expect(point(2), findsOneWidget);
    expect(point(3), findsNothing);
    final corner = await tester.startGesture(tester.getCenter(point(0)));
    await corner.moveBy(const Offset(4, -30));
    await corner.up();
    await tester.pump();
    expect(stroke.geometry!.anchors.skip(1), [mid, end]);
    expect(stroke.geometry!.anchors.first, isNot(origin));
    expect(stroke.positions.first, stroke.positions.last);
    expect(reopen(stroke).geometry!.anchors, hasLength(3));
    editor.undo();
    await tester.pump();
    expect(stroke.geometry!.anchors.first, origin);
    stroke.setGeometry(HoldGeometry(.parabola, [origin, mid, end]));
    await select(box.localToGlobal(mid), PointerDeviceKind.stylus);
    expect(point(2), findsOneWidget);
    final drag = await tester.startGesture(tester.getCenter(point(1)));
    await drag.moveBy(const Offset(12, 10));
    await drag.up();
    await tester.pump();
    final curve = stroke.geometry!;
    expect(curve.anchors.first, origin);
    expect(curve.anchors.last, end);
    expect((curve.anchors[1] - stroke.points[48]).distance, lessThan(.001));
    expect(reopen(stroke).geometry!.kind, GeometryKind.parabola);
    await tester.tapAt(centre + const Offset(0, 90));
    await tester.pump();
    final saved = reopen(stroke);
    page.strokes[0] = saved;
    page.redrawStrokes();
    await tester.pump();
    final savedMid = saved.geometry!.anchors[1];
    await select(box.localToGlobal(savedMid), PointerDeviceKind.stylus);
    final adjusted = await tester.startGesture(
      tester.getCenter(point(2)),
      kind: PointerDeviceKind.mouse,
    );
    await adjusted.moveBy(const Offset(15, 18));
    await adjusted.up();
    await tester.pump();
    final moved = saved.geometry!.anchors;
    expect(
      (moved[1] - savedMid - (moved[2] - curve.anchors.last) / 4).distance,
      lessThan(.001),
    );
    await tester.tap(
      find.descendant(of: handles, matching: find.byIcon(Icons.palette)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuItem<Color>).at(1));
    await tester.pumpAndSettle();
    expect(saved.color, Colors.red);
    await tester.tap(
      find.descendant(of: handles, matching: find.byIcon(Icons.delete_outline)),
    );
    await tester.pumpAndSettle();
    expect(page.strokes, isEmpty);
    editor.undo();
    await tester.pump();
    expect(page.strokes.single.color, Colors.red);
    await select(box.localToGlobal(moved[1]), PointerDeviceKind.stylus);
    await tester.tap(find.byIcon(Icons.content_copy));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.content_paste).last);
    await tester.pumpAndSettle();
    expect(page.strokes, hasLength(2));
    expect(page.strokes.last.geometry?.kind, GeometryKind.parabola);
    await tester.tap(find.byIcon(Icons.content_cut));
    await tester.pumpAndSettle();
    expect(page.strokes, hasLength(1));
    editor.undo();
    await tester.pump();
    expect(page.strokes, hasLength(2));
  });

  test('both endpoints keep the control, middle handle interpolates', () {
    final curve = HoldGeometry(.parabola, [
      Offset.zero,
      const Offset(50, -80),
      const Offset(100, 0),
    ]);
    expect(
      curve.moved(0, const Offset(40, 40)).anchors[1],
      const Offset(60, -70),
    );
    expect(
      curve.moved(2, const Offset(140, 40)).anchors[1],
      const Offset(60, -70),
    );
    expect(
      curve.moved(1, const Offset(30, -90)).samples().elementAt(48),
      const Offset(30, -90),
    );
  });
  test('corner and axis edits preserve locked points', () {
    final square = HoldGeometry(.square, [
      Offset.zero,
      const Offset(50, 0),
      const Offset(50, 50),
      const Offset(0, 50),
    ]);
    final moved = square.moved(0, const Offset(3, 6));
    expect(moved.kind, GeometryKind.quadrilateral);
    expect(moved.handles.skip(1), square.handles.skip(1));
    final oval = HoldGeometry(
      .circle,
      [Offset.zero],
      radii: const Offset(100, 100),
      rotation: .7,
    );
    final resized = oval.moved(0, oval.handles[0] * 1.5);
    expect(resized.handles, hasLength(4));
    expect((resized.handles[2] - oval.handles[2]).distance, lessThan(.001));
    expect(resized.radii.dy, 100);
    expect(resized.radii.dx, closeTo(125, .001));
  });
}
