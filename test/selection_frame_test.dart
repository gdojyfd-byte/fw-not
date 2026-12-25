import 'dart:math';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/hold_geometry.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/data/tools/selection_transform.dart';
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
  testGoldens('all handles, move, undo and redo', (tester) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final screen = tester.getCenter(find.byType(Editor));
    final box = page.renderBox!;
    final center = box.globalToLocal(screen);
    final ink = mark(page, [
      center - const Offset(32, 14),
      center + const Offset(32, 14),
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
}
