import 'dart:math';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:perfect_freehand/perfect_freehand.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pen_feel.dart';
import 'package:saber/data/tools/stroke_properties.dart';

import 'ink_quality_test.dart' show roughness;

void main() {
  test('120 Hz synthetic input, two samples per recorded frame', () {
    FlavorConfig.setup();
    StrokeOptionsExtension.setDefaults();
    for (final mode in ['off', 'on', 'raw']) {
      stows.fluidWriting.value = mode == 'on';
      stows.penFeels[Pen.fountainPen().toolId]!.value = mode == 'raw'
          ? PenFeel.natural.adjust(stability: 0)
          : PenFeel.natural;
      for (final ball in [false, if (mode != 'raw') true]) {
        for (final name in ['fast', 'slow', 'small', 'long', 'full']) {
          final page = EditorPage();
          final paint = Paint();
          final n = name == 'long' ? 1200 : 180;
          Offset at(int i) {
            final noise = .32 * sin(i * 2.3);
            return switch (name) {
              'slow' => Offset(i * .55, 40 + noise),
              'small' => Offset(
                i * 1.35 + 2 * sin(i * .55),
                40 + 6 * cos(i * .55) + noise,
              ),
              'long' => Offset(i * 3.0, 40 + noise),
              _ => Offset(
                i * 6.0 + 6 * sin(i * .38),
                40 + 22 * cos(i * .38) + noise,
              ),
            };
          }

          final background = PictureRecorder();
          final layer = Canvas(background);
          if (name == 'full') {
            for (var j = 0; j < 500; j++) {
              final old = Pen.ballpointPen()
                ..onDragStart(Offset(0, j.toDouble()), page, 0, null);
              for (var k = 1; k <= 40; k++) {
                old.onDragUpdate(Offset(k * 10.0, j + sin(k)), null);
              }
              final ink = old.onDragEnd()!;
              page.strokes.add(ink);
              layer.drawPath(ink.highQualityPath, paint);
            }
          }
          final retained = background.endRecording();
          final times = <int>[], gaps = <double>[];
          for (var pass = 0; pass < 10; pass++) {
            final pen = ball ? Pen.ballpointPen() : Pen.fountainPen();
            pen.onDragStart(
              at(0),
              page,
              0,
              .5,
              time: Duration.zero,
              stylus: true,
            );
            final ink = Pen.currentStroke!;
            Offset tip() =>
                getStrokePoints(ink.points, options: ink.options).last.point;
            for (var i = 1; i <= n; i += 2) {
              final watch = Stopwatch()..start();
              for (var j = i; j <= i + 1; j++) {
                pen.onDragUpdate(at(j), .5, Duration(microseconds: j * 8333));
              }
              final rec = PictureRecorder();
              final canvas = Canvas(rec)..drawPicture(retained);
              ink.paintLive(canvas, paint);
              rec.endRecording().dispose();
              watch.stop();
              if (pass >= 5) times.add(watch.elapsedMicroseconds);
              if (pass == 9) gaps.add((tip() - at(i + 1)).distance);
            }
            final live = tip();
            pen.onDragEnd();
            if (pass == 9) {
              times.sort();
              gaps.sort();
              // ignore: avoid_print
              print(
                '$mode ${ball ? 'ball' : 'natural'} $name removed=${n + 1 - ink.points.length} us95=${times[(times.length * .95).floor()]} gap95=${gaps[(gaps.length * .95).floor()].toStringAsFixed(2)} lift=${(tip() - live).distance.toStringAsFixed(2)} rms=${roughness([ink]).toStringAsFixed(4)}',
              );
            }
          }
          retained.dispose();
        }
      }
    }
  });
}
