import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/pages/editor/editor.dart';

import 'planet_lasso_test.dart' show open;

/// Send the last sample only in PointerUp. TestGesture.moveTo followed by
/// up() at the same point would conceal a lost lift coordinate.
class _Stylus {
  new(this.tester) : center = tester.getCenter(find.byType(Editor));
  final WidgetTester tester;
  final Offset center;
  var pointer = 0, micros = 1000000;

  Future<void> stroke(List<Offset> points, int duration, {int? hz}) async {
    pointer++;
    Duration time(int i) => Duration(
      microseconds:
          micros +
          (i == points.length - 1
              ? duration
              : hz == null
              ? (duration * i / (points.length - 1)).round()
              : (i * Duration.microsecondsPerSecond / hz).round()),
    );
    await tester.sendEventToBinding(
      PointerDownEvent(
        kind: .stylus,
        pointer: pointer,
        position: center + points.first,
        timeStamp: time(0),
      ),
    );
    for (var i = 1; i < points.length - 1; i++) {
      await tester.sendEventToBinding(
        PointerMoveEvent(
          kind: .stylus,
          pointer: pointer,
          position: center + points[i],
          delta: points[i] - points[i - 1],
          timeStamp: time(i),
        ),
      );
    }
    await tester.sendEventToBinding(
      PointerUpEvent(
        kind: .stylus,
        pointer: pointer,
        position: center + points.last,
        timeStamp: time(points.length - 1),
      ),
    );
    micros += duration + 1000;
  }

  Future<void> ring() async {
    await stroke(const [Offset(-14, 7), Offset.zero, Offset(14, 7)], 20000);
    // 14 sample intervals at 120 Hz, with a deliberate 15 degree opening.
    await stroke([
      for (var i = 0; i <= 14; i++)
        Offset.fromDirection(i * 345 * pi / (14 * 180), 72),
    ], 116667);
  }
}

void main() {
  setUpAll(FlavorConfig.setup);
  for (final speed in [1000, 3000, 6000, 10000]) {
    testGoldens('fast slashes at $speed logical px/s in the editor', (
      tester,
    ) async {
      final editor = await open(tester);
      final page = editor.coreInfo.pages.first;
      final pen = _Stylus(tester);
      var attempts = 0;
      for (final hz in [60, 120, 240]) {
        for (var direction = 0; direction < 8; direction++) {
          final axis = Offset.fromDirection(direction * pi / 4);
          final normal = Offset(-axis.dy, axis.dx);
          for (final spec in [
            (102.0, 102.0, 0.0),
            (102.0, 67.0, 0.0),
            (102.0, 60.0, 0.0),
            (67.0, 102.0, 0.0),
            (60.0, 102.0, 0.0),
            (102.0, 102.0, 20.0),
          ]) {
            await pen.ring();
            expect(page.strokes, hasLength(2));
            final length = spec.$1 + spec.$2, seconds = length / speed;
            Offset sample(double u) =>
                axis * (length * u - spec.$1) +
                normal * (spec.$3 * 4 * u * (1 - u));
            final points = [
              for (var i = 0; i < hz * seconds; i++) sample(i / (hz * seconds)),
              sample(1),
            ];
            await pen.stroke(points, (seconds * 1e6).round(), hz: hz);
            expect(
              page.strokes,
              isEmpty,
              reason:
                  'speed=$speed hz=$hz direction=$direction end/bow=$spec samples=${points.length}',
            );
            attempts++;
          }
        }
        await tester.pump();
      }
      expect(attempts, 144);
      await tester.pumpAndSettle();
    });
  }

  testGoldens(
    'fast cuts respect frames, the speed cap and the original undo window',
    (tester) async {
      final editor = await open(tester);
      final page = editor.coreInfo.pages.first;
      final pen = _Stylus(tester);
      await pen.stroke([
        for (var i = 0; i <= 16; i++) Offset.fromDirection(i * pi / 8, 72),
      ], 133333);
      await pen.stroke([Offset.zero, Offset.zero], 10000);
      await pen.stroke(const [Offset(-106, 0), Offset(106, 0)], 21200);
      expect(page.strokes, hasLength(3));
      for (var i = 0; i < 3; i++) editor.undo();
      await pen.ring();
      editor.undo();
      editor.redo();
      await pen.stroke(const [Offset(-106, 0), Offset(48, 0)], 15400);
      expect(page.strokes, isEmpty);
      await pen.ring();
      await tester.pump(const Duration(seconds: 7));
      editor.undo();
      editor.redo();
      await tester.pump(const Duration(seconds: 1, milliseconds: 1));
      await pen.stroke(const [Offset(-106, 0), Offset(106, 0)], 21200);
      expect(page.strokes, hasLength(3));
      await tester.pumpAndSettle();
    },
  );
  testGoldens('two and three samples preserve endpoints, undo and redo erase', (
    tester,
  ) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final pen = _Stylus(tester);
    Offset screen(Offset p) => page.renderBox!.localToGlobal(p) - pen.center;
    for (final n in [2, 3]) {
      const start = Offset(-110, 0), end = Offset(110, 0);
      final points = [start, if (n == 3) Offset.zero, end];
      await pen.stroke(points, 22000);
      final letter = page.strokes.single;
      expect((screen(letter.firstPosition) - start).distance, lessThan(.01));
      expect((screen(letter.lastPosition) - end).distance, lessThan(.01));
      editor.undo();
      await pen.ring();
      final originals = [...page.strokes];
      await pen.stroke(points, 22000);
      expect(page.strokes, isEmpty);
      editor.undo();
      expect(page.strokes, hasLength(3));
      expect(page.strokes, containsAll(originals));
      final slash = page.strokes.singleWhere((s) => !originals.contains(s));
      expect((screen(slash.firstPosition) - start).distance, lessThan(.01));
      expect((screen(slash.lastPosition) - end).distance, lessThan(.01));
      editor.redo();
      expect(page.strokes, isEmpty);
    }
    await tester.pumpAndSettle();
  });

  testGoldens(
    'slow near miss, fast letters, formula bars and rim grazes stay ink',
    (tester) async {
      final editor = await open(tester);
      final page = editor.coreInfo.pages.first;
      final pen = _Stylus(tester);
      for (final (points, us) in <(List<Offset>, int)>[
        ([const Offset(-105, 0), const Offset(65, 0)], 500000),
        ([const Offset(-105, 0), const Offset(46, 0)], 15100),
        ([const Offset(-105, 66), const Offset(105, 66)], 21000),
        ([const Offset(-65, 0), const Offset(65, 0)], 13000),
        ([const Offset(-20, -5), const Offset(20, -5)], 5000),
        ([const Offset(-15, -36), const Offset(12, -36)], 4000),
        (
          [const Offset(-32, 24), const Offset(0, -35), const Offset(32, 24)],
          16000,
        ),
        (
          [
            const Offset(-13, 25),
            const Offset(0, -24),
            const Offset(12, 23),
            const Offset(20, 14),
          ],
          13000,
        ),
        (
          [const Offset(-92, 0), const Offset(0, 47), const Offset(92, 0)],
          21000,
        ),
      ]) {
        await pen.ring();
        final originals = [...page.strokes];
        await pen.stroke(points, us);
        expect(page.strokes, hasLength(3), reason: '$points');
        expect(page.strokes, containsAll(originals));
        for (var i = 0; i < 3; i++) editor.undo();
      }
      await tester.pumpAndSettle();
    },
  );
}
