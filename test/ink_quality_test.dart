import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/pen_feel.dart';
import 'package:saber/data/tools/stroke_properties.dart';

const inputs = [
  (hz: 125, speed: 420, mouse: true),
  (hz: 500, speed: 420, mouse: true),
  (hz: 240, speed: 420, mouse: false),
  (hz: 240, speed: 110, mouse: false),
];
typedef Input = ({int hz, int speed, bool mouse});

List<Stroke> replay(Input input, PenFeel? feel) {
  final paths = [
    ui.Path()
      ..moveTo(51, 11)
      ..lineTo(15, 71)
      ..lineTo(76, 70),
    ui.Path()
      ..moveTo(61, 38)
      ..lineTo(57, 96),
    ui.Path()
      ..moveTo(174, 54)
      ..cubicTo(141, 15, 102, 96, 133, 94)
      ..cubicTo(158, 91, 173, 54, 176, 46)
      ..cubicTo(169, 71, 162, 99, 192, 86),
    ui.Path()
      ..moveTo(226, 92)
      ..cubicTo(236, 60, 251, -4, 245, 7)
      ..cubicTo(231, 26, 227, 117, 264, 90)
      ..cubicTo(305, 52, 254, 22, 231, 73),
    ui.Path()
      ..moveTo(375, 53)
      ..cubicTo(355, 27, 307, 87, 339, 95)
      ..quadraticBezierTo(353, 99, 385, 80),
  ];
  return paths.map((path) {
    final metric = path.computeMetrics().first;
    final count = (metric.length * input.hz / input.speed).ceil();
    final stroke = Stroke(
      color: const ui.Color(0xff142d4b),
      pressureEnabled: true,
      options: StrokeOptions(size: 5),
      pageIndex: 0,
      page: EditorPage(),
      toolId: .fountainPen,
    );
    if (feel != null) stroke.dynamics = InkDynamics(feel, true, 1);
    for (var i = 0; i <= count; i++) {
      final t = i / input.hz;
      final phase = 2 * pi * t;
      final position =
          metric.getTangentForOffset(metric.length * i / count)!.position +
          Offset(
            .65 * sin(9 * phase) + .25 * cos(13 * phase),
            .7 * cos(11 * phase) + .28 * sin(14 * phase),
          );
      final sample = input.mouse
          ? Offset(position.dx.roundToDouble(), position.dy.roundToDouble())
          : position;
      stroke.addSample(
        sample,
        input.mouse ? null : .5 + .09 * sin(phase * 3),
        Duration(microseconds: (t * 1e6).round()),
      );
    }
    stroke.options.isComplete = true;
    return stroke;
  }).toList();
}

// RMS distance from the midpoint of neighbours 2 logical pixels either side.
// Equal arc spacing prevents high event rates from diluting the score.
double roughness(List<Stroke> strokes) {
  var sum = 0.0, n = 0;
  for (final stroke in strokes) {
    final points = getStrokePoints(stroke.points, options: stroke.options);
    final path = ui.Path()
      ..addPolygon(points.map((s) => s.point).toList(), false);
    final metric = path.computeMetrics().first;
    Offset at(double x) => metric.getTangentForOffset(x)!.position;
    for (var x = 2.0; x <= metric.length - 2; x += 1) {
      sum += (at(x) - (at(x - 2) + at(x + 2)) / 2).distanceSquared;
      n++;
    }
    expect(stroke.highQualityPath.getBounds().isEmpty, isFalse);
  }
  return sqrt(sum / n);
}

void main() {
  setUpAll(() {
    StrokeOptionsExtension.setDefaults();
    FlavorConfig.setup();
  });
  test('stability keeps raw input at zero and smooths dense mouse input', () {
    const input = (hz: 1000, speed: 420, mouse: true);
    final raw = replay(input, PenFeel.fountain.adjust(stability: 0));
    final normal = replay(input, PenFeel.fountain);
    final strong = replay(input, PenFeel.fountain.adjust(stability: 1));
    for (final (i, stroke) in replay(input, null).indexed) {
      expect(
        raw[i].positions.map((p) => (p.dx, p.dy)),
        stroke.positions.map((p) => (p.dx, p.dy)),
      );
      expect(normal[i].length, lessThan(stroke.length));
      expect((normal[i].points.last - stroke.points.last).distance, 0);
    }
    expect(roughness(normal), lessThan(roughness(raw)));
    expect(roughness([strong.last]), lessThan(roughness([normal.last])));
    expect(
      roughness(normal),
      closeTo(roughness(replay(inputs[1], PenFeel.fountain)), .025),
    );
  });
  test('dense fast strokes stay filled and taper gradually', () {
    for (final hz in [125, 500, 1000]) {
      final stroke = Stroke(
        color: const ui.Color(0xff142d4b),
        pressureEnabled: true,
        options: StrokeOptions(size: 5),
        pageIndex: 0,
        page: EditorPage(),
        toolId: .fountainPen,
      )..dynamics = InkDynamics(PenFeel.fountain, true, 1);
      for (var i = 0; i <= hz ~/ 2; i++) {
        final p = Offset(
          (800 * i / hz).roundToDouble(),
          (20 * i / hz).roundToDouble(),
        );
        stroke.addSample(
          p,
          null,
          Duration(microseconds: (i * 1e6 / hz).round()),
        );
        expect((stroke.points.last - p).distance, 0);
      }
      expect(stroke.options.start.customTaper, greaterThan(20));
      expect(stroke.options.end.taperEnabled, isFalse);
      stroke.dynamics!.finish(stroke.options);
      expect(stroke.options.end.customTaper, inInclusiveRange(12, 18));
      final path = stroke.highQualityPath;
      for (var x = 16.0; x < 384; x++) {
        expect(
          path.contains(Offset(x, x / 40)),
          isTrue,
          reason: 'gap at $x for $hz Hz',
        );
      }
    }
  });
  for (final input in inputs) {
    test('ink roughness $input', () {
      final old = roughness(replay(input, null));
      final current = roughness(replay(input, PenFeel.fountain));
      expect(current, lessThan(old));
    });
  }
}
