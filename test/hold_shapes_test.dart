import 'dart:math';

import 'package:bson/bson.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/hold_geometry.dart';
import 'package:saber/data/tools/hold_line.dart';
import 'package:saber/data/tools/hold_recognizer.dart';
import 'package:saber/data/tools/pen.dart';

// Nonuniform spacing, hand tremor and bowed edges, with a repeatable seed.
List<Offset> edges(List<Offset> corners, [double bow = 0]) {
  final random = Random(42);
  final result = [corners.first];
  for (var i = 1; i < corners.length; i++) {
    final a = corners[i - 1], d = corners[i] - a;
    for (var t = .02; t < 1; t += .02 + .05 * random.nextDouble()) {
      result.add(
        a +
            d * t +
            Offset(-d.dy, d.dx) * (bow * sin(pi * t)) +
            Offset(random.nextDouble() - .5, random.nextDouble() - .5),
      );
    }
    result.add(corners[i]);
  }
  return result;
}

List<Offset> oval(double a, double b) => [
  for (var i = 0; i <= 120; i++)
    Offset.fromDirection(.55, a * cos(pi * i / 60) + sin(i * 1.2)) +
        Offset.fromDirection(
          .55 + pi / 2,
          b * sin(pi * i / 60) + .8 * cos(i * .8),
        ),
];

final roundedU = [
  ...edges([Offset.zero, const Offset(2, 90)]),
  for (var i = 0; i <= 50; i++)
    Offset(
      52 - 50 * cos(pi * i / 50),
      90 + 50 * sin(pi * i / 50) + sin(i.toDouble()),
    ),
  ...edges([const Offset(102, 90), const Offset(104, 1)]),
];

void main() {
  setUpAll(FlavorConfig.setup);
  const o = Offset.zero,
      b = Offset(80, -100),
      c = Offset(200, -40),
      d = Offset(130, 90);
  final cases = <GeometryKind, List<Offset>>{
    .polyline: edges([o, b, c, d]),
    .triangle: edges([o, b, c, const Offset(3, 2)]),
    .quadrilateral: edges([o, b, c, d, o]),
    .polygon: edges([o, b, c, d, const Offset(35, 85), o]),
    .rectangle: edges([
      o,
      const Offset(161, 38),
      const Offset(139, 121),
      const Offset(-19, 81),
      o,
    ]),
    .square: edges([
      o,
      const Offset(100, 2),
      const Offset(101, 98),
      const Offset(2, 99),
      o,
    ]),
    .circle: oval(70, 72),
    .ellipse: oval(103, 54),
    .parabola: [
      for (var i = 0; i <= 100; i++)
        Offset(1.6 * i, .04 * i * (100 - i) + .6 * sin(i.toDouble())),
    ],
  };
  late Stroke stroke;
  late HoldLine hold;
  void begin(List<Offset> path, {double zoom = 1}) {
    Pen.fountainPen().onDragStart(path.first / zoom, EditorPage(), 0, null);
    stroke = Pen.currentStroke!;
    hold = HoldLine(stroke, path.first, () {}, shapes: true);
    for (final p in path.skip(1)) {
      hold.update(p, p / zoom, .4);
    }
  }

  tearDown(() => Pen.currentStroke = null);

  Stroke read(Map<String, dynamic> data) => Stroke.fromJson(
    BsonCodec.deserialize(BsonCodec.serialize(data)),
    fileVersion: 13,
    pageIndex: data['i'],
    page: EditorPage(),
  );

  for (final entry in cases.entries) {
    testWidgets('held shaky ${entry.key.name} and BSON round trip', (
      tester,
    ) async {
      begin(entry.value);
      await tester.pump(const Duration(milliseconds: 699));
      expect(stroke.geometry, isNull);
      await tester.pump(const Duration(milliseconds: 1));
      expect(stroke.geometry?.kind, entry.key);
      final restored = read(stroke.toJson());
      expect(restored.geometry?.kind, entry.key);
      final plain = read(stroke.toJson()..remove('fwGeom'));
      expect(plain.geometry, isNull);
      expect(plain.highQualityPolygon, restored.highQualityPolygon);
      if (entry.key == GeometryKind.square) {
        for (final corner in restored.geometry!.anchors) {
          expect(plain.highQualityPath.contains(corner), isTrue);
        }
      }
      expect(plain.options.smoothing, 0);
      expect(plain.options.streamline, 0);
      expect(plain.options.thinning, 0);
      expect(plain.options.simulatePressure, isFalse);
      expect(plain.options.start.taperEnabled, isFalse);
      expect(plain.options.end.taperEnabled, isFalse);
    });
  }

  for (final bow in [.06, .07, .08]) {
    testWidgets(
      'two bowed edges $bow keep one locked corner and snap relative to it',
      (tester) async {
        begin(edges([o, b, c], bow));
        await tester.pump(HoldLine.delay);
        final v = stroke.geometry!.anchors;
        expect(v, hasLength(3));
        final tip = v[1] + const Offset(130, 5);
        hold.update(tip, tip, null);
        expect(stroke.geometry!.anchors, [
          v.first,
          v[1],
          Offset(tip.dx, v[1].dy),
        ]);
        hold.update(d, d, null);
        expect(stroke.geometry!.anchors, [v.first, v[1], d]);
      },
    );
  }

  testWidgets(
    'three edges latch and drag a shared corner by 200 screen pixels',
    (tester) async {
      for (final zoom in [.5, 4.0]) {
        begin(edges([o, b, c, d]), zoom: zoom);
        await tester.pump(HoldLine.delay);
        final fixed = stroke.geometry!.anchors.sublist(1, 3);
        for (final tip in [const Offset(24, 0), const Offset(24, 200)]) {
          hold.update(tip, tip / zoom, null);
          final shape = stroke.geometry!;
          expect(shape.kind, GeometryKind.triangle);
          expect(shape.anchors.first, tip / zoom);
          for (var i = 0; i < fixed.length; i++) {
            expect((shape.anchors[i + 1] - fixed[i]).distance, lessThan(1e-9));
          }
          expect(stroke.positions.first, stroke.positions.last);
        }
        final before = stroke.positions;
        hold.cancel();
        expect(Pen.currentPen.onDragEnd()!.positions, before);
        for (final saved in [stroke.copy(), read(stroke.toJson())]) {
          expect(saved.geometry!.kind, GeometryKind.triangle);
          expect(saved.geometry!.anchors, hasLength(3));
          expect(
            (saved.geometry!.anchors.first * zoom - const Offset(24, 200))
                .distance,
            lessThan(.001),
          );
        }
      }
    },
  );

  testWidgets('lifting away from the start keeps three open edges', (
    tester,
  ) async {
    begin(edges([o, b, c, d]));
    await tester.pump(HoldLine.delay);
    final fixed = stroke.geometry!.anchors.take(3).toList();
    hold.update(const Offset(40, 100), const Offset(40, 100), null);
    hold.cancel();
    expect(Pen.currentPen.onDragEnd()!.geometry!.kind, GeometryKind.polyline);
    expect(stroke.geometry!.anchors.take(3), fixed);
  });

  test(
    'closed corner aligns both axes and picks the smaller angular error',
    () {
      final shape = HoldGeometry(.triangle, [
        o,
        const Offset(100, 8),
        const Offset(7, 100),
      ]);
      expect(
        shape.moveCorner(0, const Offset(1, 1), align: true).anchors.first,
        const Offset(7, 8),
      );
      for (final pair in [
        [const Offset(100, 6), const Offset(-200, 8)],
        [const Offset(-200, 8), const Offset(100, 6)],
      ]) {
        expect(
          HoldGeometry(.triangle, [
            o,
            ...pair,
          ]).moveCorner(0, o, align: true).anchors.first,
          const Offset(0, 8),
        );
      }
    },
  );

  test('fit a quadratic with unequal endpoint heights and a vertical bend', () {
    const start = Offset.zero,
        control = Offset(100, -220),
        end = Offset(200, 60);
    final samples = [
      for (var i = 0; i <= 150; i++)
        start * pow(1 - i / 150, 2).toDouble() +
            control * (2 * (1 - i / 150) * i / 150) +
            end * pow(i / 150, 2).toDouble(),
    ];
    final curve = HoldRecognizer(1).recognize(samples)!;
    expect(curve.kind, GeometryKind.parabola);
    expect(curve.anchors.first, start);
    expect(curve.anchors.last, end);
    expect((curve.anchors[1] - const Offset(100, -95)).distance, lessThan(2));
  });

  test('moving the tip holds the Bezier control and is reversible', () {
    final curve = HoldGeometry(.parabola, [
      o,
      const Offset(50, -80),
      const Offset(100, 0),
    ]);
    final moved = curve.moveParabolaPoint(2, const Offset(140, 40));
    expect(moved.anchors, [o, const Offset(60, -70), const Offset(140, 40)]);
    expect(
      moved.moveParabolaPoint(2, curve.anchors.last).anchors,
      curve.anchors,
    );
  });

  testWidgets('rounded U keeps its control even through coincident tips', (
    tester,
  ) async {
    begin(roundedU);
    await tester.pump(HoldLine.delay);
    expect(stroke.geometry?.kind, GeometryKind.parabola);
    final initial = stroke.geometry!.anchors;
    final control = initial[1] * 2 - initial.last / 2;
    for (final p in [b, o, d, const Offset(-10, -30), initial.last]) {
      hold.update(p, p, null);
      final v = stroke.geometry!.anchors;
      expect(v.first, o);
      expect(v.last, p);
      expect((v[1] * 2 - p / 2 - control).distance, lessThan(.001));
      if (p == initial.last) expect(v, initial);
      expect(stroke.points.every((p) => p.isFinite), isTrue);
    }
  });

  testWidgets('O U V L Z 0 7 stay ink without a hold or below minimum size', (
    tester,
  ) async {
    for (final path in [
      oval(75, 75),
      roundedU,
      edges([o, const Offset(50, 100), const Offset(100, 0)]),
      edges([o, const Offset(0, 90), const Offset(70, 90)]),
      edges([
        o,
        const Offset(90, 0),
        const Offset(0, 100),
        const Offset(90, 100),
      ]),
      oval(40, 70),
      edges([o, const Offset(85, 0), const Offset(30, 100)]),
    ]) {
      for (final small in [false, true]) {
        begin(small ? path.map((p) => p / 10).toList() : path);
        final raw = stroke.positions;
        if (!small) hold.cancel();
        await tester.pump(HoldLine.delay);
        expect(stroke.positions, raw);
        expect(stroke.geometry, isNull);
      }
    }
  });

  testWidgets('copy, page move, broken and mismatched metadata preserve ink', (
    tester,
  ) async {
    begin(cases[GeometryKind.square]!);
    await tester.pump(HoldLine.delay);
    final copy = stroke.copy()
      ..shift(d)
      ..pageIndex = 1;
    final restored = read(copy.toJson());
    expect(restored.geometry!.anchors.first, d);
    expect(stroke.geometry!.anchors.first, o);
    for (final invalid in [
      null,
      {'v': 9},
      {
        'v': 1,
        'kind': 'line',
        'closed': false,
        'anchors': [null, []],
      },
      HoldGeometry(GeometryKind.square, [o, b, c, d]).toJson(),
    ]) {
      final plain = read(copy.toJson()..['fwGeom'] = invalid);
      expect(plain.geometry, isNull);
      expect(plain.positions, restored.positions);
    }
    copy.popFirstPoint();
    expect(copy.geometry, isNull);
  });

  testWidgets('tilted ellipse resizes around its original centre', (
    tester,
  ) async {
    final path = oval(100, 55)
      ..removeLast()
      ..removeLast();
    begin(path);
    await tester.pump(HoldLine.delay);
    final before = stroke.geometry!;
    expect(before.kind, GeometryKind.ellipse);
    expect(before.rotation, closeTo(.55, .08));
    final center = before.anchors.single;
    final tip = center + (path.last - center) * 1.5;
    hold.update(tip, tip, null);
    final after = stroke.geometry!;
    expect((after.anchors.single - center).distance, lessThan(.001));
    expect(after.rotation, before.rotation);
    expect(after.radii.dx, closeTo(before.radii.dx * 1.5, .001));
    expect(after.radii.dy, closeTo(before.radii.dy * 1.5, .001));
  });

  testWidgets(
    'initially closed shapes absorb 12px, then move only their shared corner',
    (tester) async {
      for (final zoom in [.5, 4.0]) {
        for (final kind in [
          GeometryKind.square,
          GeometryKind.rectangle,
          GeometryKind.triangle,
          GeometryKind.quadrilateral,
          GeometryKind.polygon,
        ]) {
          final path = cases[kind]!;
          begin(path, zoom: zoom);
          await tester.pump(HoldLine.delay);
          final initial = stroke.geometry!;
          void move(Offset delta) {
            final p = path.last + delta;
            hold.update(p, p / zoom, null);
          }

          move(const Offset(11, 1));
          expect(stroke.geometry!.kind, kind);
          expect(stroke.geometry!.anchors, initial.anchors);
          move(const Offset(-120, -160));
          final edited = stroke.geometry!;
          expect(
            edited.kind,
            kind == GeometryKind.square || kind == GeometryKind.rectangle
                ? GeometryKind.quadrilateral
                : kind,
          );
          for (var i = 1; i < initial.anchors.length; i++) {
            expect(
              (edited.anchors[i] - initial.anchors[i]).distance,
              lessThan(1e-9),
            );
          }
          expect(
            ((edited.anchors.first - initial.anchors.first) * zoom -
                    const Offset(-112.8, -150.4))
                .distance,
            lessThan(.001),
          );
          expect(read(stroke.toJson()).geometry!.kind, edited.kind);
        }
      }
    },
  );

  test('held letter-sized gestures above the minimum are deliberate', () {
    final recognizer = HoldRecognizer(1);
    for (final path in [
      edges([o, const Offset(50, 100), const Offset(100, 0)]),
      edges([o, const Offset(0, 90), const Offset(70, 90)]),
      edges([
        o,
        const Offset(90, 0),
        const Offset(0, 100),
        const Offset(90, 100),
      ]),
      edges([o, const Offset(85, 0), const Offset(30, 100)]),
    ]) {
      expect(recognizer.recognize(path)?.kind, GeometryKind.polyline);
    }
    expect(recognizer.recognize(oval(40, 70))?.kind, GeometryKind.ellipse);
    expect(
      recognizer
          .recognize(
            roundedU.map((q) => Offset(q.dx * .75, q.dy * 1.25)).toList(),
          )
          ?.kind,
      GeometryKind.parabola,
    );
  });

  test('v1 interpolates an off-axis middle point without a broken join', () {
    final samples = HoldGeometry(GeometryKind.parabola, [
      o,
      b,
      d,
    ]).samples().toList();
    final mid = samples.length ~/ 2;
    expect(samples[mid], b);
    expect(samples.first, o);
    expect(samples.last, d);
    expect(
      ((samples[mid + 1] - b) - (b - samples[mid - 1])).distance,
      lessThan(1),
    );
  });

  test('slight single arc is not a multi-edge drawing', () {
    expect(
      HoldRecognizer(1).recognize(edges([o, const Offset(150, 0)], .08)),
      isNull,
    );
  });
}
