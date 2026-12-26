import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_asset_cache.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/components/editor/planet_layer.dart';
import 'package:saber/components/editor/shape_handles.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/hold_geometry.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/planet_lasso.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';
import 'package:sbn/tool_id.dart';

import 'utils/test_mock_channel_handlers.dart';

List<Offset> oval(Offset c, double r) => [
  for (var i = 0; i <= 100; i++)
    c + Offset(1.2 * r * cos(i * pi / 50), r * sin(i * pi / 50)),
];
List<Offset> segment(Offset a, Offset b) => [
  for (var i = 0; i <= 30; i++) Offset.lerp(a, b, i / 30)!,
];
Stroke mark(EditorPage page, List<Offset> path, {ToolId tool = .fountainPen}) {
  final s = Stroke(
    color: Colors.black,
    pressureEnabled: false,
    options: StrokeOptions(size: 3, isComplete: true, streamline: 0),
    pageIndex: 0,
    page: page,
    toolId: tool,
  );
  for (final p in path) s.addPoint(p, .5);
  return s;
}

class _CountedInk extends Stroke {
  new(EditorPage page, Offset p)
    : super(
        color: Colors.black,
        pressureEnabled: false,
        options: StrokeOptions(size: 3, isComplete: true),
        pageIndex: 0,
        page: page,
        toolId: .fountainPen,
      ) {
    for (final point in segment(p, p + const Offset(6, 4))) {
      addPoint(point, .5);
    }
  }

  var paints = 0;
  @override
  Path get highQualityPath {
    paints++;
    return super.highQualityPath;
  }
}

void main() {
  setUpAll(FlavorConfig.setup);
  test(
    'screen minimum, close ends, crossed tails, tool and two-sided slash',
    () {
      final page = EditorPage();
      for (final scale in [.5, 1.0, 4.0]) {
        final points = oval(Offset.zero, 24 / scale);
        final ring = PlanetLoop.detect(
          mark(page, points, tool: .ballpointPen),
          scale,
        )!;
        expect(
          PlanetLoop.detect(mark(page, oval(Offset.zero, 23 / scale)), scale),
          isNull,
        );
        expect(
          PlanetLoop.detect(mark(page, points, tool: .highlighter), scale),
          isNull,
        );
        expect(
          PlanetLoop.detect(mark(page, points.take(98).toList()), scale),
          isNotNull,
        );
        expect(
          PlanetLoop.detect(mark(page, points.take(65).toList()), scale),
          isNull,
        );
        expect(
          ring.cuts(
            segment(const Offset(-62, 0) / scale, const Offset(62, 0) / scale),
            scale,
          ),
          isTrue,
        );
        expect(
          ring.cuts(segment(Offset.zero, const Offset(62, 0) / scale), scale),
          isFalse,
        );
        expect(
          ring.cuts(
            segment(
              const Offset(-62, 24) / scale,
              const Offset(62, 24) / scale,
            ),
            scale,
          ),
          isFalse,
        );
        expect(
          ring.cuts([
            const Offset(-62, 0) / scale,
            const Offset(0, 24) / scale,
            const Offset(62, 0) / scale,
          ], scale),
          isFalse,
        );
      }
      final tails = [
        ...segment(const Offset(-35, 0), const Offset(100, 0)),
        ...segment(const Offset(100, 0), const Offset(100, 100)),
        ...segment(const Offset(100, 100), const Offset(0, 100)),
        ...segment(const Offset(0, 100), const Offset(0, -35)),
      ];
      expect(
        PlanetLoop.detect(
          mark(page, tails),
          1,
        )!.path.contains(const Offset(50, 50)),
        isTrue,
      );
    },
  );
  test('same Select coverage for ink, highlighter and images, never background or PDF', () {
    final page = EditorPage();
    final boundary = mark(page, oval(Offset.zero, 80));
    final pen = mark(page, segment(const Offset(-30, 0), const Offset(40, 0)));
    final high = mark(
      page,
      segment(const Offset(-20, 12), const Offset(25, 15)),
      tool: .highlighter,
    );
    final outside = mark(page, segment(Offset.zero, const Offset(250, 0)));
    const rect = Rect.fromLTWH(-20, -20, 40, 40);
    final cache = AssetCache();
    final photo = PngEditorImage(
      id: 1,
      assetCache: cache,
      extension: '.png',
      imageProvider: const AssetImage('unused'),
      pageIndex: 0,
      pageSize: page.size,
      onMoveImage: null,
      onDeleteImage: null,
      onMiscChange: null,
      dstRect: rect,
    );
    final pdf = PdfEditorImage(
      id: 2,
      assetCache: cache,
      pdfBytes: Uint8List(1),
      pdfFile: null,
      pdfPage: 0,
      pageIndex: 0,
      pageSize: page.size,
      onMoveImage: null,
      onDeleteImage: null,
      onMiscChange: null,
      dstRect: rect,
      naturalSize: rect.size,
    );
    page.backgroundImage = photo.copy();
    page.images.addAll([photo, pdf]);
    page.strokes.addAll([boundary, pen, high, outside]);
    final result = PlanetLoop.detect(boundary, 1)!.contents(page)!;
    expect(result.strokes, [pen, high]);
    expect(result.images, [photo]);
  });
  for (final symbol in ['∅', 'θ', '0', '%', 'struck O', 'struck a']) {
    test('$symbol cannot erase', () {
      final page = EditorPage();
      final small = ['%', 'struck a'].contains(symbol);
      final r = small ? 16.0 : 52.0;
      final boundary = mark(page, oval(Offset.zero, r));
      page.strokes.add(boundary);
      if (small)
        page.strokes.add(mark(page, segment(Offset.zero, const Offset(5, 5))));
      final d = switch (symbol) {
        'θ' => const Offset(52, 0),
        '0' => const Offset(27, -39),
        'struck O' => const Offset(95, 0),
        _ => const Offset(80, -80),
      };
      final ring = PlanetLoop.detect(boundary, 1);
      expect(
        ring != null &&
            ring.cuts(segment(-d, d), 1) &&
            ring.contents(page) != null,
        isFalse,
      );
    });
  }
  for (final reduced in [false, true]) {
    testWidgets(
      '500 strokes paint once during erase, reduced motion = $reduced',
      (tester) async {
        final page = EditorPage();
        final ink = [
          for (var i = 0; i < 500; i++)
            _CountedInk(
              page,
              Offset(275 + 10.0 * (i % 25), 200 + 10.0 * (i ~/ 25)),
            ),
        ];
        final ring = mark(page, oval(const Offset(400, 300), 210));
        page.strokes.addAll([...ink, ring]);
        final loop = PlanetLoop.detect(ring, 1)!;
        final selection = loop.contents(page)!;
        expect(selection.strokes, hasLength(500));
        final key = GlobalKey<PlanetLayerState>();
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: PlanetLayer(key: key, page: page),
            ),
          ),
        );
        page.strokes.clear();
        key.currentState!.complete(
          loop,
          selection,
          1,
          slash: mark(
            page,
            segment(const Offset(40, 300), const Offset(760, 300)),
          ),
        );
        await tester.pump();
        final anim = find.descendant(
          of: find.byType(PlanetLayer),
          matching: find.byType(AnimatedBuilder),
        );
        for (var i = 0; i < (reduced ? 6 : 36); i++) {
          await tester.pump(const Duration(milliseconds: 20));
          expect(anim, findsOneWidget);
        }
        expect(ink.map((s) => s.paints), everyElement(1));
        await tester.pump(Duration(milliseconds: reduced ? 20 : 30));
        // At the final frame all ink has faded. Flutter reports completion
        // on the first tick strictly after the duration.
        expect(find.byType(Opacity), findsNothing);
        await tester.pump(const Duration(milliseconds: 1));
        expect(anim, findsNothing);
      },
    );
  }
  test(
    'touch includes adjacent tips but slash never expands to adjacent writing',
    () {
      final page = EditorPage();
      final loop = PlanetLoop.detect(mark(page, oval(Offset.zero, 80)), 1)!;
      final center = mark(page, [const Offset(-120, 0), const Offset(120, 0)])
        ..groupId = 'g';
      final edge = mark(page, [const Offset(95, 0), const Offset(132, 0)]);
      final neighbor = mark(page, [const Offset(130, 0), const Offset(150, 0)])
        ..groupId = 'g';
      final locked = mark(page, [Offset.zero, const Offset(12, 0)])
        ..locked = true;
      final triangle = mark(page, [
        const Offset(-200, 20),
        const Offset(200, 20),
        const Offset(0, 200),
        const Offset(-200, 20),
      ]);
      page.strokes.addAll([center, edge, neighbor, locked, triangle]);
      expect(loop.contents(page, touch: true)!.strokes, [
        center,
        edge,
        neighbor,
        triangle,
      ]);
      expect(loop.contents(page)!.strokes, [center, neighbor]);
      expect(loop.contents(page, touch: true, erase: true)!.strokes, [center]);
      expect(
        Stroke.fromJson(
          locked.toJson(),
          fileVersion: 13,
          pageIndex: 0,
          page: page,
        ).locked,
        isTrue,
      );
      expect(
        Stroke.fromJson(
          center.toJson(),
          fileVersion: 13,
          pageIndex: 0,
          page: page,
        ).groupId,
        'g',
      );
    },
  );
  testGoldens('hints, incidental dot, palm, 8s window and undo', (
    tester,
  ) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final box = page.renderBox!;
    final center = tester.getCenter(find.byType(Editor));
    final circle = oval(center, 72);
    final slash = segment(
      center - const Offset(120, 0),
      center + const Offset(120, 0),
    );
    Future<void> draw(List<Offset> points, {bool palm = false}) async {
      final g = await tester.startGesture(
        points.first,
        kind: PointerDeviceKind.stylus,
      );
      for (var i = 1; i < points.length; i++) {
        await g.moveTo(points[i]);
        if (palm && i == 5) {
          final hand = await tester.startGesture(
            center + const Offset(65, 80),
            kind: PointerDeviceKind.touch,
          );
          await hand.moveBy(const Offset(-12, 10));
          await hand.up();
        }
      }
      await tester.pump();
      await g.up();
      await tester.pump();
    }

    expect(stows.lassoHints.value, isFalse);
    final hints = t.editor.selectionBar;
    await draw(circle);
    expect(find.text(hints.lassoEmpty), findsNothing);
    editor.undo();
    await tester.pump();
    stows.lassoHints.value = true;
    addTearDown(() {
      stows.lassoHints.value = false;
    });
    await draw(circle.take(69).toList());
    expect(find.text(hints.lassoOpen), findsOneWidget);
    editor.undo();
    await tester.pump();
    await draw(circle);
    expect(find.text(hints.lassoEmpty), findsOneWidget);
    await draw([center]);
    await draw(slash);
    expect(page.strokes, hasLength(3));
    expect(find.text(hints.lassoEmpty), findsOneWidget);
    for (var i = 0; i < 3; i++) editor.undo();
    await tester.pump();
    final inner = mark(
      page,
      segment(
        center,
        center + const Offset(15, 12),
      ).map(box.globalToLocal).toList(),
    );
    page.insertStroke(inner);
    await draw(circle);
    await draw(segment(slash.first, center));
    expect(find.text(hints.lassoShort), findsOneWidget);
    editor.undo();
    editor.undo();
    await tester.pump();
    await draw(circle);
    await tester.pump(const Duration(seconds: 6));
    await draw([center]);
    final dot = page.strokes.last;
    await draw(slash, palm: true);
    expect(page.strokes, [dot]);
    expect(find.text(t.editor.toolbar.undo), findsOneWidget);
    editor.undo();
    await tester.pump();
    expect(page.strokes, hasLength(4));
    expect(page.strokes, containsAll([dot, inner]));
    editor.undo();
    editor.undo();
    editor.undo();
    await tester.pump();
    await draw(circle);
    await tester.pump(const Duration(seconds: 7));
    await draw([center]);
    await tester.pump(const Duration(milliseconds: 1100));
    await draw(slash);
    expect(page.strokes, hasLength(4));
    expect(find.text(hints.lassoLate), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    expect(find.text(hints.lassoLate), findsNothing);
  });
  testGoldens('choose mode, tap to exclude and hold to add adjacent ink', (
    tester,
  ) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final box = page.renderBox!;
    final center = tester.getCenter(find.byType(Editor));
    final neighbor = center + const Offset(0, 18);
    Stroke letter(Offset at) => mark(
      page,
      [at, at + const Offset(35, 0)].map(box.globalToLocal).toList(),
    );
    final a = letter(center), b = letter(neighbor);
    page.strokes.addAll([a, b]);
    await tester.tap(find.byTooltip(t.editor.toolbar.select));
    await tester.pumpAndSettle();
    expect(find.text(t.editor.toolbar.lassoInside), findsNothing);
    await tester.tap(find.byTooltip(t.editor.toolbar.select));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t.editor.toolbar.lassoInside));
    expect(stows.lassoTouch.value, isFalse);
    await tester.tap(find.text(t.editor.toolbar.lassoTouch));
    await tester.tap(find.byTooltip(t.editor.toolbar.select));
    await tester.pumpAndSettle();
    final g = await tester.startGesture(
      center - const Offset(8, 10),
      kind: .stylus,
    );
    for (final d in [
      const Offset(15, -10),
      const Offset(15, 25),
      const Offset(-8, 25),
      const Offset(-8, -10),
    ]) {
      await g.moveTo(center + d);
      await tester.pump();
    }
    await g.up();
    await tester.pumpAndSettle();
    final select = Select.currentSelect;
    expect(select.selectResult.strokes, [a, b]);
    final tap = await tester.startGesture(
      neighbor + const Offset(4, 0),
      kind: .stylus,
    );
    await tap.up();
    await tester.pumpAndSettle();
    expect(select.selectResult.strokes, [a]);
    final hold = await tester.startGesture(
      neighbor + const Offset(26, 0),
      kind: .stylus,
    );
    await tester.pump(const Duration(milliseconds: 550));
    await hold.up();
    await tester.pumpAndSettle();
    expect(select.selectResult.strokes, [a, b]);
    expect(page.strokes, [a, b]);
    for (final at in [neighbor, center]) {
      final remove = await tester.startGesture(
        at + const Offset(4, 0),
        kind: .stylus,
      );
      await remove.up();
      await tester.pumpAndSettle();
    }
    expect(select.doneSelecting, isFalse);
    expect(page.strokes, [a, b]);
    editor.currentTool = Pen.currentPen;
  });
  testGoldens('hold orbit, restore pen, undo and edit points', (tester) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final box = page.renderBox!;
    final center = tester.getCenter(find.byType(Editor));
    final local = box.globalToLocal(center);
    final r =
        (box.globalToLocal(center + const Offset(76, 0)) - local).distance;
    final inside = mark(
      page,
      segment(local - Offset(r / 2, 0), local + Offset(r / 2, 0)),
    );
    final boundary = mark(page, [])
      ..setGeometry(HoldGeometry(.circle, [local], radii: Offset(r, r)));
    final partial = mark(page, [
      local - Offset(r * .9, 0),
      local - Offset(2 * r, 0),
    ]);
    page.strokes.addAll([inside, partial, boundary]);
    page.redrawStrokes();
    await tester.pump();
    final pen = editor.currentTool;
    Future<TestGesture> press() => tester.startGesture(
      center + const Offset(76, 0),
      kind: PointerDeviceKind.stylus,
    );
    stows.lassoHints.value = true;
    addTearDown(() {
      stows.lassoHints.value = false;
    });
    for (final ms in [150, 310, 499, 149]) {
      final tap = await press();
      await tester.pump(Duration(milliseconds: ms));
      await tap.moveBy(const Offset(1, 1));
      await tap.up();
      await tester.pumpAndSettle();
      expect(page.strokes.length, ms < 150 ? 4 : 3);
      expect(editor.history.canUndo, ms < 150);
    }
    editor.undo();
    await tester.pumpAndSettle();
    final early = await press();
    await tester.pump(const Duration(milliseconds: 250));
    await early.moveBy(const Offset(0, 4));
    await early.moveBy(const Offset(0, 11));
    await tester.pump();
    expect(Pen.currentStroke!.firstPosition.dx, closeTo(local.dx + r, .1));
    expect(Pen.currentStroke!.length, greaterThan(1));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(t.editor.selectionBar.lassoMoved), findsOneWidget);
    await early.up();
    await tester.pumpAndSettle();
    expect(editor.currentTool, pen);
    expect(page.strokes.length, 4);
    editor.undo();
    await tester.pumpAndSettle();
    Future<void> select() async {
      final g = await press();
      await g.moveBy(const Offset(0, 10));
      await tester.pump(const Duration(milliseconds: 499));
      expect(editor.currentTool, pen);
      await tester.pump(const Duration(milliseconds: 1));
      await g.up();
      await tester.pumpAndSettle();
      expect(editor.currentTool, isA<Select>());
      expect(Select.currentSelect.selectResult.strokes, [
        inside,
        if (stows.lassoTouch.value) partial,
      ]);
      expect(page.strokes, [inside, partial]);
    }

    await select();
    final blank = await tester.startGesture(
      center + const Offset(0, 130),
      kind: PointerDeviceKind.stylus,
    );
    await blank.up();
    await tester.pumpAndSettle();
    expect(editor.currentTool, pen);
    expect(page.strokes, [inside, partial]);
    editor.undo();
    await tester.pumpAndSettle();
    expect(page.strokes, contains(boundary));
    stows.lassoTouch.value = false;
    addTearDown(() => stows.lassoTouch.value = true);
    await select();
    await tester.tap(find.byTooltip(t.editor.selectionBar.editPoints));
    await tester.pumpAndSettle();
    expect(find.byType(ShapeHandles), findsOneWidget);
    expect(page.strokes, contains(boundary));
  });
  testGoldens(
    'ordinary loop supports moving, copying and deleting only its contents',
    (tester) async {
      final editor = await open(tester);
      final page = editor.coreInfo.pages.first;
      final box = page.renderBox!;
      final center = tester.getCenter(find.byType(Editor));
      final points = oval(center, 70);
      final inner = mark(
        page,
        segment(
          center,
          center + const Offset(20, 0),
        ).map(box.globalToLocal).toList(),
      );
      final loop = mark(
        page,
        points.map(box.globalToLocal).toList(),
        tool: .ballpointPen,
      );
      page.strokes.addAll([loop, inner]);
      page.redrawStrokes();
      await tester.pump();
      final pen = editor.currentTool;
      Future<void> hold({bool touch = false}) async {
        final g = await tester.startGesture(
          points.first + const Offset(15, 0),
          kind: touch ? PointerDeviceKind.touch : PointerDeviceKind.stylus,
        );
        await g.moveBy(Offset(0, touch ? 14 : 4));
        await tester.pump(const Duration(milliseconds: 510));
        await g.up();
        await tester.pumpAndSettle();
      }

      stows.circleSelect.value = false;
      addTearDown(() {
        stows.circleSelect.value = true;
      });
      await hold();
      expect(editor.currentTool, pen);
      expect(page.strokes, hasLength(3));
      editor.undo();
      await tester.pumpAndSettle();
      stows.circleSelect.value = true;
      final finger = stows.editorFingerDrawing.value;
      addTearDown(() {
        stows.editorFingerDrawing.value = finger;
      });
      stows.editorFingerDrawing.value = true;
      await hold(touch: true);
      expect(find.byTooltip(t.editor.selectionBar.editPoints), findsNothing);
      expect(page.strokes, [inner]);
      final start = inner.firstPosition;
      final drag = await tester.startGesture(
        center,
        kind: PointerDeviceKind.stylus,
      );
      await drag.moveBy(const Offset(30, 0));
      await drag.up();
      await tester.pumpAndSettle();
      expect(inner.firstPosition.dx, greaterThan(start.dx));
      await tester.tap(find.byTooltip(t.editor.selectionBar.duplicate));
      await tester.pumpAndSettle();
      expect(page.strokes, hasLength(2));
      expect(page.strokes, isNot(contains(loop)));
      await tester.tap(find.byTooltip(t.editor.selectionBar.delete));
      await tester.pumpAndSettle();
      expect(page.strokes, [inner]);
      expect(editor.currentTool, pen);
    },
  );
  testGoldens('erase on lift, immediate writing, timed action and undo', (
    tester,
  ) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final box = page.renderBox!;
    final center = tester.getCenter(find.byType(Editor));
    final local = box.globalToLocal(center);
    final inner = mark(
      page,
      segment(local - const Offset(15, 0), local + const Offset(15, 0)),
    );
    page.insertStroke(inner);
    Future<void> draw(List<Offset> points) async {
      final g = await tester.startGesture(
        points.first,
        kind: PointerDeviceKind.stylus,
      );
      for (final p in points.skip(1)) await g.moveTo(p);
      await tester.pump();
      await g.up();
      await tester.pump();
    }

    final slash = segment(
      center - const Offset(120, 55),
      center + const Offset(120, 55),
    );
    final circle = oval(center, 75);
    stows.circleErase.value = false;
    addTearDown(() {
      stows.circleErase.value = true;
    });
    await draw(circle);
    await draw(slash);
    expect(page.strokes, hasLength(3));
    editor.undo();
    editor.undo();
    await tester.pump();
    stows.circleErase.value = true;
    await draw(circle);
    expect(page.strokes, hasLength(2));
    await tester.pump(const Duration(seconds: 8, milliseconds: 10));
    await draw(slash);
    expect(page.strokes, hasLength(3));
    editor.undo();
    editor.undo();
    await tester.pump();
    await draw(circle);
    await tester.pump(const Duration(milliseconds: 7900));
    await draw(slash);
    expect(page.strokes, isEmpty);
    final action = find.text(t.editor.toolbar.undo);
    expect(action, findsOneWidget);
    await tester.pump(const Duration(milliseconds: 180));
    await draw(segment(center, center + const Offset(45, 45)));
    expect(page.strokes, hasLength(1));
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(page.strokes, hasLength(4));
    expect(page.strokes, contains(inner));
    // The earlier boundary and the long slash are outside this smaller loop.
    await draw(oval(center, 63));
    await draw(slash);
    expect(page.strokes, hasLength(2));
    await tester.pump(const Duration(milliseconds: 4001));
    expect(action, findsNothing);
    editor.undo();
    await tester.pump();
    expect(page.strokes, hasLength(6));
    editor.redo();
    await tester.pump();
    expect(page.strokes, hasLength(2));
  });
}

Future<EditorState> open(WidgetTester tester) async {
  setupMockPathProvider();
  setupMockPrinting();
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
  expect(stows.circleSelect.value && stows.circleErase.value, isTrue);
  await tester.pumpAndSettle();
  return editor;
}
