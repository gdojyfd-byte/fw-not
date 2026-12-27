import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/components/canvas/image/editor_image.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:sbn/tool_id.dart';

class LassoFilter {
  const new({this.types = 31, this.includeLocked = false});
  final int types;
  final bool includeLocked;
  bool accepts(Stroke s) {
    if (s.locked && !includeLocked) return false;
    final mask = s.editableGeometry != null || s.toolId == .shapePen
        ? 8
        : switch (s.toolId) {
            .pencil => 2,
            .highlighter => 4,
            _ => 1,
          };
    return types & mask != 0;
  }
}

class Select extends Tool {
  new _();

  static final _currentSelect = Select._();
  static Select get currentSelect => _currentSelect;

  /// The minimum fraction of stroke length or image area
  /// for it to be selected.
  static const minPercentInside = 0.7;

  var selectResult = SelectResult(
    pageIndex: -1,
    strokes: const [],
    images: const [],
    path: Path(),
    pageIndexStart: null,
  );
  var doneSelecting = false;

  @override
  ToolId get toolId => .select;

  void unselect() {
    doneSelecting = false;
    selectResult.pageIndex = -1;
  }

  Color? getDominantStrokeColor() {
    if (!doneSelecting) return null;
    if (selectResult.strokes.isEmpty) return null;

    final colorDistribution = <Color, int>{};
    for (final stroke in selectResult.strokes) {
      colorDistribution.update(
        stroke.color,
        (value) => value + stroke.length,
        ifAbsent: () => stroke.length,
      );
    }
    assert(colorDistribution.isNotEmpty);

    return colorDistribution.entries.reduce((a, b) {
      return a.value > b.value ? a : b;
    }).key;
  }

  Offset? _corner;
  void onDragStart(Offset position, int pageIndex, {bool rectangle = false}) {
    _corner = rectangle ? position : null;
    doneSelecting = false;
    selectResult = SelectResult(
      pageIndex: pageIndex,
      strokes: [],
      images: [],
      path: Path(),
      pageIndexStart: pageIndex,
    );
    selectResult.path.moveTo(position.dx, position.dy);
    onDragUpdate(position);
  }

  void onDragUpdate(Offset position) {
    if (_corner case final corner?) {
      selectResult.path = Path()..addRect(Rect.fromPoints(corner, position));
    } else {
      selectResult.path.lineTo(position.dx, position.dy);
    }
  }

  /// Adds the indices of any [strokes] that are inside the selection area
  /// to [selectResult.indices].
  void onDragEnd(
    List<Stroke> strokes,
    List<EditorImage> images, {
    LassoFilter filter = const LassoFilter(),
    bool touch = false,
  }) {
    selectResult.path.close();
    doneSelecting = true;

    selectResult = inside(
      selectResult.path,
      selectResult.pageIndex,
      strokes,
      images,
      filter: filter,
      touch: touch,
    );
  }

  static SelectResult inside(
    Path path,
    int pageIndex,
    Iterable<Stroke> strokes,
    Iterable<EditorImage> images, {
    LassoFilter filter = const LassoFilter(),
    bool touch = false,
    bool expandGroups = true,
  }) {
    final bounds = path.getBounds();
    final candidates = strokes
        .where((s) => !s.isEmpty && filter.accepts(s))
        .toList();
    final hits = <Stroke>{};
    final groups = <String>{};
    for (final s in candidates) {
      if (!bounds.overlaps(
        s.lowQualityPath.getBounds().inflate(s.options.size),
      ))
        continue;
      final points = s.positions;
      // Legacy circle and rectangle objects store an outline instead of samples.
      final line = points.length < 2
          ? [...s.lowQualityPolygon, s.lowQualityPolygon.first]
          : points;
      if (touch
          ? (points.isNotEmpty && intersects(path, s.lowQualityPath)) ||
                coverage(path, line, any: true) > 0
          : coverage(path, line) >= minPercentInside) {
        hits.add(s);
        if (expandGroups && s.groupId != null) groups.add(s.groupId!);
      }
    }
    final photos = images
        .where(
          (i) =>
              filter.types & 16 != 0 &&
              (filter.includeLocked || !i.locked) &&
              i is! PdfEditorImage,
        )
        .toList();
    final imageHits = <EditorImage>{};
    for (final image in photos) {
      if (!bounds.overlaps(image.dstRect)) continue;
      if (touch
          ? intersects(path, Path()..addRect(image.dstRect))
          : rectPercentInside(path, image.dstRect) >= minPercentInside) {
        imageHits.add(image);
        if (expandGroups && image.groupId != null) groups.add(image.groupId!);
      }
    }
    return SelectResult(
      pageIndex: pageIndex,
      pageIndexStart: pageIndex,
      path: path,
      strokes: [
        for (final s in candidates)
          if (hits.contains(s) || groups.contains(s.groupId)) s,
      ],
      images: [
        for (final i in photos)
          if (imageHits.contains(i) || groups.contains(i.groupId)) i,
      ],
    );
  }

  static bool intersects(Path a, Path b) =>
      !Path.combine(PathOperation.intersect, a, b).getBounds().isEmpty;

  // Integrate by distance, independent of pen sample rate or vertex count.
  static double coverage(Path path, List<Offset> line, {bool any = false}) {
    if (line.isEmpty) return 0;
    double total = 0, inside = 0;
    for (int i = 1; i < line.length; i++) {
      final a = line[i - 1], b = line[i];
      final length = (b - a).distance;
      if (length == 0 || !length.isFinite) continue;
      final n = min(4096, length.ceil());
      total += length;
      for (int j = 0; j < n; j++) {
        if (!path.contains(Offset.lerp(a, b, (j + .5) / n)!)) continue;
        if (any) return 1;
        inside += length / n;
      }
    }
    return total == 0 ? (path.contains(line.first) ? 1 : 0) : inside / total;
  }

  static double rectPercentInside(Path selection, Rect rect) {
    const grid = 40;
    int count = 0;
    for (int x = 0; x < grid; x++) {
      for (int y = 0; y < grid; y++) {
        if (selection.contains(
          Offset(
            rect.left + rect.width * (x + .5) / grid,
            rect.top + rect.height * (y + .5) / grid,
          ),
        ))
          count++;
      }
    }
    return count / (grid * grid);
  }
}

class SelectResult {
  int pageIndex;
  final List<Stroke> strokes;
  final List<EditorImage> images;
  final bool orbit;
  Path path;
  int? pageIndexStart;

  new({
    required this.pageIndex,
    required this.strokes,
    required this.images,
    this.orbit = false,
    required this.path,
    required this.pageIndexStart,
  });

  bool get isEmpty {
    return strokes.isEmpty && images.isEmpty;
  }

  SelectResult copyWith({
    int? pageIndex,
    List<Stroke>? strokes,
    List<EditorImage>? images,
    bool? orbit,
    Path? path,
    int? pageIndexStart,
  }) {
    return SelectResult(
      pageIndex: pageIndex ?? this.pageIndex,
      strokes: strokes ?? this.strokes,
      images: images ?? this.images,
      orbit: orbit ?? this.orbit,
      path: path ?? this.path,
      pageIndexStart: pageIndexStart ?? this.pageIndexStart,
    );
  }
}
