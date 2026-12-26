// Opt in with flutter test --no-pub -r expanded test/line_benchmark.dart.
// Measures sample processing + display-list recording, excluding GPU raster.
import 'dart:math';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/ink_pattern.dart';
import 'package:saber/data/tools/pen.dart';

void main() {
  setUpAll(FlavorConfig.setup);
  test('stylus replay, 800 points, median of 7 warm runs', () {
    const n = 800;
    final page = EditorPage();
    final positions = [
      for (int i = 0; i < n; i++) Offset(i * 1.6, 80 + 30 * sin(i / 20)),
    ];
    final paint = Paint();
    for (final create in [Pen.fountainPen, Pen.ballpointPen]) {
      final pen = create();
      final initial = pen.pattern;
      addTearDown(() => pen.pattern = initial);
      final results = {
        for (final style in [InkPattern.solid, InkPattern.longDash])
          style: <int>[],
      };
      for (int round = 0; round < 9; round++) {
        for (final entry in results.entries) {
          pen.pattern = entry.key;
          pen.onDragStart(
            positions.first,
            page,
            0,
            .5,
            stylus: true,
            time: Duration.zero,
          );
          final timer = Stopwatch()..start();
          for (int i = 1; i < n; i++) {
            pen.onDragUpdate(
              positions[i],
              .5 + .3 * sin(i / 32),
              Duration(milliseconds: i * 8),
            );
            final recorder = PictureRecorder();
            Pen.currentStroke!.paintLive(Canvas(recorder), paint);
            recorder.endRecording().dispose();
          }
          timer.stop();
          pen.onDragEnd();
          if (round >= 2) entry.value.add(timer.elapsedMicroseconds);
        }
      }
      for (final entry in results.entries) {
        final median = (entry.value..sort())[3];
        // ignore: avoid_print
        print(
          '${pen.toolId.name} ${entry.key.name} ${median / 1000} ms, ${(median / (n - 1)).toStringAsFixed(2)} us/update',
        );
      }
    }
  });
}
