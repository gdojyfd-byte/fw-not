import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_exporter.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/tools/select.dart';

/// Clip the exported page, never the app surface. Freeform corners stay transparent.
Future<Uint8List> selectionImage(
  EditorCoreInfo core,
  int index,
  Path clip, {
  SelectResult? items,
}) async {
  final page = core.pages[index];
  final bounds = clip.getBounds().intersect(Offset.zero & page.size);
  if (bounds.isEmpty) throw StateError('Empty crop');
  final isolated = items == null
      ? null
      : EditorPage(
          size: page.size,
          strokes: items.strokes,
          images: items.images,
        );
  final source = isolated == null ? core : core.copyWith(pages: [isolated]);
  final ratio = min(2.0, 3000 / page.size.longestSide);
  try {
    final image = await EditorExporter.screenshotPage(
      coreInfo: source,
      pageIndex: isolated == null ? index : 0,
      rasterizeAllStrokes: true,
      pixelRatio: ratio,
    );
    final recorder = PictureRecorder();
    Canvas(recorder)
      ..scale(ratio)
      ..translate(-bounds.left, -bounds.top)
      ..clipPath(clip)
      ..drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Offset.zero & page.size,
        Paint(),
      );
    final picture = recorder.endRecording();
    image.dispose();
    final out = await picture.toImage(
      (bounds.width * ratio).ceil(),
      (bounds.height * ratio).ceil(),
    );
    picture.dispose();
    try {
      return (await out.toByteData(format: .png))!.buffer.asUint8List();
    } finally {
      out.dispose();
    }
  } finally {
    isolated?.disposeClonedData();
  }
}
