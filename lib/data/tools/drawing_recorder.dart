import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:stow_plain/stow_plain.dart';

/// Session-only input diagnostics. No file is created until the user shares.
/// The clock and coordinates start at zero for each stroke.
class DrawingRecorder {
  new() {
    enabled.addListener(() {
      if (!enabled.value) {
        cancel();
        _strokes.clear();
      }
    });
  }

  static final instance = DrawingRecorder();
  final enabled = PlainStow('drawingRecorder', false, volatile: true);
  final _strokes = Queue<List<List<num?>>>();
  final _clock = Stopwatch();
  List<List<num?>>? _current;
  Duration? _start;
  Offset _origin = Offset.zero;

  bool get isEmpty => _strokes.isEmpty;

  void start(Offset position, Duration? time, double? pressure) {
    if (!enabled.value) return;
    _clock
      ..reset()
      ..start();
    _start = time;
    _origin = position;
    _current = [];
    add(position, time, pressure);
  }

  void add(Offset position, Duration? time, double? pressure) {
    final samples = _current;
    if (samples == null) return;
    final delta = position - _origin;
    final us = time != null && _start != null
        ? (time - _start!).inMicroseconds
        : _clock.elapsedMicroseconds;
    final elapsed = samples.isEmpty ? 0 : us;
    samples.add([delta.dx, delta.dy, elapsed, pressure]);
  }

  void cancel() {
    _current = null;
    _start = null;
    _origin = Offset.zero;
    _clock.stop();
  }

  void complete() {
    final samples = _current;
    cancel();
    if (samples == null) return;
    if (_strokes.length == 20) _strokes.removeFirst();
    _strokes.add(samples);
  }

  Uint8List exportJson() => utf8.encode(
    jsonEncode({
      'columns': ['xScreenPx', 'yScreenPx', 'elapsedUs', 'pressure'],
      'strokes': _strokes.toList(),
    }),
  );
}
