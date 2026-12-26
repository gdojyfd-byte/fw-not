import 'dart:convert';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/drawing_recorder.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/stroke_properties.dart';

void main() {
  setUpAll(() {
    FlavorConfig.setup();
    StrokeOptionsExtension.setDefaults();
  });
  setUp(() {
    final saved = stows.fluidWriting.value;
    addTearDown(() {
      Pen.currentStroke = null;
      stows.fluidWriting.value = saved;
    });
  });

  Stroke draw(Pen pen, {bool stylus = true, bool bend = false}) {
    pen.onDragStart(
      Offset.zero,
      EditorPage(),
      0,
      null,
      time: Duration.zero,
      stylus: stylus,
    );
    for (var i = 1; i <= 12; i++) {
      pen.onDragUpdate(
        Offset(i * .75, bend && i.isOdd ? .2 : 0),
        null,
        Duration(milliseconds: i ~/ 2),
      );
    }
    return Pen.currentStroke!;
  }

  test('pressureless stylus keeps fine samples and raw gesture order', () {
    expect(stows.fluidWriting.value, isTrue);
    final pen = Pen.fountainPen();
    final ink = draw(pen, bend: true);
    expect(ink.dynamics!.raw, [
      for (var i = 0; i <= 12; i++) Offset(i * .75, i.isOdd ? .2 : 0),
    ]);
    expect(ink.points, hasLength(13));
    expect(ink.points.every((p) => p.pressure!.isFinite), isTrue);
    final before = ink.highQualityPolygon;
    expect(pen.onDragEnd()!.highQualityPolygon, before);
  });

  test(
    'dense straight runs compact but a reversal keeps its turning point',
    () {
      final pen = Pen.fountainPen();
      final ink = draw(pen);
      expect(ink.points, hasLength(7));
      pen.onDragUpdate(const Offset(9.75, 0), null);
      pen.onDragUpdate(const Offset(9.25, 0), null);
      expect(ink.points, hasLength(9));
      expect(ink.points.last.dx, 9.25);
      pen.onDragEnd();
    },
  );

  test('disabled and non-stylus paths keep the original spacing and tip', () {
    for (final enabled in [false, true]) {
      stows.fluidWriting.value = enabled;
      final pen = Pen.fountainPen();
      final ink = draw(pen, stylus: !enabled);
      expect(ink.points.map((p) => p.dx), [0, 1.5, 3, 4.5, 6, 7.5, 9]);
      pen.onDragEnd();
      final ball = Pen.ballpointPen();
      final line = draw(ball, stylus: !enabled);
      expect(line.options.isComplete, isFalse);
      expect(
        getStrokePoints(line.points, options: line.options).last.point.dx,
        lessThan(9),
      );
      ball.onDragEnd();
    }
  });

  test('ballpoint paints the final tip and saves only supplied points', () {
    final pen = Pen.ballpointPen();
    final ink = draw(pen);
    final recorder = PictureRecorder();
    ink.paintLive(Canvas(recorder), Paint());
    recorder.endRecording().dispose();
    final live = ink.highQualityPolygon;
    expect(getStrokePoints(ink.points, options: ink.options).last.point.dx, 9);
    final saved = pen.onDragEnd()!;
    expect(saved.highQualityPolygon, live);
    final json = saved.toJson();
    expect(json['p'], hasLength(13));
    final restored = Stroke.fromJson(
      json,
      fileVersion: 13,
      pageIndex: 0,
      page: EditorPage(),
    );
    expect(restored.points.map((p) => p.dx), [
      for (var i = 0; i <= 12; i++) i * .75,
    ]);
    expect(restored.points.every((p) => p.dy == 0), isTrue);
  });

  test('input trace keeps equal timestamps, order and pressure', () {
    final trace = DrawingRecorder()..enabled.value = true;
    trace.start(Offset.zero, const Duration(milliseconds: 3), null);
    trace.add(const Offset(1, 2), const Duration(milliseconds: 3), .2);
    trace.add(const Offset(3, 1), const Duration(microseconds: 4200), .8);
    trace.complete();
    expect(jsonDecode(utf8.decode(trace.exportJson()))['strokes'].single, [
      [0, 0, 0, null],
      [1, 2, 0, .2],
      [3, 1, 1200, .8],
    ]);
  });
}
