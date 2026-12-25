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
    return same ? fountain : original;
  }

  Map<String, dynamic> toJson() => {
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

/// Causal filter with a raw live tip. Only the preceding sample is smoothed
/// once its two neighbours are known, so the pen never trails the pointer.
class InkDynamics {
  new(this.feel, this.fountain, this.scale);
  final PenFeel feel;
  final bool fountain;
  final double scale;
  Offset? _previous, _older;
  Duration? _time;
  var _length = 0.0, _speed = 0.0, _startSpeed = 0.0, _pressure = .5;
  var _segments = 0;

  void add(
    List<PointVector> points,
    StrokeOptions options,
    Offset point,
    double? pressure,
    Duration? time,
  ) {
    final previous = _previous;
    if (previous == null) {
      options
        ..isComplete = true
        ..streamline = 0;
      if (fountain) {
        options
          ..simulatePressure = false
          ..thinning = feel.pressure
          ..smoothing = .32;
      }
    } else {
      final step = (point - previous).distance;
      final micros = time == null || _time == null
          ? 0
          : (time - _time!).inMicroseconds;
      final speed = min(
        2400.0,
        step * scale * 1e6 / (micros > 0 ? micros : 8333),
      );
      _length += step;
      _speed = _segments == 0 ? speed : _speed * .55 + speed * .45;
      if (_segments < 3)
        _startSpeed = (_startSpeed * _segments + speed) / (_segments + 1);
      _segments++;
      final older = _older;
      if (older != null && feel.stability > 0) {
        final incoming = previous - older, outgoing = point - previous;
        final chord = point - older;
        if (chord.distanceSquared > 0) {
          final t =
              ((incoming.dx * chord.dx + incoming.dy * chord.dy) /
                      chord.distanceSquared)
                  .clamp(0.0, 1.0);
          final deviation = older + chord * t - previous;
          final corner =
              incoming.dx * outgoing.dx + incoming.dy * outgoing.dy <= 0;
          if (!corner) {
            final amount = feel.stability / (1 + _speed / 450);
            final adjusted =
                previous +
                deviation *
                    min(amount, 1.6 / max(.001, deviation.distance * scale));
            points.last = PointVector.fromOffset(
              offset: adjusted,
              pressure: points.last.pressure,
            );
          }
        }
      }
      void taper(StrokeEndOptions end, double velocity) {
        final factor = ((velocity - 160) / 620).clamp(0.0, 1.0);
        final length =
            feel.sharpness *
            factor *
            min(
              options.size * 3.5,
              max(0.0, _length - options.size * 1.5) * .4,
            );
        end
          ..taperEnabled = length > 0
          ..customTaper = length > 0 ? length : null;
      }

      taper(options.start, _startSpeed);
      taper(options.end, _speed);
    }

    if (fountain) {
      final value = (pressure ?? .5).clamp(0.0, 1.0);
      final delta = value - .5;
      final target = .5 + delta * (.18 + 1.64 * delta.abs());
      _pressure += (target - _pressure) * (_segments == 0 ? 1 : .35);
      pressure = _pressure;
    }
    points.add(PointVector.fromOffset(offset: point, pressure: pressure));
    _older = previous;
    _previous = point;
    _time = time;
  }
}
