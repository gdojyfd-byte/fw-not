import 'dart:math';
import 'dart:ui';

import 'package:perfect_freehand/perfect_freehand.dart';

extension IndependentOptions on StrokeOptions {
  StrokeOptions detached({bool? complete}) => copyWith(
    isComplete: complete,
    start: start.copyWith(customTaper: start.customTaper),
    end: end.copyWith(customTaper: end.customTaper),
  );
}

/// Preferences affect only the acquisition of new points. Neither the
/// renderer nor the file reader needs access to these settings.
class PenFeel {
  const new({
    this.sharpness = 0,
    this.pressure = .5,
    this.stability = 0,
    this.active = false,
  });
  static const natural = PenFeel(stability: .6, active: true);
  static const fountain = PenFeel(sharpness: 1, stability: .6, active: true);
  static const original = PenFeel();
  final double sharpness, pressure, stability;
  final bool active;

  PenFeel adjust({double? sharpness, double? pressure, double? stability}) =>
      PenFeel(
        active: true,
        sharpness: sharpness ?? this.sharpness,
        pressure: pressure ?? this.pressure,
        stability: stability ?? this.stability,
      );

  static PenFeel migrate(StrokeOptions saved, StrokeOptions previousDefault) {
    final same =
        saved.copyWith(
          size: previousDefault.size,
          isComplete: previousDefault.isComplete,
        ) ==
        previousDefault;
    return same ? natural : original;
  }

  bool matches(PenFeel other) =>
      active == other.active &&
      sharpness == other.sharpness &&
      stability == other.stability &&
      pressure == other.pressure;

  // Only the exact v1 default changes. A deliberately selected Fountain
  // preset saved by newer builds must survive subsequent launches.
  static PenFeel readFountain(Object json) {
    final saved = PenFeel.fromJson(json);
    return !(json as Map).containsKey('version') && saved.matches(fountain)
        ? natural
        : saved;
  }

  Map<String, dynamic> toJson() => {
    'version': 2,
    'sharpness': sharpness,
    'pressure': pressure,
    'stability': stability,
    'active': active,
  };
  factory fromJson(Object json) {
    final map = json as Map;
    double slider(String key) => (map[key] as num).toDouble().clamp(0, 1);
    return PenFeel(
      sharpness: slider('sharpness'),
      pressure: slider('pressure'),
      stability: slider('stability'),
      active: map['active'] == true,
    );
  }
}

/// Refit only the trailing window as samples arrive. The first and last
/// positions are always raw, so lifting the pen never requires a final pass.
class InkDynamics {
  new(this.feel, this.fountain, this.scale);
  final PenFeel feel;
  final bool fountain;
  final double scale;
  // Used by the legacy recognizer only while the stroke is live.
  final raw = <Offset>[];
  final _tail = <({Offset point, double radius})>[];
  Duration? _time;
  var _length = 0.0, _speed = 0.0, _startSpeed = 0.0, _pressure = .5;
  var _elapsed = 0.0;
  Offset? _velocity;

  void add(
    List<PointVector> points,
    StrokeOptions options,
    Offset point,
    double? pressure,
    Duration? time,
  ) {
    raw.add(point);
    final micros = time == null || _time == null
        ? 0
        : (time - _time!).inMicroseconds;
    final dt = (micros > 0 ? micros : 8333) / 1e6;
    _time = time;
    if (points.isEmpty) {
      options
        ..isComplete = true
        ..streamline = 0;
      if (fountain) {
        options
          ..simulatePressure = false
          ..thinning = .8 * feel.pressure
          ..smoothing = .32 * feel.stability;
        options.end
          ..taperEnabled = false
          ..customTaper = null;
      }
    } else {
      final delta = point - points.last;
      // Average velocity vectors over time, so alternating pixel steps
      // don't register as bursts of speed on high polling rate mice.
      final velocity = delta * (scale / dt);
      _velocity = Offset.lerp(
        _velocity ?? velocity,
        velocity,
        1 - exp(-dt / .016),
      )!;
      _speed = min(2400, _velocity!.distance);
      if (_elapsed < .024) {
        _startSpeed = (point - points.first).distance * scale / (_elapsed + dt);
      }
      _elapsed += dt;
      _length += delta.distance;
      _taper(options.start, options.size, _startSpeed, 6);
      if (!fountain) _taper(options.end, options.size, _speed, 10);
    }
    if (fountain) {
      final target = (pressure ?? .5).clamp(0.0, 1.0);
      // A short time constant rejects jitter without compressing the
      // pressure range. Respond faster to intentional pressure steps.
      final tau = (target - _pressure).abs() > .08 ? .004 : .012;
      _pressure +=
          (target - _pressure) * (points.isEmpty ? 1 : 1 - exp(-dt / tau));
      pressure = _pressure;
    }

    if (feel.stability > 0) {
      // Keep the last sample provisional until it has moved far enough.
      if (_tail.length >= 2 &&
          (_tail.last.point - _tail[_tail.length - 2].point).distance * scale <
              1.5) {
        _tail.removeLast();
        points.removeLast();
      }
      // A short time window with screen-space bounds for slow and fast strokes.
      final radius = (12 + min(10.0, _speed * .024)) * feel.stability;
      _tail.add((point: point, radius: radius));
      if (_tail.length > 40) _tail.removeAt(0);
    }
    points.add(PointVector.fromOffset(offset: point, pressure: pressure));
    if (feel.stability > 0) _smooth(points);
  }

  void _taper(
    StrokeEndOptions end,
    double size,
    double velocity,
    double widths,
  ) {
    final factor = ((velocity - 160) / 500).clamp(0.0, 1.0);
    final length =
        feel.sharpness *
        factor *
        min(size * widths, max(0.0, _length - size * 1.5) * .48);
    end
      ..taperEnabled = length > 0
      ..customTaper = length > 0 ? length : null;
  }

  void finish(StrokeOptions options) {
    if (fountain)
      _taper(
        options.end,
        options.size,
        _speed,
        min(4, 18 / (scale * options.size)),
      );
  }

  void _smooth(List<PointVector> points) {
    final last = _tail.length - 1;
    final base = points.length - _tail.length;
    // Above the default, ease the wider kernel towards zero at its edges.
    final extra = (feel.stability - .6).clamp(0.0, .4) / .4;
    for (var i = last - 1; i >= max(1, last - 16); i--) {
      final sample = _tail[i];
      var sum = Offset.zero, weight = 1.0;
      var distance = 0.0, limit = double.infinity;
      for (var j = 1; j <= min(i, last - i); j++) {
        final left = _tail[i - j].point, right = _tail[i + j].point;
        distance +=
            ((_tail[i - j + 1].point - left).distance +
                (right - _tail[i + j - 1].point).distance) *
            scale /
            2;
        if (distance >= sample.radius) break;
        final a = left - sample.point, b = right - sample.point;
        // Anchor right-angle corners over several pixels, not individual
        // quantized steps. Bound the displacement of tight hairpins.
        if (distance >= 4) {
          final product = a.distance * b.distance;
          final dot = a.dx * b.dx + a.dy * b.dy;
          final nearLeft = _tail[i - 1].point - sample.point;
          final nearRight = _tail[i + 1].point - sample.point;
          if (product > 0 &&
              dot.abs() < .16 * product &&
              (nearLeft.dx * nearRight.dx + nearLeft.dy * nearRight.dy).abs() <
                  .16 * nearLeft.distance * nearRight.distance) {
            sum = Offset.zero;
            break;
          }
          if (dot > 0) limit = 3 / scale;
        }
        final linear = 1 - distance / sample.radius;
        final w = linear * (1 - extra * (1 - linear));
        sum += (a + b) * w;
        weight += 2 * w;
      }
      final fit =
          sample.point + sum * min(1 / weight, limit / max(.001, sum.distance));
      final index = base + i;
      points[index] = PointVector.fromOffset(
        offset: fit,
        pressure: points[index].pressure,
      );
    }
  }
}
