import 'dart:math';

/// Distances in logical screen pixels, angles in radians.
abstract final class HoldConfig {
  static const selectionDelay = Duration(milliseconds: 500);
  static const hitRadius = 10.0;
  static const handleRadius = 22.0;
  static const delay = Duration(milliseconds: 700);
  static const jitter = 4.0;
  static const minLength = 40.0;
  static const lineError = .05;
  static const edgeError = .10;
  static const snap = 3 * pi / 180;
  static const minEdge = 24.0;
  static const minTurn = 25 * pi / 180;
  static const close = 24.0;
  static const closedDragSlop = 12.0;
  static const cornerSnap = 6 * pi / 180;
  static const rightAngleError = 10 * pi / 180;
  static const oppositeError = .15;
  static const squareError = .12;
  static const circleError = .08;
  static const minCurve = 60.0;
  static const ovalCorner = 50 * pi / 180;
  static const turnError = 1.0;
  static const ellipseError = .14;
  static const curveError = .24;
  static const roundedError = .16;
  static const maxEdges = 64;
  static const sampleStep = 3.0;
  static const pointTolerance = .01;
}
