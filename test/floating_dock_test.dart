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
import 'package:saber/components/toolbar/dock_icon.dart';
import 'package:saber/components/toolbar/dock_layout.dart';
import 'package:saber/components/toolbar/export_bar.dart';
import 'package:saber/components/toolbar/floating_dock.dart';
import 'package:saber/components/toolbar/fw_panel.dart';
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
  Future<void> drag(
    WidgetTester tester,
    PointerDeviceKind kind,
    Offset to,
  ) async {
    final from = tester.getCenter(grip);
    final g = await tester.startGesture(from, kind: kind);
    for (final step in [.005, .02, .06, .18, .36, .68, .9, 1.0]) {
      await g.moveTo(Offset.lerp(from, to, step)!);
      await tester.pump(const Duration(milliseconds: 8));
    }
    await g.up();
    await tester.pumpAndSettle();
  }

  test(
    'panel labels contrast with both surfaces, including custom accents',
    () {
      final original = stows.accentColor.value;
      addTearDown(() => stows.accentColor.value = original);
      for (final color in [
        null,
        Colors.white,
        Colors.black,
        Colors.teal,
        Colors.amber,
      ]) {
        stows.accentColor.value = color;
        expect(FwPanelTheme.accent, color ?? FloatingDock.purple);
        expect(
          1.05 / (FwPanelTheme.fill.computeLuminance() + .05),
          greaterThanOrEqualTo(4.5),
        );
        expect(
          (FwPanelTheme.label.computeLuminance() + .05) /
              (FloatingDock.surface.computeLuminance() + .05),
          greaterThanOrEqualTo(4.5),
        );
      }
      expect(FwPanelTheme.paper(Colors.white), FloatingDock.surface);
      expect(
        FwPanelTheme.paper(Colors.black).computeLuminance(),
        greaterThan(.8),
      );
    },
  );

  testWidgets('panel scroll stays inside the editor popup and leaves no ink', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('${t.editor.fwSelection.pen} (W)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(t.editor.fwSelection.allSettings));
    await tester.pumpAndSettle();
    tester.view.physicalSize = const Size(420, 460);
    await tester.pumpAndSettle();
    final editor = tester.state<EditorState>(find.byType(Editor));
    final page = editor.coreInfo.pages.first;
    final before = page.renderBox!.localToGlobal(Offset.zero);
    final surface = find.byType(FwPanel);
    final scroll = find
        .descendant(of: surface, matching: find.byType(Scrollable))
        .first;
    final position = tester.state<ScrollableState>(scroll).position;
    final slider = Theme.of(tester.element(find.byType(Slider).first))
        .sliderTheme;
    expect(slider.thumbColor, Colors.white);
    expect(slider.inactiveTrackColor, FloatingDock.line);
    final switches = Theme.of(tester.element(find.byType(Switch).first))
        .switchTheme;
    for (final states in [
      <WidgetState>{},
      {WidgetState.selected},
    ]) {
      expect(switches.thumbColor!.resolve(states), Colors.white);
    }
    await tester.drag(scroll, const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    expect(page.renderBox!.localToGlobal(Offset.zero), before);
    expect(page.strokes, isEmpty);
    expect(Pen.currentStroke, isNull);
    expect(editor.history.canUndo, isFalse);
  });

  testWidgets('immediate grip from every anchor to every other anchor', (
    tester,
  ) async {
    await open(tester, reduce: true);
    expect(tester.getSize(grip), const Size.square(48));
    final area = tester.getRect(find.byType(FloatingDock));
    final kinds = [
      PointerDeviceKind.touch,
      PointerDeviceKind.stylus,
      PointerDeviceKind.mouse,
    ];
    for (final start in DockPosition.values) {
      for (final end in DockPosition.values) {
        if (start == end) continue;
        stows.editorDock.value = start.name;
        await tester.pumpAndSettle();
        await drag(
          tester,
          kinds[(start.index + end.index) % 3],
          end.alignment.withinRect(area.deflate(12)),
        );
        expect(stows.dockPosition, end, reason: '$start to $end');
        expect(Pen.currentStroke, isNull);
      }
    }
    expect(
      tester
          .state<EditorState>(find.byType(Editor))
          .coreInfo
          .pages
          .first
          .strokes,
      isEmpty,
    );
  });

  testWidgets('tap, cancel, resting hand and active ink', (tester) async {
    await open(tester);
    final from = tester.getCenter(grip);
    const to = Offset(30, 100);
    final g = await tester.startGesture(from);
    await g.moveBy(const Offset(7, 0));
    await tester.pump();
    expect(effects, findsNothing);
    await g.moveBy(const Offset(1, 0));
    await tester.pump();
    expect(effects, findsOneWidget);
    await g.cancel();
    await tester.pumpAndSettle();
    final stylus = await tester.startGesture(
      const Offset(400, 400),
      kind: .stylus,
    );
    await stylus.moveBy(const Offset(55, 20));
    await tester.pump();
    expect(Pen.currentStroke, isNotNull);
    await drag(tester, .touch, to);
    await stylus.up();
    expect(stows.dockPosition, DockPosition.down);
    final palm = await tester.startGesture(const Offset(480, 440));
    await drag(tester, .stylus, to);
    await palm.cancel();
    expect(stows.dockPosition, DockPosition.topLeft);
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

  testWidgets('lasso settings point to the actual tool at every anchor', (
    tester,
  ) async {
    await open(tester);
    final old = stows.accentColor.value;
    final previousTool = stows.lastTool.value;
    addTearDown(() => stows.lastTool.value = previousTool);
    stows.accentColor.value = const Color(0xff100522);
    addTearDown(() => stows.accentColor.value = old);
    final button = find.byTooltip('${t.editor.fwSelection.lasso} (W, W)');
    final settings = find.byKey(const ValueKey('lasso-settings'));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(settings, findsNothing);
    for (final anchor in DockPosition.values) {
      stows.editorDock.value = anchor.name;
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(t.editor.fwSelection.allSettings));
      await tester.pumpAndSettle();
      final rect = tester.getRect(settings), target = tester.getCenter(button);
      expect(rect.overlaps(tester.getRect(dock)), isFalse);
      final types = [
        DockIcon.pen,
        DockIcon.pencil,
        DockIcon.marker,
        DockIcon.shape,
        DockIcon.photo,
      ];
      final y = tester.getCenter(find.byKey(ValueKey(types.first))).dy;
      for (final type in types) {
        final option = find.byKey(ValueKey(type));
        final area = tester.getRect(option);
        expect(area.shortestSide, greaterThanOrEqualTo(44));
        expect(area.center.dy, y);
        expect(area.intersect(rect), area);
      }
      if (anchor == DockPosition.down) {
        for (final type in types) {
          await tester.tap(find.byKey(ValueKey(type)));
          await tester.pumpAndSettle();
        }
        expect(stows.lassoTypes.value, 16);
        stows.lassoTypes.value = 31;
        await tester.pumpAndSettle();
      }
      expect(
        tester.getRect(find.byType(FloatingDock)).contains(rect.center),
        isTrue,
      );
      if (anchor.vertical || anchor.corner) {
        expect(target.dy, inInclusiveRange(rect.top, rect.bottom));
      } else {
        expect(target.dx, inInclusiveRange(rect.left, rect.right));
      }
      expect(
        tester
            .widget<Text>(find.text(t.editor.toolbar.lassoTouch))
            .style!
            .color,
        Colors.white,
      );
      await tester.tapAt(
        rect.center.dx < 640 ? const Offset(960, 400) : const Offset(320, 400),
      );
      await tester.pumpAndSettle();
      expect(settings, findsNothing);
    }
  });
  testWidgets(
    'quick tools follow the dock, change a slot and never ink the page',
    (tester) async {
      await open(tester);
      final editor = tester.state<EditorState>(find.byType(Editor));
      final pen = Pen.currentPen;
      final page = editor.coreInfo.pages.first;
      final tool = find.byTooltip('${t.editor.fwSelection.pen} (W)');
      final quick = find.byKey(const ValueKey('fw-quick'));
      final slot = stows.quickWidths[pen.toolId]!.first;
      final original = slot.value,
          size = pen.options.size,
          pattern = pen.pattern;
      addTearDown(() {
        slot.value = original;
        pen.options.size = size;
        pen.pattern = pattern;
      });
      Future<void> press(Finder target) async {
        await tester.tap(target, kind: .stylus);
        await tester.pumpAndSettle();
      }

      await press(tool);
      for (final view in [const Size(360, 480), const Size(1280, 800)]) {
        tester.view.physicalSize = view;
        for (final pos in DockPosition.values.take(4)) {
          stows.editorDock.value = pos.name;
          await tester.pumpAndSettle();
          final r = tester.getRect(quick), main = tester.getRect(dock);
          expect(r.intersect(Offset.zero & view), r);
          expect(r.overlaps(main), isFalse);
          expect(
            (main.center.dx - r.center.dx) * pos.alignment.x +
                (main.center.dy - r.center.dy) * pos.alignment.y,
            greaterThan(0),
          );
        }
      }
      await press(find.byTooltip(t.editor.fwSelection.lineStyle));
      expect(find.text(t.editor.fwSelection.mixed), findsOneWidget);
      await press(find.text(t.editor.fwSelection.mixed));
      expect(pen.pattern.name, 'mixed');
      final width = find.byKey(const ValueKey('quick-width-0'));
      await press(width);
      expect(pen.options.size, original);
      await tester.longPress(width);
      await tester.pumpAndSettle();
      await press(find.byType(Slider));
      expect(slot.value, isNot(original));
      expect(pen.options.size, slot.value);
      await press(
        find.byTooltip(
          MaterialLocalizations.of(tester.element(find.byType(Editor)))
              .closeButtonLabel,
        ),
      );
      await press(tool);
      expect(quick, findsNothing);
      await press(tool);
      expect(quick, findsOneWidget);
      await press(find.byKey(const ValueKey('quick-width-1')));
      await press(width);
      expect(pen.options.size, slot.value);
      expect(page.strokes, isEmpty);
      stows.editorDock.value = 'down';
      await tester.pumpAndSettle();
      final end = tester.getCenter(find.byKey(const ValueKey('quick-width-1')));
      final start = end - const Offset(0, 130);
      final stylus = await tester.startGesture(start, kind: .stylus);
      for (var i = 1; i <= 13; i++) {
        await stylus.moveTo(Offset.lerp(start, end, i / 13)!);
        await tester.pump(const Duration(milliseconds: 8));
      }
      await stylus.up();
      await tester.pumpAndSettle();
      expect(page.strokes, hasLength(1));
      expect(page.strokes.single.pattern, pen.pattern);
      expect(
        (page.renderBox!.localToGlobal(page.strokes.single.lastPosition) - end)
            .distance,
        lessThan(2),
      );
      expect(pen.options.size, slot.value);
    },
  );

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

      await tester.tap(find.byTooltip('${t.editor.fwSelection.pen} (W)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(t.editor.fwSelection.allSettings));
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
