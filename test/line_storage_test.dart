import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as im;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/_stroke.dart';
import 'package:saber/data/editor/editor_core_info.dart';
import 'package:saber/data/editor/editor_exporter.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/tools/ink_pattern.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/data/tools/selection_transform.dart';

import 'planet_lasso_test.dart' show mark, open;

void main() {
  setUpAll(FlavorConfig.setup);
  testWidgets('binary round trip, optional fwLine and full centerlines', (
    tester,
  ) async {
    final editor = await open(tester);
    final note = editor.coreInfo..backgroundPattern = .none;
    final page = note.pages.first;
    for (final style in InkPattern.values) {
      final y = 100.0 + style.index * 90;
      final stroke = mark(page, [
        for (int i = 0; i <= 100; i++) Offset(100 + i * 7.0, y),
      ])..pattern = style;
      stroke.options
        ..size = 8
        ..thinning = 0
        ..simulatePressure = false;
      page.strokes.add(stroke);
      final json = stroke.toJson();
      expect(json.containsKey('fwLine'), style != InkPattern.solid);
      expect(json['shape'], isNull);
      expect(json['p'], hasLength(101));
      final unknown = Stroke.fromJson(
        {...json, 'fwLine': 'future'},
        fileVersion: 13,
        pageIndex: 0,
        page: page,
      );
      expect(unknown.pattern, InkPattern.solid);
      expect(unknown.toJson().containsKey('fwLine'), isFalse);
    }
    final (bytes, _) = note.saveToBinary(currentPageIndex: 0);
    final restored = await EditorCoreInfo.loadFromFileContents(
      bsonBytes: bytes,
      path: 'patterns',
      onlyFirstPage: false,
    );
    addTearDown(restored.dispose);
    final strokes = restored.pages.first.strokes;
    expect(strokes.map((s) => s.pattern), InkPattern.values);
    for (final s in strokes) {
      expect(s.length, 101);
      expect(s.hitsInk(s.firstPosition + const Offset(9, 0), 0), isTrue);
    }
    final context = tester.element(find.byType(Scaffold).first);
    await tester.runAsync(() async {
      const save = bool.fromEnvironment('WRITE_SAMPLE');
      final dir = save
          ? (Directory('build/line-sample')..createSync(recursive: true))
          : await Directory.systemTemp.createTemp();
      if (save) await File('${dir.path}/sample.sbn2').writeAsBytes(bytes);
      final image = await EditorExporter.screenshotPage(
        coreInfo: restored,
        pageIndex: 0,
        rasterizeAllStrokes: true,
        pixelRatio: 1,
      );
      final width = image.width;
      final pixels = await image.toByteData();
      image.dispose();
      for (final style in InkPattern.values) {
        final row = 100 + style.index * 90;
        final colors = [
          for (int x = 115; x < 780; x++)
            pixels!.getUint8(4 * (row * width + x)),
        ];
        expect(colors, contains(lessThan(50)));
        expect(colors.any((v) => v > 230), style != InkPattern.solid);
      }
      if (save ||
          Process.runSync('gs', ['--version'], runInShell: true).exitCode ==
              0) {
        final pdf = await EditorExporter.generatePdf(restored, context);
        final path = '${dir.path}/sample.pdf';
        await File(path).writeAsBytes(await pdf.save());
        final result = await Process.run('gs', [
          '-sDEVICE=png16m',
          '-sPageList=1',
          '-o',
          '$path.png',
          path,
        ]);
        expect(result.exitCode, 0);
        final png = im.decodePng((await File('$path.png').readAsBytes()))!;
        for (final style in InkPattern.values) {
          final colors = [
            for (int x = 115; x < 780; x++)
              png.getPixel(x, 100 + style.index * 90).r,
          ];
          expect(colors, contains(lessThan(50)));
          expect(colors.any((v) => v > 230), style != InkPattern.solid);
        }
      }
      if (!save) await dir.delete(recursive: true);
    });
  });
  testWidgets('copy, transform and page transfer preserve the style', (
    tester,
  ) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final ink = mark(page, [const Offset(60, 90), const Offset(110, 150)])
      ..pattern = .dashDot;
    page.insertStroke(ink);
    final copy = ink.copy();
    final snapshot = SelectionSnapshot(
      SelectResult(
        pageIndex: 0,
        pageIndexStart: 0,
        strokes: [copy],
        images: [],
        path: Path()..addRect(ink.sampleBounds),
      ),
    );
    snapshot.apply(
      SelectionTransform(Offset.zero, dx: 2, dy: 2, widthScale: 2, angle: .4),
    );
    expect(copy.pattern, ink.pattern);
    snapshot.restore();
    expect(copy.pattern, ink.pattern);
    editor.coreInfo.pages.add(EditorPage());
    expect(editor.moveStrokeToPage(ink, 0, 1), isTrue);
    expect(editor.coreInfo.pages[1].strokes.single.pattern, InkPattern.dashDot);
  });
}
