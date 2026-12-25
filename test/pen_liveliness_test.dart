import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/drawing_recorder.dart';
import 'package:saber/data/tools/pen_feel.dart';
import 'package:saber/data/tools/planet_lasso.dart';
import 'package:saber/data/tools/stroke_properties.dart';
import 'package:saber/pages/editor/editor.dart';

import 'planet_lasso_test.dart' show open;

// Screenshot measurements. Times and direction are estimates. The fourth
// column is solely a comparison target and never enters the pen simulation.
const reference = <(double, double, int, double)>[
  (500, 189, 0, 8.0),
  (568, 164, 55, 12.4),
  (642, 138, 100, 12.8),
  (710, 120, 142, 12.4),
  (775, 109, 182, 13.2),
  (869, 103, 229, 14.0),
  (962, 113, 283, 13.2),
  (1035, 138, 343, 16.0),
  (1095, 178, 406, 17.6),
  (1134, 228, 475, 16.0),
  (1148, 287, 549, 14.0),
  (1130, 347, 619, 11.6),
  (1074, 413, 683, 11.2),
  (1014, 455, 737, 11.2),
  (962, 482, 781, 10.8),
  (906, 505, 823, 10.8),
  (842, 527, 860, 10.8),
  (775, 545, 895, 10.8),
  (702, 562, 931, 10.8),
  (634, 573, 969, 10.6),
  (570, 580, 1007, 10.0),
  (507, 584, 1044, 12.0),
  (445, 582, 1085, 10.8),
  (389, 575, 1134, 12.8),
  (308, 547, 1196, 15.2),
  (251, 500, 1268, 16.8),
  (227, 440, 1341, 15.2),
  (237, 381, 1414, 11.6),
  (279, 316, 1479, 10.0),
  (347, 254, 1535, 8.4),
  (406, 212, 1579, 8.4),
  (453, 184, 1617, 8.4),
  (503, 159, 1656, 7.2),
  (555, 136, 1693, 7.2),
  (605, 117, 1730, 7.2),
  (661, 101, 1768, 7.2),
  (744, 87, 1816, 8.2),
  (806, 86, 1868, 10.8),
  (824, 90, 1880, 10.4),
];

typedef Sample = ({Offset point, Duration time, double? pressure});
List<Sample> circle({int? hz}) {
  Offset at(int i) => Offset(reference[i].$1, reference[i].$2);
  double ms(int i) => reference[i].$3.toDouble();
  Offset tangent(int i) {
    final a = max(0, i - 1), b = min(i + 1, reference.length - 1);
    return (at(b) - at(a)) / (ms(b) - ms(a));
  }

  final result = <Sample>[];
  final n = hz == null
      ? reference.length - 1
      : (ms(reference.length - 1) * hz / 1000).round();
  var j = 0;
  for (var i = 0; i <= n; i++) {
    final time = hz == null ? ms(i) : ms(reference.length - 1) * i / n;
    while (j < reference.length - 2 && time > ms(j + 1)) j++;
    final dt = ms(j + 1) - ms(j);
    final t = (time - ms(j)) / dt;
    final blend = t * t * (3 - 2 * t);
    final point =
        Offset.lerp(at(j), at(j + 1), blend)! +
        (tangent(j) * (1 - t) - tangent(j + 1) * t) * (t * (1 - t) * dt);
    result.add((
      point: point,
      time: Duration(microseconds: (1000 * time).round()),
      pressure: null,
    ));
  }
  return result;
}

Stroke replay(
  List<Sample> input,
  PenFeel feel, {
  double size = 12,
  double scale = 1,
  WritingPace? pace,
}) {
  final stroke = Stroke(
    color: const ui.Color(0xff142d4b),
    pressureEnabled: true,
    options: StrokeOptions(size: size),
    pageIndex: 0,
    page: EditorPage(),
    toolId: .fountainPen,
  )..dynamics = InkDynamics(feel, true, scale, pace: pace);
  for (final sample in input)
    stroke.addSample(sample.point / scale, sample.pressure, sample.time);
  return stroke;
}

// Measure the visible Flutter outline on both sides of the local normal.
List<double> widths(Stroke ink) {
  final outline = ink.highQualityPath;
  final points = ink.positions;
  return [
    for (var i = 1; i < points.length - 1; i++)
      () {
        final d = points[i + 1] - points[i - 1];
        final normal = Offset(-d.dy, d.dx) / d.distance;
        double edge(double sign) {
          var low = 0.0, high = ink.options.size;
          for (var j = 0; j < 12; j++) {
            final mid = (low + high) * .5;
            if (outline.contains(points[i] + normal * (mid * sign))) {
              low = mid;
            } else {
              high = mid;
            }
          }
          return low;
        }

        return edge(-1) + edge(1);
      }(),
  ];
}

double percentile(Iterable<double> values, double p) {
  final sorted = values.toList()..sort();
  return sorted[((sorted.length - 1) * p).round()];
}

List<Sample> line(double speed, double? pressure, {int count = 121}) => [
  for (var i = 0; i < count; i++)
    (
      point: Offset(i * speed / 240, 0),
      pressure: pressure,
      time: Duration(microseconds: (i * 1e6 / 240).round()),
    ),
];

void main() {
  setUpAll(() {
    FlavorConfig.setup();
    StrokeOptionsExtension.setDefaults();
  });
  for (final hz in [null, 125, 240, 500]) {
    test('estimated circle timing, Flutter outline at $hz Hz', () {
      final samples = circle(hz: hz);
      final ink = replay(samples, PenFeel.natural);
      expect(ink.dynamics!.raw, samples.map((s) => s.point));
      final visible = widths(ink);
      final low = percentile(visible, .05), high = percentile(visible, .95);
      final target = reference.map((p) => p.$4);
      debugPrint(
        'circle $hz Hz p05=$low median=${percentile(visible, .5)} p95=$high ratio=${high / low} mean=${visible.reduce((a, b) => a + b) / visible.length}',
      );
      expect(high / low, inInclusiveRange(2, 2.5));
      expect(low, closeTo(percentile(target, .05), 1.2));
      expect(high, closeTo(percentile(target, .95), 1.6));
      double average(int start, int end) {
        final range = [
          for (var i = 0; i < visible.length; i++)
            if (samples[i + 1].time.inMilliseconds >= start &&
                samples[i + 1].time.inMilliseconds <= end)
              visible[i],
        ];
        return range.reduce((a, b) => a + b) / range.length;
      }

      final fast = average(880, 1010);
      expect(average(480, 620), greaterThan(fast * 1.7));
      expect(average(1280, 1440), greaterThan(fast * 1.7));
      final before = ink.highQualityPolygon;
      ink.dynamics!.finish(ink.options);
      ink.dynamics = null;
      ink.markPolygonNeedsUpdating();
      expect(ink.highQualityPolygon, before);
    });
  }
  test('standard pressure carries speed and sensitivity, zero is uniform', () {
    double width(
      double speed,
      double? pressure,
      PenFeel feel, {
      double scale = 1,
    }) {
      final ink = replay(line(speed, pressure), feel, scale: scale);
      expect(ink.options.thinning, .5);
      expect(ink.options.simulatePressure, isFalse);
      return ink.points.last.pressure! + .5;
    }

    const normal = PenFeel.natural;
    final fixed = normal.adjust(liveliness: 0);
    for (final p in [null, .1, .9]) {
      for (final v in [300.0, 2000.0]) {
        expect(width(v, p, fixed), 1);
      }
    }
    expect(
      width(500, null, normal),
      greaterThan(2 * width(2000, null, normal)),
    );
    expect(width(1200, .3, normal), lessThan(width(1200, .7, normal)));
    final noPressure = normal.adjust(pressure: 0);
    expect(width(1200, .3, noPressure), width(1200, .7, noPressure));
    expect(
      width(1200, .5, normal, scale: .5),
      closeTo(width(1200, .5, normal, scale: 4), .001),
    );
    expect(
      width(1800, null, normal.adjust(liveliness: 1)),
      lessThan(width(1800, null, normal)),
    );
  });
  test('entry ramp, dots and slow writing adaptation between strokes', () {
    const normal = PenFeel.natural;
    final ink = replay(line(480, null), normal);
    expect(ink.points.first.pressure, 0);
    expect(ink.points[42].pressure, closeTo(1, .01));
    for (final n in [1, 2, 4]) {
      expect(
        replay(line(480, null, count: n), normal).points.map((p) => p.pressure),
        everyElement(.5),
      );
    }
    final pace = WritingPace();
    for (var i = 0; i < 20; i++) {
      final old = pace.factor;
      final slow = replay(line(160, null), normal, size: 4, pace: pace);
      expect(pace.factor, old);
      slow.dynamics!.finish(slow.options);
      if (i == 19)
        expect(slow.points.last.pressure!, inInclusiveRange(.35, .8));
    }
  });
  test('raw lasso survives stabilization, pen lift and translation', () {
    final samples = [
      for (var i = 0; i <= 400; i++)
        (
          point: Offset.fromDirection(i * pi / 200, 78 + sin(i * .9)),
          time: Duration(milliseconds: i * 3),
          pressure: .6,
        ),
    ];
    final ink = replay(samples, PenFeel.natural);
    final input = ink.dynamics!.raw;
    ink.dynamics!.finish(ink.options);
    ink.dynamics = null;
    expect(ink.positions.length, lessThan(input.length));
    final loop = PlanetLoop.detect(ink, 1, raw: input)!;
    expect(loop.vertices, input);
    const shift = Offset(24, 19);
    ink.shift(shift);
    expect(PlanetLoop.detect(ink, 1)!.vertices, input.map((p) => p + shift));
    expect(ink.toJson().keys, isNot(contains('raw')));
  });

  test('drawing recorder is opt-in, relative, bounded and session-only', () {
    final recorder = DrawingRecorder();
    void draw(int i) {
      recorder.start(const Offset(450, 230), const Duration(seconds: 3), null);
      recorder.add(
        Offset(450 + i.toDouble(), 240),
        const Duration(microseconds: 3004500),
        .37,
      );
      recorder.complete();
    }

    draw(0);
    expect(recorder.isEmpty, isTrue);
    recorder.enabled.value = true;
    for (var i = 0; i < 25; i++) draw(i);
    recorder.start(Offset.zero, Duration.zero, .3);
    recorder.cancel();
    final json = jsonDecode(utf8.decode(recorder.exportJson())) as Map;
    final strokes = json['strokes'] as List;
    expect(strokes, hasLength(20));
    expect(strokes.first, [
      [0, 0, 0, null],
      [5, 10, 4500, .37],
    ]);
    expect(strokes.last.last, [24, 10, 4500, .37]);
    recorder.enabled.value = false;
    expect(recorder.isEmpty, isTrue);
  });
  testGoldens(
    'record raw screen input before stabilization, keep it out of notes',
    (tester) async {
      final editor = await open(tester);
      final recorder = DrawingRecorder.instance;
      recorder.enabled.value = true;
      addTearDown(() {
        recorder.enabled.value = false;
      });
      final origin =
          tester.getCenter(find.byType(Editor)) - const Offset(60, 0);
      final gesture = await tester.startGesture(
        origin,
        kind: ui.PointerDeviceKind.stylus,
      );
      for (var i = 1; i <= 80; i++) {
        await gesture.moveTo(
          origin + Offset(i.toDouble(), i == 34 ? 2 : 0),
          timeStamp: Duration(milliseconds: i * 4),
        );
      }
      await gesture.up();
      await tester.pump();
      final strokes =
          jsonDecode(utf8.decode(recorder.exportJson()))['strokes'] as List;
      expect(strokes, hasLength(1));
      final samples = strokes.single as List;
      expect(samples.last[0], 80);
      expect(samples.last[2], 320000);
      expect(samples.any((point) => point[1] == 2), isTrue);
      final saved = editor.coreInfo.pages.first.strokes.single;
      expect(samples.length, greaterThan(saved.length));
      expect(saved.toJson().keys, isNot(contains('elapsedUs')));
    },
  );
}
