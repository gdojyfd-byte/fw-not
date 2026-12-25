import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_quill/flutter_quill.dart'
    show FlutterQuillLocalizations, QuillSimpleToolbar;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/hud/canvas_gesture_lock_btn.dart';
import 'package:saber/components/canvas/hud/canvas_zoom_indicator.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/components/toolbar/color_bar.dart';
import 'package:saber/components/toolbar/dock_effects.dart';
import 'package:saber/components/toolbar/dock_layout.dart';
import 'package:saber/components/toolbar/export_bar.dart';
import 'package:saber/components/toolbar/floating_dock.dart';
import 'package:saber/components/toolbar/pen_modal.dart';
import 'package:saber/components/toolbar/toolbar_button.dart';
import 'package:saber/data/editor/dock_position.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'utils/test_mock_channel_handlers.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    setupMockPathProvider();
    setupMockPrinting();
    setupMockWindowManager();
    FlavorConfig.setup();
    await FileManager.init();
  });

  Future<void> open(WidgetTester tester, {bool reduce = false}) async {
    stows.editorDock.value = 'down';
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 800);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          localizationsDelegates: const [FlutterQuillLocalizations.delegate],
          theme: SaberTheme.createThemeFromSeed(
            FloatingDock.purple,
            .light,
            .linux,
          ),
          home: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
              child: Editor(),
            ),
          ),
        ),
      ),
    );
    final editor = tester.state<EditorState>(find.byType(Editor));
    addTearDown(editor.cancelAutosaveAndMarkSaved);
    await tester.pumpAndSettle();
  }

  final grip = find.byTooltip(t.editor.toolbar.moveDock);
  final dock = find.byKey(const ValueKey('fw-dock'));
  final effects = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is DockEffects,
  );
  const hold = Duration(milliseconds: 330);

  testWidgets('only an intentional grip drag changes the dock', (tester) async {
    await open(tester);
    final from = tester.getCenter(grip);
    const to = Offset(30, 100);
    Future<void> drag(PointerDeviceKind kind, Duration wait) async {
      final g = await tester.startGesture(from, kind: kind);
      await g.moveTo(to, timeStamp: wait);
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
    }

    await drag(.stylus, hold);
    await drag(.invertedStylus, hold);
    await drag(.touch, Duration.zero);
    final stylus = await tester.startGesture(
      const Offset(400, 400),
      kind: .stylus,
    );
    await drag(.touch, hold);
    await stylus.cancel();
    expect(stows.dockPosition, DockPosition.down);
    final g = await tester.startGesture(from);
    await g.moveTo(to, timeStamp: hold);
    await tester.pump();
    expect(effects, findsOneWidget);
    await g.cancel();
    await tester.pumpAndSettle();
    expect(stows.dockPosition, DockPosition.down);
    await drag(.touch, hold);
    expect(stows.dockPosition, DockPosition.topLeft);
    expect(tester.getSize(dock), const Size.square(194));
    final mouse = await tester.startGesture(
      tester.getCenter(grip),
      kind: .mouse,
    );
    await mouse.moveTo(const Offset(1270, 400));
    await tester.pump();
    await mouse.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 230));
    expect(effects, findsOneWidget);
    await tester.pumpAndSettle();
    expect(effects, findsNothing);
    expect(stows.dockPosition, DockPosition.right);
  });

  testWidgets('reduced motion places the dock immediately', (tester) async {
    await open(tester, reduce: true);
    final g = await tester.startGesture(tester.getCenter(grip), kind: .mouse);
    await g.moveTo(const Offset(630, 90));
    await tester.pump();
    await g.up();
    await tester.pump();
    expect(effects, findsNothing);
    expect(stows.dockPosition, DockPosition.up);
    expect(
      tester.getTopLeft(dock).dy,
      tester.getTopLeft(find.byType(FloatingDock)).dy + 12,
    );
  });

  testWidgets(
    'all buttons, pen settings and colors fit after rotation and resize',
    (tester) async {
      await open(tester);
      final pen = find.byWidgetPredicate((w) => w is PenModal);
      final colors = find.byType(ColorBar);
      void check(Finder finder) {
        final r = tester.getRect(finder);
        final viewport = tester.getRect(find.byType(FloatingDock));
        expect(r.intersect(viewport), r);
        expect(r.overlaps(tester.getRect(dock)), isFalse);
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.byTooltip(Pen.currentPen.name));
      await tester.pumpAndSettle();
      for (final menu in [pen, colors]) {
        for (final size in [
          const Size(1280, 800),
          const Size(800, 1280),
          const Size(320, 270),
          const Size(640, 260),
          const Size(500, 240),
          const Size(280, 220),
        ]) {
          tester.view.physicalSize = size;
          for (final pos in DockPosition.values) {
            stows.editorDock.value = pos.name;
            await tester.pumpAndSettle();
            check(menu);
            final viewport = tester.getTopLeft(find.byType(FloatingDock));
            expect(
              DockLayout.of(tester.element(grip)).shift(viewport),
              tester.getRect(dock),
            );
            expect(find.byType(ToolbarIconButton), findsNWidgets(14));
            if (size.shortestSide >= 800) {
              check(find.byType(CanvasZoomIndicator));
              for (var i = 0; i < 3; i++) {
                check(find.byType(CanvasGestureLockBtn).at(i));
              }
              final buttons = find.descendant(
                of: dock,
                matching: find.byType(IconButton),
              );
              expect(buttons, findsNWidgets(14));
              for (final button in buttons.evaluate()) {
                final r = tester.getRect(find.byWidget(button.widget));
                expect(r.shortestSide, greaterThanOrEqualTo(44));
                expect(r.intersect(tester.getRect(dock)), r);
              }
            }
          }
        }
        tester.view.physicalSize = const Size(1280, 800);
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip(t.editor.toolbar.toggleColors));
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'text, fullscreen and export survive docking and a narrow viewport',
    (tester) async {
      await open(tester);
      final labels = t.editor.toolbar;
      await tester.tap(find.byTooltip(labels.text));
      await tester.pump();
      for (final position in DockPosition.values) {
        stows.editorDock.value = position.name;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final format = tester.getRect(find.byType(QuillSimpleToolbar));
        expect(format.overlaps(tester.getRect(dock)), isFalse);
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.byTooltip(labels.text));
      await tester.pumpAndSettle();
      stows.editorToolbarShowInFullscreen.value = false;
      addTearDown(() => stows.editorToolbarShowInFullscreen.value = true);
      await tester.tap(find.byTooltip(labels.fullscreen));
      await tester.pumpAndSettle();
      expect(dock, findsNothing);
      expect(
        tester.widget<DockLayout>(find.byType(DockLayout)).bounds,
        Rect.zero,
      );
      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(dock, findsOneWidget);
      tester.view.physicalSize = const Size(320, 420);
      stows.editorDock.value = 'down';
      await tester.pumpAndSettle();
      final export = find.byTooltip(labels.export);
      await tester.ensureVisible(export);
      await tester.pumpAndSettle();
      await tester.tap(export);
      await tester.pumpAndSettle();
      expect(find.byType(ExportBar), findsOneWidget);
      expect(
        tester.getRect(find.byType(ExportBar)).overlaps(tester.getRect(dock)),
        isFalse,
      );
    },
  );
}
