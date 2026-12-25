import 'dart:math';

import 'package:bson/bson.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pen_feel.dart';
import 'package:saber/data/tools/stroke_properties.dart';

void main() {
  setUpAll(() {
    StrokeOptionsExtension.setDefaults();
    FlavorConfig.setup();
  });
  test('only old defaults migrate and the selected width stays intact', () {
    final old = Pen.defaultOptions.detached()..size = 13;
    expect(PenFeel.migrate(old, Pen.defaultOptions), PenFeel.natural);
    expect(old.size, 13);
    for (final custom in [
      old.detached()..streamline = .2,
      old.detached()..thinning = .8,
      old.detached()..start.taperEnabled = true,
    ]) {
      expect(PenFeel.migrate(custom, Pen.defaultOptions).active, isFalse);
    }
  });
  test(
    'only the exact previous Natural migrates and custom pens round trip',
    () {
      const old = PenFeel(stability: .6, active: true);
      final upgraded = PenFeel.readFountain(old.toJson());
      expect(upgraded.matches(PenFeel.natural), isTrue);
      expect(upgraded.stability, .35);
      expect(upgraded.liveliness, .6);
      for (final custom in [
        old.adjust(stability: .62),
        old.adjust(sharpness: .2),
        old.adjust(pressure: .49),
        upgraded.adjust(liveliness: 0, stability: .6),
        PenFeel.fountain,
      ]) {
        expect(PenFeel.readFountain(custom.toJson()).matches(custom), isTrue);
      }
    },
  );
  test('untouched legacy feel only migrates once', () {
    final old = PenFeel.fountain.toJson()..remove('version');
    expect(PenFeel.readFountain(old), PenFeel.natural);
    expect(PenFeel.readFountain({...old, 'pressure': .25}).pressure, .25);
    expect(
      PenFeel.readFountain(PenFeel.fountain.toJson()).matches(PenFeel.fountain),
      isTrue,
    );
  });
  test('legacy pressure range, fast response and fixed ink behind the tip', () {
    for (final sensitivity in [0.0, .25, .5, 1.0]) {
      final ink = InkDynamics(
        const PenFeel(
          active: true,
          stability: .6,
        ).adjust(pressure: sensitivity),
        true,
        1,
      );
      final options = StrokeOptions(size: 5);
      final points = <PointVector>[];
      void sample(int i, double p) => ink.add(
        points,
        options,
        Offset(2.0 * i, sin(i * .28)),
        p,
        Duration(microseconds: 4167 * i),
      );
      double width() => 1 + 2 * options.thinning * (points.last.pressure! - .5);
      for (var i = 0; i < 50; i++) sample(i, .3);
      expect(width(), closeTo(1 - .32 * sensitivity, .001));
      final fixed = points.take(32).toList();
      sample(50, .7);
      expect(width(), greaterThanOrEqualTo(1));
      for (var i = 51; i < 100; i++) sample(i, .7);
      expect(width(), closeTo(1 + .32 * sensitivity, .001));
      expect(points.take(32), fixed);
    }
  });
  for (final stylus in [true, false]) {
    test(
      'natural round tips, short strokes and lift stability, pressure $stylus',
      () {
        final pen = Pen.fountainPen();
        Stroke draw(int n, int ms) {
          pen.onDragStart(
            Offset.zero,
            EditorPage(),
            0,
            stylus ? 0.51 : null,
            time: Duration.zero,
          );
          for (var i = 1; i < n; i++) {
            pen.onDragUpdate(
              Offset(4.0 * i, .3 * sin(i.toDouble())),
              stylus ? 0.5 + .025 * cos(i.toDouble()) : null,
              Duration(milliseconds: i * ms),
            );
          }
          final before = Pen.currentStroke!.highQualityPolygon;
          final stroke = pen.onDragEnd()!;
          expect(stroke.highQualityPolygon, before);
          expect(stroke.highQualityPath.getBounds().isEmpty, isFalse);
          final data = BsonCodec.deserialize(
            BsonCodec.serialize(stroke.toJson()),
          );
          expect(data.containsKey('fwGeom'), isFalse);
          final restored = Stroke.fromJson(
            data,
            fileVersion: 13,
            pageIndex: 0,
            page: EditorPage(),
          );
          expect(restored.options, stroke.options);
          expect(
            restored.highQualityPolygon.length,
            stroke.highQualityPolygon.length,
          );
          return stroke;
        }

        final fast = draw(50, 4);
        expect(fast.options.start.taperEnabled, isFalse);
        expect(fast.options.end.taperEnabled, isFalse);
        expect(fast.options.thinning, .5);
        expect(fast.points.first.pressure, 0);
        expect(fast.points.last.pressure, greaterThan(.5));
        expect(
          fast.points.every((p) => p.pressure! >= 0 && p.pressure! <= 1),
          isTrue,
        );
        expect(draw(50, 50).options.end.taperEnabled, isFalse);
        expect(draw(1, 1).options.end.taperEnabled, isFalse);
        expect(draw(2, 1).options.start.taperEnabled, isFalse);
        expect(pen.options.start.taperEnabled, isFalse);
        expect(fast.options.end.taperEnabled, isFalse);
      },
    );
  }
  test('zero pressure sensitivity, strong pressure and preserved corners', () {
    for (final sensitivity in [0.0, .5]) {
      final ink = InkDynamics(
        PenFeel(active: true, pressure: sensitivity, stability: 1),
        true,
        1,
      );
      final options = StrokeOptions(size: 5);
      final points = <PointVector>[];
      for (var i = 0; i <= 40; i++) {
        ink.add(
          points,
          options,
          Offset(min(i, 20).toDouble(), max(0, i - 20).toDouble()),
          i < 20 ? 0.15 : .9,
          Duration(milliseconds: i * 15),
        );
      }
      expect(points.any((p) => p.dx == 20 && p.dy == 0), isTrue);
      final difference =
          (points.last.pressure! - points.first.pressure!) * options.thinning;
      expect(difference, sensitivity == 0 ? equals(0) : greaterThan(.2));
    }
  });
}
