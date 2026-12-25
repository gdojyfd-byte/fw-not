import 'dart:math';

class PenCursor {
  const new({
    this.enabled = true,
    this.fixed = false,
    this.factor = 1,
    this.pixels = 8,
    this.useInk = false,
    this.opacity = 1,
  });

  final bool enabled, fixed, useInk;
  final double factor, pixels, opacity;

  double diameter(double size, double scale) =>
      max(3.0, fixed ? pixels : size * scale * factor);

  PenCursor copyWith({
    bool? enabled,
    bool? fixed,
    bool? useInk,
    double? factor,
    double? pixels,
    double? opacity,
  }) => PenCursor(
    enabled: enabled ?? this.enabled,
    fixed: fixed ?? this.fixed,
    useInk: useInk ?? this.useInk,
    factor: factor ?? this.factor,
    pixels: pixels ?? this.pixels,
    opacity: opacity ?? this.opacity,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'fixed': fixed,
    'useInk': useInk,
    'factor': factor,
    'pixels': pixels,
    'opacity': opacity,
  };
  factory fromJson(Object data) {
    final map = data as Map;
    return PenCursor(
      enabled: map['enabled'] != false,
      fixed: map['fixed'] == true,
      useInk: map['useInk'] == true,
      factor: (map['factor'] as num).toDouble().clamp(.5, 2),
      pixels: (map['pixels'] as num).toDouble().clamp(2, 40),
      opacity: (map['opacity'] as num).toDouble().clamp(.2, 1),
    );
  }
}
