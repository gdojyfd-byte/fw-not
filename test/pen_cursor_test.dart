import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/editor/pen_cursor_region.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pen_cursor.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/shape_pen.dart';

void main() {
  setUpAll(FlavorConfig.setup);
  test('cursor sizes and persisted limits', () {
    const settings = PenCursor();
    expect(settings.diameter(5, 2), 10);
    expect(settings.diameter(1, .1), 3);
    expect(settings.copyWith(fixed: true, pixels: 2).diameter(40, 3), 3);
    final saved = settings.copyWith(
      fixed: true,
      pixels: 27,
      opacity: .5,
      useInk: true,
      factor: 2,
    );
    final restored = PenCursor.fromJson(saved.toJson());
    expect(restored.diameter(1, 4), 27);
    expect(restored.opacity, .5);
    expect(restored.useInk, isTrue);
    expect(restored.copyWith(fixed: false).diameter(10, 1), 20);
  });

  testWidgets(
    'mouse and hovering stylus track ink without rebuilding the page',
    (tester) async {
      var builds = 0, downs = 0;
      final cursor = find.byKey(const ValueKey('pen-tip'));
      TipPainter painter() =>
          tester.widget<CustomPaint>(cursor).painter! as TipPainter;
      Future<void> show(Pen? pen) async {
        await tester.pumpWidget(
          MaterialApp(
            home: PenCursorRegion(
              pen: pen,
              scaleAt: (p) => p.dx > 400 ? null : 2,
              child: Builder(
                builder: (_) {
                  builds++;
                  return Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: (_) => downs++,
                    child: const SizedBox.expand(),
                  );
                },
              ),
            ),
          ),
        );
      }

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(600, 140));
      for (final pen in [
        Pen.fountainPen(),
        Pen.ballpointPen(),
        ShapePen(),
        Pencil(),
        Highlighter(),
      ]) {
        await show(pen);
        final count = builds;
        await mouse.moveTo(const Offset(130, 180));
        await tester.pump();
        expect(cursor, findsOneWidget);
        expect(painter().diameter, pen.options.size * 2);
        expect(painter().centre, const Offset(130, 180));
        await mouse.down(const Offset(130, 180));
        await mouse.moveTo(const Offset(170, 175));
        await tester.pump();
        expect(painter().centre, const Offset(170, 175));
        await mouse.up();
        await mouse.moveTo(const Offset(530, 155));
        await tester.pump();
        expect(cursor, findsNothing);
        expect(builds, count);
      }
      expect(downs, 5);
      await mouse.removePointer();
      final stylus = await tester.createGesture(kind: PointerDeviceKind.stylus);
      await stylus.addPointer(location: const Offset(500, 100));
      await stylus.moveTo(const Offset(100, 100));
      await tester.pump();
      expect(cursor, findsOneWidget);
      await stylus.down(const Offset(120, 110));
      final touch = await tester.startGesture(const Offset(15, 15));
      await tester.pump();
      expect(painter().centre, const Offset(120, 110));
      await touch.up();
      await stylus.up();
      await stylus.removePointer();
      await tester.tapAt(const Offset(180, 150));
      await tester.pump();
      expect(cursor, findsNothing);
      await show(null);
      final other = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await other.addPointer(location: const Offset(500, 100));
      await other.moveTo(const Offset(200, 200));
      await tester.pump();
      expect(cursor, findsNothing);
      final pen = Pen.fountainPen();
      await show(pen);
      final pref = stows.penCursors[pen.toolId]!;
      pref.value = const PenCursor(enabled: false);
      await other.moveTo(const Offset(190, 200));
      await tester.pump();
      expect(cursor, findsNothing);
      pref.value = const PenCursor();
      await other.removePointer();
    },
  );
}
