import 'package:sbn/tool_id.dart';

/// Alternating painted and blank distances in nib widths. A zero-length
/// painted interval is one round impression of the nib.
enum InkPattern {
  solid([]),
  dotted([0, 2.4]),
  longDash([6, 3]),
  shortDash([2, 2.4]),
  dashDot([0, 2.5, 5, 2.5]),
  mixed([6, 2.5, 2, 2.5, 2, 2.5]);

  new(this.intervals);
  final List<double> intervals;

  static bool supports(ToolId id) => id == .fountainPen || id == .ballpointPen;
  static InkPattern read(Object? name) {
    for (final style in values) {
      if (style.name == name) return style;
    }
    return solid;
  }
}
