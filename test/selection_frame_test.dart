import 'dart:math';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_circle_stroke.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/editor/selection_frame.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/editor/selection_image.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/hold_geometry.dart';
import 'package:saber/data/tools/ink_pattern.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/data/tools/selection_transform.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'planet_lasso_test.dart' show mark, open;

void main() {
  setUpAll(FlavorConfig.setup);
  test('rotated and stretched shapes retain editable anchors on disk', () {
    final page = EditorPage();
    final transform = SelectionTransform(
      Offset.zero,
      dx: 2,
      dy: .7,
      angle: pi / 4,
    );
    expect(SelectionTransform.snap(pi / 4 + .03), pi / 4);
    for (final geometry in [
      HoldGeometry(
        .ellipse,
        [const Offset(42, 51)],
        radii: const Offset(30, 12),
        rotation: .3,
      ),
      HoldGeometry(.triangle, [
        Offset.zero,
        const Offset(20, 50),
        const Offset(70, 0),
      ]),
    ]) {
      final ink = mark(page, [])..setGeometry(transform.geometry(geometry));
      final saved = Stroke.fromJson(
        ink.toJson(),
        fileVersion: 13,
        pageIndex: 0,
        page: page,
      );
      expect(saved.editableGeometry?.kind, geometry.kind);
    }
  });
  test('rectangle and freehand respect filters, locks and both rules', () {
    final page = EditorPage(), select = Select.currentSelect;
    final inside = mark(page, [const Offset(30, 40), const Offset(60, 60)]);
    final locked = mark(page, [const Offset(40, 30), const Offset(60, 40)])
      ..locked = true;
    final tip = mark(page, [const Offset(90, 70), const Offset(160, 70)]);
    final pencil = mark(page, [
      const Offset(50, 60),
      const Offset(62, 60),
    ], tool: .pencil);
    final shape = mark(page, [])
      ..setGeometry(
        HoldGeometry(.line, [const Offset(25, 25), const Offset(50, 25)]),
      );
    for (final rect in [false, true]) {
      for (final touch in [false, true]) {
        select.onDragStart(Offset.zero, 0, rectangle: rect);
        if (!rect) select.onDragUpdate(const Offset(0, 100));
        select.onDragUpdate(const Offset(100, 100));
        if (!rect) select.onDragUpdate(const Offset(100, 0));
        select.onDragEnd(
          [inside, locked, tip, pencil, shape],
          [],
          touch: touch,
          filter: const LassoFilter(types: 1),
        );
        expect(select.selectResult.strokes, [inside, if (touch) tip]);
        final result = Select.inside(
          select.selectResult.path,
          0,
          [inside, locked, pencil, shape],
          [],
          filter: const LassoFilter(types: 9, includeLocked: true),
        );
        expect(result.strokes, [inside, locked, shape]);
        expect(result.locked, isTrue);
        select.unselect();
      }
    }
  });
  test(
    'each corner projects onto its diagonal and fixes the opposite corner',
    () {
      const ink = Rect.fromLTWH(10, 20, 240, 60);
      for (final x in [-1.0, 1.0]) {
        for (final y in [-1.0, 1.0]) {
          final direction = Offset(x, y);
          final diagonal = Offset(ink.width * x, ink.height * y);
          final stationary = ink.center - diagonal / 2;
          final transform = SelectionTransform.resize(
            ink,
            direction,
            diagonal * .5 + Offset(-diagonal.dy, diagonal.dx),
          );
          expect(transform.map(stationary), stationary);
          expect([
            transform.dx,
            transform.dy,
            transform.widthScale,
          ], everyElement(1.5));
        }
      }
      final edge = SelectionTransform.resize(
        ink,
        const Offset(0, -1),
        const Offset(80, -30),
      );
      expect([edge.dx, edge.dy, edge.widthScale], [1, 1.5, 1]);
    },
  );

  testGoldens('corner width survives undo, redo and note reload', (
    tester,
  ) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final box = page.renderBox!;
    final center = tester.getCenter(find.byType(Editor));
    final ink = mark(page, [
      box.globalToLocal(center - const Offset(55, 45)),
      box.globalToLocal(center + const Offset(55, 45)),
    ]);
    page.strokes.add(ink);
    final select = Select.currentSelect;
    editor.currentTool = select;
    select.selectResult = SelectResult(
      pageIndex: 0,
      pageIndexStart: 0,
      strokes: [ink],
      images: [],
      path: Path()..addRect(ink.sampleBounds),
    );
    select.doneSelecting = true;
    tester.element(find.byType(Editor)).markNeedsBuild();
    await tester.pumpAndSettle();
    final original = ink.options.size;
    final handle = find.byKey(ValueKey('selection-${Alignment.bottomRight}'));
    final guide = find.byKey(const ValueKey('selection-diagonal'));
    final g = await tester.startGesture(
      tester.getCenter(handle),
      kind: .stylus,
    );
    final bounds = select.selectResult.bounds;
    await g.moveBy(
      (box.localToGlobal(bounds.bottomRight) -
              box.localToGlobal(bounds.topLeft)) *
          .5,
    );
    await tester.pump();
    expect(guide, findsOneWidget);
    await g.up();
    await tester.pumpAndSettle();
    expect(guide, findsNothing);
    expect(ink.options.size, closeTo(original * 1.5, .001));
    editor.undo();
    expect(ink.options.size, original);
    editor.redo();
    expect(ink.options.size, closeTo(original * 1.5, .001));
    final (bytes, _) = editor.coreInfo.saveToBinary(currentPageIndex: 0);
    final reopened = await EditorCoreInfo.loadFromFileContents(
      bsonBytes: bytes,
      path: 'selection',
      onlyFirstPage: false,
    );
    expect(reopened.pages.first.strokes.single.options.size, ink.options.size);
    reopened.dispose();
  });
  test(
    'stretching a shape pen circle changes one axis and restores the circle',
    () {
      final page = EditorPage();
      final circle = CircleStroke(
        color: Colors.black,
        pressureEnabled: false,
        options: StrokeOptions(size: 4),
        pageIndex: 0,
        page: page,
        toolId: .shapePen,
        center: const Offset(60, 60),
        radius: 50,
      );
      final original = SelectionSnapshot(
        SelectResult(
          pageIndex: 0,
          pageIndexStart: 0,
          strokes: [circle],
          images: [],
          path: Path(),
        ),
      );
      original.apply(SelectionTransform(Offset.zero, dx: 2));
      expect(circle.options.size, 4);
      expect(circle.geometry!.radii, const Offset(100, 50));
      final saved = Stroke.fromJson(
        circle.toJson(),
        fileVersion: 13,
        pageIndex: 0,
        page: page,
      );
      expect(saved.geometry!.radii, const Offset(100, 50));
      original.restore();
      expect(circle.toJson()['shape'], 'circle');
      expect(circle.radius, 50);
    },
  );
  testGoldens('all handles, move, undo and redo', (tester) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final screen = tester.getCenter(find.byType(Editor));
    final box = page.renderBox!;
    final ink = mark(page, [
      box.globalToLocal(screen - const Offset(85, 75)),
      box.globalToLocal(screen + const Offset(85, 75)),
    ]);
    page.strokes.add(ink);
    final select = Select.currentSelect;
    editor.currentTool = select;
    select.selectResult = SelectResult(
      pageIndex: 0,
      pageIndexStart: 0,
      strokes: [ink],
      images: [],
      path: Path()..addRect(ink.sampleBounds),
    );
    select.doneSelecting = true;
    tester.element(find.byType(Editor)).markNeedsBuild();
    await tester.pumpAndSettle();
    final kinds = [
      PointerDeviceKind.mouse,
      PointerDeviceKind.touch,
      PointerDeviceKind.stylus,
    ];
    final first = ink.firstPosition;
    var n = 0;
    for (final h in [
      null,
      Alignment.topLeft,
      Alignment.topCenter,
      Alignment.topRight,
      Alignment.centerLeft,
      Alignment.centerRight,
      Alignment.bottomLeft,
      Alignment.bottomCenter,
      Alignment.bottomRight,
      const Alignment(0, -2),
    ]) {
      final f = find.byKey(ValueKey('selection-$h'));
      if (h != null) expect(tester.getSize(f), const Size.square(44));
      final g = await tester.startGesture(
        tester.getCenter(f),
        kind: kinds[n++ % 3],
      );
      for (var i = 0; i < 3; i++) {
        await g.moveBy(const Offset(4, 3));
        await tester.pump();
      }
      await g.up();
      await tester.pumpAndSettle();
    }
    final last = ink.firstPosition;
    expect(last, isNot(first));
    for (var i = 0; i < n; i++) {
      editor.undo();
    }
    expect(ink.firstPosition, first);
    for (var i = 0; i < n; i++) {
      editor.redo();
    }
    expect(ink.firstPosition, last);
  });
  testGoldens('tiny ink keeps four handles and a draggable center', (
    tester,
  ) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final box = page.renderBox!;
    final center = box.globalToLocal(tester.getCenter(find.byType(Editor)));
    final stroke = mark(page, [center, center + const Offset(2, 2)]);
    page.strokes.add(stroke);
    final select = Select.currentSelect;
    editor.currentTool = select;
    select.selectResult = SelectResult(
      pageIndex: 0,
      pageIndexStart: 0,
      strokes: [stroke],
      images: [],
      path: Path()..addRect(stroke.sampleBounds),
    );
    select.doneSelecting = true;
    tester.element(find.byType(Editor)).markNeedsBuild();
    await tester.pumpAndSettle();
    final frame = find.byKey(const ValueKey('selection-null'));
    expect(tester.getSize(frame).longestSide, lessThan(30));
    expect(
      find.byKey(ValueKey('selection-${Alignment.topCenter}')),
      findsNothing,
    );
    final corner = find.byKey(ValueKey('selection-${Alignment.topLeft}'));
    expect(tester.getSize(corner), const Size.square(44));
    final first = box.localToGlobal(stroke.firstPosition);
    final gesture = await tester.startGesture(
      tester.getCenter(frame),
      kind: .stylus,
    );
    await gesture.moveBy(const Offset(36, 0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 110));
    expect(
      find.byTooltip(t.editor.fwSelection.more).hitTestable(),
      findsNothing,
    );
    await gesture.up();
    await tester.pumpAndSettle();
    expect(
      find.byTooltip(t.editor.fwSelection.more).hitTestable(),
      findsOneWidget,
    );
    expect(
      box.localToGlobal(stroke.firstPosition).dx,
      closeTo(first.dx + 36, .01),
    );
    final initial = tester.getSize(frame);
    await tester.dragFrom(tester.getCenter(corner), const Offset(-15, -15));
    await tester.pumpAndSettle();
    expect(tester.getSize(frame).width, greaterThan(initial.width));
    final viewport =
        tester.widget<SelectionFrame>(find.byType(SelectionFrame)).viewport
            as TransformationController;
    final more = find.byTooltip(t.editor.fwSelection.more);
    for (final zoom in [false, true]) {
      final old = tester.getCenter(more);
      for (var step = 0; step < 4; step++) {
        final next = viewport.value.clone();
        if (zoom) {
          next.scaleByDouble(1.02, 1.02, 1, 1);
        } else {
          next.translateByDouble(0, -10, 0, 1);
        }
        viewport.value = next;
        await tester.pump(const Duration(milliseconds: 40));
        expect(more.hitTestable(), findsNothing);
      }
      await tester.pumpAndSettle();
      expect(more.hitTestable(), findsOneWidget);
      expect(tester.getCenter(more), isNot(old));
    }
    await tester.pump(
      const Duration(seconds: 5),
    ); // Expire the canvas HUD timer.
  });

  testGoldens('a selection larger than the viewport can move and resize', (
    tester,
  ) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first,
        box = editor.coreInfo.pages.first.renderBox!;
    final screen = tester.getRect(find.byType(Editor)).inflate(200);
    final stroke = mark(page, [
      box.globalToLocal(screen.topLeft),
      box.globalToLocal(screen.bottomRight),
    ]);
    page.strokes.add(stroke);
    final select = Select.currentSelect;
    editor.currentTool = select;
    select.selectResult = SelectResult(
      pageIndex: 0,
      pageIndexStart: 0,
      strokes: [stroke],
      images: [],
      path: Path()..addRect(stroke.sampleBounds),
    );
    select.doneSelecting = true;
    tester.element(find.byType(Editor)).markNeedsBuild();
    await tester.pumpAndSettle();
    final start = box.localToGlobal(stroke.firstPosition);
    await tester.drag(
      find.byKey(const ValueKey('selection-null')),
      const Offset(26, 0),
    );
    await tester.pumpAndSettle();
    expect(
      box.localToGlobal(stroke.firstPosition).dx,
      closeTo(start.dx + 26, .01),
    );
    final width = stroke.sampleBounds.width;
    await tester.drag(
      find.byKey(ValueKey('selection-${Alignment.bottomRight}')),
      const Offset(-40, -40),
    );
    await tester.pumpAndSettle();
    expect(stroke.sampleBounds.width, lessThan(width));
  });
  testGoldens('menu grouping, order, lock, clipboard and history', (
    tester,
  ) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final box = page.renderBox!;
    final center = box.globalToLocal(tester.getCenter(find.byType(Editor)));
    Stroke line(double y) =>
        mark(page, [center + Offset(-32, y), center + Offset(32, y)]);
    final a = line(0)..pattern = .dotted;
    final b = line(14)..pattern = .mixed;
    final other = line(50);
    page.strokes.addAll([a, b, other]);
    editor.currentTool = Select.currentSelect;
    final select = Select.currentSelect;
    select.selectResult = SelectResult(
      pageIndex: 0,
      pageIndexStart: 0,
      strokes: [a, b],
      images: [],
      path: Path()..addRect(a.sampleBounds.inflate(10)),
    );
    select.doneSelecting = true;
    tester.element(find.byType(Editor)).markNeedsBuild();
    await tester.pumpAndSettle();
    final l = t.editor.fwSelection;
    Future<void> more(String label) async {
      await tester.tap(find.byTooltip(l.more));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byTooltip(l.more));
    await tester.pumpAndSettle();
    expect(find.text(t.editor.toolbar.lassoTouch), findsNothing);
    expect(find.text(t.editor.toolbar.lassoInside), findsNothing);
    expect(find.text(l.ratio), findsNothing);
    final outside = await tester.startGesture(
      tester.getCenter(find.byType(Editor)),
      kind: .stylus,
    );
    await outside.moveBy(const Offset(30, 0));
    await outside.up();
    await tester.pumpAndSettle();
    expect(find.text(l.group), findsNothing);
    expect(select.doneSelecting, isTrue);
    expect(page.strokes, [a, b, other]);
    expect(editor.history.canUndo, isFalse);
    await more(l.group);
    expect(a.groupId, isNotNull);
    expect(b.groupId, a.groupId);
    await more(l.front);
    expect(page.strokes, [other, a, b]);
    final reload = EditorPage(
      strokes: [
        for (final ink in page.strokes.reversed)
          Stroke.fromJson(
            ink.toJson(),
            fileVersion: 13,
            pageIndex: 0,
            page: page,
          ),
      ],
    )..sortStrokes();
    expect(reload.strokes.first.layer, 1);
    expect(reload.strokes.last.groupId, a.groupId);
    await more(l.lock);
    expect(a.locked && b.locked, isTrue);
    expect(
      Eraser(size: 60).checkForOverlappingStrokes(center, [a, b]),
      isEmpty,
    );
    await tester.tap(find.text(l.unlock));
    await tester.pumpAndSettle();
    expect(a.locked, isFalse);
    await more(l.copy);
    await editor.paste();
    await tester.pumpAndSettle();
    expect(page.strokes.length, 5);
    expect(page.strokes.last.groupId, isNot(a.groupId));
    expect(page.strokes.skip(3).map((s) => s.pattern), [
      InkPattern.dotted,
      InkPattern.mixed,
    ]);
    editor.undo();
    expect(page.strokes.length, 3);
    editor.undo();
    expect(a.locked, isTrue);
    editor.undo();
    expect(a.locked, isFalse);
    editor.undo();
    expect(page.strokes, [a, b, other]);
    editor.undo();
    expect(a.groupId, isNull);
    await tester.pumpAndSettle();
    editor.cancelAutosaveAndMarkSaved();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    final next = await open(tester);
    final blank = tester.getCenter(find.byType(Editor));
    final hold = await tester.startGesture(blank, kind: .stylus);
    await tester.pump(const Duration(milliseconds: 550));
    await hold.up();
    await tester.pumpAndSettle();
    expect(next.coreInfo.pages.first.strokes, isEmpty);
    final paste = MaterialLocalizations.of(tester.element(find.byType(Editor)))
        .pasteButtonLabel;
    await tester.tap(find.text(paste));
    await tester.pumpAndSettle();
    expect(next.coreInfo.pages.first.strokes, hasLength(2));
    expect(next.coreInfo.pages.first.strokes.first.groupId, isNotNull);
    final pasted = next.coreInfo.pages.first.strokes;
    expect(pasted.map((s) => s.pattern), [InkPattern.dotted, InkPattern.mixed]);
    await more(l.cut);
    expect(pasted, isEmpty);
    await next.paste();
    await tester.pumpAndSettle();
    expect(pasted.map((s) => s.pattern), [InkPattern.dotted, InkPattern.mixed]);
    next.undo();
    expect(pasted, isEmpty);
    next.undo();
    expect(pasted.map((s) => s.pattern), [InkPattern.dotted, InkPattern.mixed]);
    next.undo();
    await tester.pumpAndSettle();
    expect(next.coreInfo.pages.first.strokes, isEmpty);
  });
  testGoldens(
    'capture retains ink and offers a clipped PNG instead of selecting',
    (tester) async {
      final editor = await open(tester);
      final page = editor.coreInfo.pages.first;
      final box = page.renderBox!;
      final center = tester.getCenter(find.byType(Editor));
      final local = box.globalToLocal(center);
      final ink = mark(page, [local, local + const Offset(6, 6)]);
      page.strokes.add(ink);
      editor.currentTool = Select.currentSelect;
      Select.currentSelect.unselect();
      stows.lassoCapture.value = true;
      stows.lassoRect.value = true;
      addTearDown(() {
        stows.lassoCapture.value = false;
        stows.lassoRect.value = false;
      });
      tester.element(find.byType(Editor)).markNeedsBuild();
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(
        center - const Offset(60, 60),
        kind: .stylus,
      );
      await drag.moveTo(center + const Offset(60, 60));
      await drag.up();
      await tester.pumpAndSettle();
      expect(find.text(t.editor.fwSelection.share), findsOneWidget);
      expect(Select.currentSelect.doneSelecting, isFalse);
      expect(page.strokes, [ink]);
      final bytes = await tester.runAsync(
        () => selectionImage(
          editor.coreInfo,
          0,
          Path()..addOval(Rect.fromCircle(center: local, radius: 24)),
        ),
      );
      expect(bytes!.take(4), [137, 80, 78, 71]);
    },
  );
}
