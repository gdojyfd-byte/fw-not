// Run explicitly with flutter test test/fw_panel_screenshots.dart.
// Capture each existing panel and verify its bounds in 32 configurations.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_quill/flutter_quill.dart'
    show FlutterQuillLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:golden_screenshot/golden_screenshot.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/toolbar/floating_dock.dart';
import 'package:saber/components/toolbar/fw_panel.dart';
import 'package:saber/components/toolbar/size_picker.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'planet_lasso_test.dart' show mark;
import 'utils/test_mock_channel_handlers.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    setupMockPathProvider();
    setupMockPrinting();
    setupMockWindowManager();
    FlavorConfig.setup();
    await FileManager.init();
    await LocaleSettings.setLocaleRaw('tr');
    await loadAppFonts();
  });
  for (final mode in Brightness.values)
    for (final accent in [false, true])
      for (final narrow in [false, true])
        for (final side in ['up', 'down', 'left', 'right']) {
          final label =
              '${mode.name}-${accent ? 'custom' : 'purple'}-${narrow ? 'narrow' : 'wide'}-$side';
          testWidgets(label, (tester) async {
            final dir = Directory('build/fw-panels/$label')
              ..createSync(recursive: true);
            stows.lastTool.value = .fountainPen;
            Select.currentSelect.unselect();
            final shadows = debugDisableShadows;
            debugDisableShadows = false;
            addTearDown(() => debugDisableShadows = shadows);
            tester.view.devicePixelRatio = 1;
            tester.view.physicalSize = narrow
                ? const Size(360, 480)
                : const Size(1000, 820);
            final key = GlobalKey();
            final l = t.editor.toolbar, b = t.editor.fwSelection;
            final pen = Pen.fountainPen();
            stows.editorDock.value = side;
            stows.accentColor.value = accent ? const Color(0xff008779) : null;
            Pen.currentPen = pen;
            final theme = SaberTheme.createThemeFromSeed(
              Colors.amber,
              mode,
              .android,
            );
            Future<void> snap(String name) async {
              await tester.pumpAndSettle();
              final panels = find.byType(FwSurface);
              {
                expect(panels, findsWidgets, reason: name);
                for (final e in panels.evaluate()) {
                  final rect = tester.getRect(find.byWidget(e.widget));
                  expect(
                    rect.intersect(Offset.zero & tester.view.physicalSize),
                    rect,
                    reason: name,
                  );
                  if (name != 'size')
                    expect(
                      rect.overlaps(
                        tester.getRect(find.byKey(const ValueKey('fw-dock'))),
                      ),
                      isFalse,
                      reason: name,
                    );
                }
              }
              final boundary =
                  key.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary;
              await tester.runAsync(() async {
                final image = await boundary.toImage();
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await File('${dir.path}/$name.png')
                    .writeAsBytes(bytes!.buffer.asUint8List());
                image.dispose();
              });
            }

            Future<void> tap(String label) async {
              final inDock = find.descendant(
                of: find.byKey(const ValueKey('fw-dock')),
                matching: find.byTooltip(label),
              );
              final f = inDock.evaluate().isNotEmpty
                  ? inDock.first
                  : find.byTooltip(label).first;
              await tester.ensureVisible(f);
              await tester.pumpAndSettle();
              await tester.tap(f);
              await tester.pumpAndSettle();
            }

            await tester.pumpWidget(
              RepaintBoundary(
                key: key,
                child: TranslationProvider(
                  child: MaterialApp(
                    debugShowCheckedModeBanner: false,
                    localizationsDelegates: const [
                      FlutterQuillLocalizations.delegate,
                    ],
                    theme: theme,
                    home: Editor(),
                  ),
                ),
              ),
            );
            final editor = tester.state<EditorState>(find.byType(Editor));
            addTearDown(editor.cancelAutosaveAndMarkSaved);
            await tester.pumpAndSettle();
            for (final item in [
              ('fountain', pen),
              ('ballpoint', Pen.ballpointPen()),
              ('shape', ShapePen()),
            ]) {
              Pen.currentPen = item.$2;
              editor.currentTool = item.$2;
              tester.element(find.byType(Editor)).markNeedsBuild();
              await tester.pumpAndSettle();
              await tap(item.$2.name);
              await snap('quick-${item.$1}');
              if (item.$1 == 'fountain') {
                await tap(b.lineStyle);
                await snap('line-styles');
                await tester.tap(find.text(b.dashDot));
                await tester.pumpAndSettle();
                await snap('quick-pattern');
              }
              await tap(b.allSettings);
              await snap(item.$1);
              if (item.$1 == 'fountain') {
                await tester.ensureVisible(
                  find.text(t.editor.penOptions.cursor),
                );
                await tester.pumpAndSettle();
                if (!stows.penCursors[pen.toolId]!.value.enabled) {
                  await tester.tap(find.text(t.editor.penOptions.cursor));
                  await tester.pumpAndSettle();
                }
                await tester.ensureVisible(
                  find.text(t.editor.penOptions.reset),
                );
                await snap('cursor');
              }
              await tap(item.$2.name);
            }
            for (final item in [
              ('pencil', t.editor.pens.pencil),
              ('marker', t.editor.pens.highlighter),
              ('lasso', l.select),
            ]) {
              await tap(item.$2);
              await snap('quick-${item.$1}');
              await tap(b.allSettings);
              await snap(item.$1);
              await tap(item.$2);
            }
            await tap(Pen.currentPen.name);
            await tap(l.toggleColors);
            await snap('color');
            await tap(l.toggleColors);
            await tap(l.export);
            await snap('export');
            await tap(l.export);
            await tap(l.toggleEraser);
            await snap('eraser');
            await tap(l.toggleEraser);
            await tap(l.text);
            await snap('text');
            await tap(l.text);
            final page = editor.coreInfo.pages.first;
            final box = page.renderBox!;
            final center = tester.getCenter(find.byType(FloatingDock));
            final ink = mark(page, [
              for (int i = 0; i < 130; i++)
                box.globalToLocal(
                  center +
                      Offset(
                        (i - 65) * (narrow ? 0.75 : 1.7),
                        30 * math.sin(i / 9),
                      ),
                ),
            ])..options.size = 5;
            page.strokes.add(ink);
            final select = Select.currentSelect;
            editor.currentTool = select;
            select.selectResult = SelectResult(
              pageIndex: 0,
              pageIndexStart: 0,
              strokes: [ink],
              images: [],
              path: Path()..addRect(ink.sampleBounds),
            );
            select.doneSelecting = true;
            tester.element(find.byType(Editor)).markNeedsBuild();
            await snap('selection');
            for (final item in [
              ('more', b.more),
              ('selection-color', b.color),
              ('width', b.width),
              ('angle', b.angle),
            ]) {
              await tap(item.$2);
              await snap(item.$1);
              await tap(
                MaterialLocalizations.of(tester.element(find.byType(Editor)))
                    .closeButtonLabel,
              );
            }
            editor.cancelAutosaveAndMarkSaved();
            await tester.pumpWidget(const SizedBox.shrink());
            await tester.pumpAndSettle();

            await tester.pumpWidget(
              RepaintBoundary(
                key: key,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: theme,
                  home: Scaffold(
                    body: Center(
                      child: SizePicker(
                        axis: (side == 'up' || side == 'down')
                            ? Axis.horizontal
                            : Axis.vertical,
                        pen: pen,
                      ),
                    ),
                  ),
                ),
              ),
            );
            await snap('size');
          });
        }
}
