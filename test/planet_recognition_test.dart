import 'dart:math';
import 'dart:ui' show Rect;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/planet_lasso.dart';

import 'planet_lasso_test.dart' show mark, segment;

// Approximate pixel coordinates supplied from a 1560 x 610 screenshot.
// Interpolate each span as an open Catmull-Rom spline without joining ends.
List<Offset> smooth(List<(double, double)> data) {
  final p = [for (final (x, y) in data) Offset(x, y)];
  final result = <Offset>[];
  for (var i = 0; i < p.length - 1; i++) {
    final a = p[max(0, i - 1)],
        b = p[i],
        c = p[i + 1],
        d = p[min(i + 2, p.length - 1)];
    for (var j = 0; j < 16; j++) {
      final t = j / 16;
      result.add(
        (b * 2 +
                (c - a) * t +
                (a * 2 - b * 5 + c * 4 - d) * t * t +
                (-a + b * 3 - c * 3 + d) * t * t * t) *
            .5,
      );
    }
  }
  return result..add(p.last);
}

final left = smooth([
  (150, 148),
  (235, 150),
  (290, 158),
  (345, 200),
  (374, 260),
  (350, 330),
  (290, 390),
  (210, 435),
  (130, 447),
  (65, 430),
  (25, 385),
  (8, 325),
  (25, 250),
  (60, 190),
  (105, 145),
  (158, 137),
]);
final right = smooth([
  (806, 180),
  (830, 145),
  (900, 105),
  (1000, 70),
  (1095, 60),
  (1170, 70),
  (1225, 110),
  (1255, 180),
  (1250, 240),
  (1215, 310),
  (1150, 375),
  (1060, 430),
  (960, 458),
  (890, 455),
  (830, 425),
  (798, 370),
  (798, 310),
  (830, 235),
  (890, 165),
  (950, 125),
  (1030, 108),
]);
final strike = smooth([
  (660, 550),
  (820, 425),
  (1000, 300),
  (1240, 135),
  (1375, 45),
]);

void main() {
  setUpAll(FlavorConfig.setup);
  for (final scale in [.5, .67, 1.0]) {
    for (final reverse in [false, true]) {
      test('hand-drawn reference at $scale, reversed=$reverse', () {
        for (final boundary in [left, right]) {
          final page = EditorPage();
          final ink = mark(
            page,
            reverse ? boundary.reversed.toList() : boundary,
          )..options.size = 17;
          page.insertStroke(ink);
          final loop = PlanetLoop.detect(ink, scale)!;
          expect(loop.contents(page), isNull);
          final center = boundary == left
              ? const Offset(180, 290)
              : const Offset(1010, 255);
          final writing = mark(
            page,
            smooth([
              (0, 0),
              (-18, -22),
              (-36, 4),
              (-23, 24),
              (0, 4),
              (0, -18),
              (2, 24),
            ]).map((p) => p + center).toList(),
          )..options.size = 17;
          page.insertStroke(writing);
          expect(loop.contents(page)!.strokes, [writing]);
          for (final line in [strike, strike.reversed.toList()]) {
            final slash = mark(page, line)..options.size = 17;
            expect(loop.cuts(slash.positions, scale), boundary == right);
          }
        }
      });
    }
  }

  test('finger and pen tolerate jitter but not a slow directional stroke', () {
    for (final touch in [true, false]) {
      final hold = PlanetHold(Offset.zero, touch: touch);
      final limit = touch ? 14.0 : 10.0;
      for (final x in [limit, -limit * .4, limit * .6, -limit * .5, 0.0]) {
        expect(hold.moved(Offset(x, 0)), isFalse);
      }
      expect(hold.moved(Offset(0, limit + .1)), isTrue);
      final drift = PlanetHold(Offset.zero, touch: touch);
      expect([
        for (var j = 1; j <= 8; j++) drift.moved(Offset(j.toDouble(), 0)),
      ], contains(true));
    }
  });
  test('long tails and extra crossings use the enclosed boundary', () {
    final page = EditorPage();
    final long = [
      ...segment(const Offset(-280, 0), Offset.zero),
      const Offset(100, 0),
      const Offset(100, 100),
      const Offset(0, 100),
      ...segment(Offset.zero, const Offset(0, -280)),
    ];
    final loop = PlanetLoop.detect(mark(page, long), 1)!;
    expect(loop.path.getBounds(), const Rect.fromLTWH(0, 0, 100, 100));
    expect(
      loop.cuts(segment(const Offset(-3, 50), const Offset(103, 50)), 1),
      isTrue,
    );
    expect(
      loop.cuts(segment(const Offset(-4, 50), const Offset(100, 50)), 1),
      isTrue,
    );
    expect(
      loop.cuts(segment(const Offset(100, 50), const Offset(-4, 50)), 1),
      isTrue,
    );
    expect(
      loop.cuts(segment(const Offset(0, 50), const Offset(100, 50)), 1),
      isFalse,
    );
    final noisy = PlanetLoop.detect(
      mark(page, const [
        Offset.zero,
        Offset(100, 0),
        Offset(100, 100),
        Offset(0, 100),
        Offset(0, 40),
        Offset(4, 56),
        Offset(8, 40),
        Offset(12, 56),
        Offset.zero,
      ]),
      1,
    )!;
    expect(
      noisy.cuts(segment(const Offset(-4, 50), const Offset(104, 50)), 1),
      isTrue,
    );
  });

  // Fixed seed and a 120 Hz sample clock. Positions are generated in logical
  // screen pixels, then transformed to note coordinates. No rejected retries.
  test('noisy ellipses, open ends, overshoots and curved slashes', () {
    final rng = Random(731);
    const count = 320;
    var circles = 0, cuts = 0, both = 0, eligible = 0;
    final page = EditorPage();
    for (var i = 0; i < count; i++) {
      final scale = [.5, 1.0, 2.0, 4.0][i % 4];
      final r = 26 + rng.nextDouble() * 114;
      final width = r * (.9 + .42 * rng.nextDouble());
      final phase = rng.nextDouble() * 2 * pi;
      final seconds = .25 + 1.6 * rng.nextDouble();
      final jitter = .15 + 1.35 * rng.nextDouble();
      final hz = 9 + 5 * rng.nextDouble();
      double noise(double time) => jitter * sin(time * hz * 2 * pi + phase);
      final sweep =
          [304, 312, 325, 341, 352, 360, 379, 411][i ~/ 4 % 8] * pi / 180;
      final start = phase;
      final direction = rng.nextBool() ? 1 : -1;
      List<Offset> samples(
        double duration,
        Offset Function(double u, double time) point,
      ) {
        final n = (120 * duration).ceil();
        return [
          for (var k = 0; k <= n; k++)
            point(k / n + .05 * sin(2 * pi * k / n), duration * k / n) / scale,
        ];
      }

      List<Offset> ring(double angle) => samples(seconds, (u, time) {
        final a = start + direction * angle * u;
        final dr = noise(time) + .026 * r * sin(3 * a + phase);
        return Offset((width + dr) * cos(a), (r + dr) * sin(a));
      });
      page.strokes.clear();
      page.insertStroke(
        mark(
          page,
          segment(Offset(-.25 * r, 0) / scale, Offset(.25 * r, 0) / scale),
        ),
      );
      final boundary = mark(page, ring(sweep));
      page.insertStroke(boundary);
      final loop = PlanetLoop.detect(boundary, scale);
      if (loop != null) circles++;
      // Independent reference ring for the slash denominator. Also check
      // the same slash on the imperfect ring for end-to-end recall.
      final reference = PlanetLoop.detect(mark(page, ring(2 * pi)), scale);
      final angle = rng.nextDouble() * pi;
      final axis = Offset.fromDirection(angle);
      final normal = Offset(-axis.dy, axis.dx);
      final radius = 1 / sqrt(pow(axis.dx / width, 2) + pow(axis.dy / r, 2));
      final before = radius + 7 + rng.nextDouble() * 35;
      final after = radius + 7 + rng.nextDouble() * 35;
      final bow = (rng.nextDouble() * 2 - 1) * .135;
      final line = samples(
        .085 + .65 * rng.nextDouble(),
        (u, time) =>
            axis * ((before + after) * u - before) +
            normal * (bow * (before + after) * 4 * u * (1 - u) + noise(time)),
      );
      if (reference != null) eligible++;
      if (reference?.cuts(line, scale) ?? false) cuts++;
      if (loop != null && loop.cuts(line, scale) && loop.contents(page) != null)
        both++;
    }
    debugPrint(
      'n=$count eligible=$eligible circles=$circles cuts=$cuts combined=$both',
    );
    for (final value in [circles, cuts, both])
      expect(value / count, greaterThanOrEqualTo(.97));
  });

  test('handwriting and mathematical marks do not erase', () {
    final rng = Random(117);
    var attempts = 0, falseErases = 0;
    for (final symbol in [
      '∅',
      'θ',
      '0',
      '%',
      'C',
      'G',
      '6',
      'e',
      'word',
      'number',
    ]) {
      for (var i = 0; i < 30; i++) {
        final page = EditorPage();
        final scale = [.5, 1.0, 2.0, 4.0][i % 4];
        final radius = i < 10
            ? 10 + rng.nextDouble() * 12
            : 28 + 45 * rng.nextDouble();
        Offset p(double x, double y) => Offset(x * radius, y * radius) / scale;
        final (start, end) = switch (symbol) {
          'C' || 'G' => (.24, 1.76),
          'e' => (0.0, 1.77),
          _ => (0.0, 2.0),
        };
        final outer = mark(page, [
          if (symbol == '6') p(.8, -2.1),
          if (symbol == '6') p(-.7, -1.4),
          if (symbol == 'e') p(-1, 0),
          for (var j = 0; j <= 60; j++)
            p(
              cos(pi * (start + (end - start) * j / 60)) +
                  .012 * rng.nextDouble(),
              sin(pi * (start + (end - start) * j / 60)) +
                  .012 * rng.nextDouble(),
            ),
          if (symbol == 'G') ...[p(1, 0), p(.22, 0)],
        ]);
        // Other characters on the same line. Small letters and open
        // capitals also have ink inside, so emptiness alone cannot pass.
        for (var j = 1; j <= 4; j++) {
          final x = j * 1.9;
          page.strokes.add(
            mark(page, [
              p(x, -.65),
              p(x - .48, .2),
              p(x, .85),
              p(x + .42, .15),
              p(x, -.65),
            ]),
          );
        }
        if (i < 10 || symbol == 'C' || symbol == 'G') {
          page.strokes.add(mark(page, segment(p(-.2, 0), p(.2, 0))));
        }
        page.strokes.add(outer);
        final (a, b) = switch (symbol) {
          'θ' => (p(-.92, 0), p(.92, 0)),
          '0' => (p(-.54, .77), p(.53, -.78)),
          '∅' => (p(-1.35, 1.35), p(1.35, -1.35)),
          '%' => (p(.24, 2.4), p(2.4, -.3)),
          'word' || 'number' => (p(-1.35, .04), p(8.8, -.08)),
          _ => (p(-1.4, .1), p(1.4, -.05)),
        };
        final loop = PlanetLoop.detect(outer, scale);
        final slash = segment(a, b);
        if (loop != null &&
            loop.cuts(slash, scale) &&
            loop.contents(page) != null)
          falseErases++;
        attempts++;
      }
    }
    debugPrint('negative=$attempts falseErases=$falseErases');
    expect(falseErases, 0);
  });
}
