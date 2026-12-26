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
    this.liveliness,
  });
  static const natural = PenFeel(stability: .35, liveliness: .6, active: true);
  static const _oldNatural = PenFeel(stability: .6, active: true);
  static const fountain = PenFeel(sharpness: 1, stability: .6, active: true);
  static const original = PenFeel();
  final double sharpness, pressure, stability;
  final bool active;

  // Null preserves the acquisition algorithm for Fountain and pre-existing
  // custom pens. Zero is a deliberate constant-width Natural setting.
  final double? liveliness;

  PenFeel adjust({
    double? sharpness,
    double? pressure,
    double? stability,
    double? liveliness,
  }) => PenFeel(
    active: true,
    liveliness: liveliness ?? this.liveliness,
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
      liveliness == other.liveliness &&
      pressure == other.pressure;

  // Migrate only the defaults shipped in the corresponding versions.
  factory readFountain(Object json) {
    final saved = PenFeel.fromJson(json);
    final version = (json as Map)['version'];
    if (version == null && saved.matches(fountain)) return natural;
    if (version == 2 && saved.matches(_oldNatural)) {
      // A fresh instance lets Stow replace the old stored value even when
      // the in-memory default is already the new Natural preset.
      return natural.adjust();
    }
    return saved;
  }

  Map<String, dynamic> toJson() => {
    'version': liveliness == null ? 2 : 3,
    if (liveliness != null) 'liveliness': liveliness,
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
      liveliness: map['liveliness'] is num ? slider('liveliness') : null,
    );
  }
}

/// A per-input, in-memory geometric moving average. Preview strokes and
/// cancelled or recognized shapes never train the next freehand stroke.
class WritingPace {
  static const initial = 1300.0;
  double _average = initial;
  double get factor => _average / initial;

  void observe(double pixels, double seconds) {
    if (pixels < 16 || seconds < .04) return;
    final mean = (pixels / seconds).clamp(65.0, 1900.0);
    _average *= pow(mean / _average, .18).toDouble();
  }
}

/// Refit only the trailing window as samples arrive. The first and last
/// positions are always raw, so lifting the pen never requires a final pass.
class InkDynamics {
  new(
    this.feel,
    this.fountain,
    this.scale, {
    WritingPace? pace,
    this.fluid = false,
  }) : _pace = pace,
       _speedScale = pace?.factor ?? 1;
  final bool fluid;
  final WritingPace? _pace;
  final double _speedScale;
  bool get _natural => fountain && feel.liveliness != null;
  var _width = 1.0;
  final _entry = <double>[];
  var _starting = true;
  final PenFeel feel;
  final bool fountain;
  final double scale;
  // Recognition and lasso gestures use input coordinates before smoothing.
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
          ..thinning = _natural ? .5 : .8 * feel.pressure
          ..smoothing = .32 * feel.stability;
        if (_natural) {
          options.start
            ..taperEnabled = false
            ..customTaper = null;
        }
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
      if (!_natural || feel.liveliness != 0)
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
      pressure = _natural ? _naturalPressure(options.size, dt) : _pressure;
    }

    if (feel.stability > 0) {
      if (_tail.length >= 2 && _replaceTip(point)) {
        _tail.removeLast();
        if (_entry.isNotEmpty) _entry.removeLast();
        points.removeLast();
      }
      // A short time window with screen-space bounds for slow and fast strokes.
      final radius = (12 + min(10.0, _speed * .024)) * feel.stability;
      _tail.add((point: point, radius: radius));
      if (_tail.length > 40) _tail.removeAt(0);
    }
    points.add(PointVector.fromOffset(offset: point, pressure: pressure));
    if (_natural && _starting) {
      _entry.add(pressure!);
      // Dots and tiny dashes need a full cap. Reveal the start ramp while
      // drawing the first two widths, never by revisiting ink on lift.
      final reveal = (_length / options.size - 1).clamp(0.0, 1.0);
      for (
        var i = reveal == 0 ? _entry.length - 1 : 0;
        i < _entry.length;
        i++
      ) {
        points[i] = points[i].copyWith(
          pressure: .5 + (_entry[i] - .5) * reveal,
        );
      }
      if (reveal == 1) {
        _starting = false;
        _entry.clear();
      }
    }
    if (feel.stability > 0) _smooth(points);
  }

  bool _replaceTip(Offset next) {
    final previous = _tail[_tail.length - 2].point;
    final step = _tail.last.point - previous;
    final length = step.distance * scale;
    if (!fluid || !_natural || length < .5 || length >= 1.5) {
      return length < 1.5;
    }
    // Keep the original spacing on straight runs. Retain fine movements
    // when skipping the provisional sample would cut across a bend.
    final outgoing = next - _tail.last.point;
    if (step.dx * outgoing.dx + step.dy * outgoing.dy < 0) return false;
    final chord = next - previous;
    final area = (step.dx * chord.dy - step.dy * chord.dx).abs();
    return area * scale < .05 * chord.distance;
  }

  double _naturalPressure(double size, double dt) {
    final amount = feel.liveliness! / .6;
    if (amount == 0) return .5;
    // The filtered velocity is in logical screen pixels/s. Averaging
    // vectors rather than magnitudes also lowers speed at sharp turns.
    final speed = max(1.0, _speed / _speedScale);
    final fraction = (log(speed / 700) / log(1850 / 700)).clamp(0.0, 1.0);
    final velocityWidth = 1.5 - .9 * pow(fraction, 1.65);
    final pressureWidth = 1 + 1.6 * feel.pressure * (_pressure - .5);
    final target = (1 + amount * (velocityWidth * pressureWidth - 1)).clamp(
      .5,
      1.5,
    );
    if (_elapsed > 0) _width += (target - _width) * (1 - exp(-dt / .030));
    final t = (_length / (7 * size)).clamp(0.0, 1.0);
    final ramp = t * t * (3 - 2 * t);
    final start = 1 - .5 * min(1.0, amount);
    // Perfect Freehand with thinning .5 gives width / size = .5 + pressure.
    return (start + (_width - start) * ramp - .5).clamp(0.0, 1.0);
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
    // Natural has no final taper pass, even with a sharper entry.
    if (_natural) _pace?.observe(_length * scale, _elapsed);
    if (fountain && !_natural)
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
