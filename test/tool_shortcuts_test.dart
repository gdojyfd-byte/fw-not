import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart'
    show FlutterQuillLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:keybinder/keybinder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/quick_tools.dart';
import 'package:saber/components/toolbar/toolbar_button.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

import 'planet_lasso_test.dart' show mark;
import 'utils/test_mock_channel_handlers.dart';

void main() {
  const e = LogicalKeyboardKey.keyE, w = LogicalKeyboardKey.keyW;
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    setupMockPathProvider();
    setupMockPrinting();
    setupMockWindowManager();
    FlavorConfig.setup();
    await FileManager.init();
    stows.editorPromptRename.value = false;
    await LocaleSettings.setLocaleRaw('tr');
  });
  // Flutter clears HardwareKeyboard handlers between tests. Reset the
  // package's static registration as well, so Ctrl+E uses the real listener.
  tearDown(Keybinder.dispose);

  Future<EditorState> open(WidgetTester tester) async {
    stows.lastTool.value = .ballpointPen;
    stows.editorDock.value = 'down';
    Select.currentSelect.unselect();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1250, 850);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      TranslationProvider(
        child: MaterialApp(
          localizationsDelegates: const [FlutterQuillLocalizations.delegate],
          theme: ThemeData(platform: .windows),
          home: Editor(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final editor = tester.state<EditorState>(find.byType(Editor));
    addTearDown(editor.cancelAutosaveAndMarkSaved);
    return editor;
  }

  testWidgets(
    'E stays on eraser, W is immediate, WW consumes the pair and the third starts a new one',
    (tester) async {
      final editor = await open(tester);
      final pen = Pen.currentPen;
      expect(pen.toolId.name, 'ballpointPen');
      void selected(String label) {
        final button = find.byWidgetPredicate(
          (b) => b is ToolbarIconButton && b.tooltip == label,
        );
        expect(tester.widget<ToolbarIconButton>(button).selected, isTrue);
        expect(
          tester.widget<QuickTools>(find.byType(QuickTools).last).tool,
          same(editor.currentTool),
        );
      }

      await tester.sendKeyEvent(e);
      final eraser = editor.currentTool;
      expect(eraser, isA<Eraser>());
      await tester.sendKeyEvent(e);
      expect(editor.currentTool, same(eraser));
      await tester.pump();
      selected('Silgi (E)');
      await tester.sendKeyDownEvent(w);
      expect(editor.currentTool, same(pen));
      await tester.sendKeyUpEvent(w);
      await tester.pump();
      selected('Kalem (W)');
      await tester.pump(const Duration(milliseconds: 399));
      await tester.sendKeyEvent(w);
      expect(editor.currentTool, same(Select.currentSelect));
      await tester.pump();
      selected('Kement (W, W)');
      await tester.sendKeyEvent(w);
      expect(editor.currentTool, same(pen));
      await tester.sendKeyEvent(w);
      expect(editor.currentTool, same(Select.currentSelect));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('W timeout, held key and unrelated input break the pair', (
    tester,
  ) async {
    final editor = await open(tester);
    final pen = Pen.currentPen;
    await tester.tap(find.byTooltip(t.editor.pens.highlighter));
    await tester.pumpAndSettle();
    expect(editor.currentTool, isA<Highlighter>());
    await tester.sendKeyEvent(w);
    expect(editor.currentTool, same(pen));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.sendKeyDownEvent(w);
    expect(editor.currentTool, same(pen));
    await tester.pump(const Duration(milliseconds: 70));
    await tester.sendKeyRepeatEvent(w);
    await tester.sendKeyRepeatEvent(w);
    await tester.sendKeyUpEvent(w);
    expect(editor.currentTool, same(pen));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyEvent(w);
    expect(editor.currentTool, same(pen));
    await tester.tapAt(const Offset(5, 5));
    await tester.sendKeyEvent(w);
    expect(editor.currentTool, same(pen));
    await tester.sendKeyEvent(e);
    await tester.sendKeyEvent(w);
    expect(editor.currentTool, same(pen));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'Ctrl E still toggles just once, modifiers and case are respected',
    (tester) async {
      final editor = await open(tester);
      final pen = Pen.currentPen;
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(e);
      expect(editor.currentTool, isA<Eraser>());
      await tester.sendKeyEvent(e);
      expect(editor.currentTool, same(pen));
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      for (final modifier in [
        LogicalKeyboardKey.altLeft,
        LogicalKeyboardKey.altRight,
        LogicalKeyboardKey.metaLeft,
        LogicalKeyboardKey.metaRight,
        LogicalKeyboardKey.controlRight,
      ]) {
        await tester.sendKeyDownEvent(modifier);
        if (modifier != LogicalKeyboardKey.controlRight)
          await tester.sendKeyEvent(e);
        await tester.sendKeyEvent(w);
        await tester.sendKeyEvent(w);
        await tester.sendKeyUpEvent(modifier);
        expect(editor.currentTool, same(pen));
      }
      // The Android key map used by WidgetTester has no distinct AltGr.
      final keyboard = HardwareKeyboard.instance;
      void send(
        LogicalKeyboardKey key,
        PhysicalKeyboardKey physical,
        bool down,
      ) {
        final event = down ? KeyDownEvent.new : KeyUpEvent.new;
        keyboard.handleKeyEvent(
          event(
            logicalKey: key,
            physicalKey: physical,
            timeStamp: Duration.zero,
          ),
        );
      }

      send(.altGraph, .altRight, true);
      for (final key in [e, w, w]) {
        final physical = key == e
            ? PhysicalKeyboardKey.keyE
            : PhysicalKeyboardKey.keyW;
        send(key, physical, true);
        send(key, physical, false);
        expect(editor.currentTool, same(pen));
      }
      send(.altGraph, .altRight, false);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(e, character: 'E');
      expect(editor.currentTool, isA<Eraser>());
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.capsLock);
      await tester.sendKeyEvent(w, character: 'W');
      expect(editor.currentTool, same(pen));
      await tester.sendKeyEvent(LogicalKeyboardKey.capsLock);
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'stylus down and active ink suppress shortcuts and interrupt WW',
    (tester) async {
      final editor = await open(tester);
      final page = editor.coreInfo.pages.first;
      final pen = Pen.currentPen;
      await tester.sendKeyEvent(w);
      final g = await tester.startGesture(
        const Offset(550, 410),
        kind: .stylus,
      );
      await tester.sendKeyEvent(e);
      expect(editor.currentTool, same(pen));
      await g.moveBy(const Offset(60, 10));
      await tester.pump();
      final ink = Pen.currentStroke!;
      await tester.sendKeyEvent(e);
      await tester.sendKeyEvent(w);
      await tester.sendKeyEvent(w);
      expect(editor.currentTool, same(pen));
      expect(Pen.currentStroke, same(ink));
      await g.moveBy(const Offset(60, 20));
      await g.up();
      await tester.pump();
      expect(page.strokes, [ink]);
      expect(
        (page.renderBox!.localToGlobal(ink.lastPosition) -
                const Offset(670, 440))
            .distance,
        lessThan(2),
      );
      await tester.sendKeyEvent(w);
      expect(editor.currentTool, same(pen));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'title and page text receive ve, E, ww then unfocused text tool accepts W',
    (tester) async {
      final editor = await open(tester);
      Future<void> type(Tool tool, String value) async {
        // Flutter's test keyboard sends physical keys and IME text separately.
        for (final ch in value.split('')) {
          final key = switch (ch) {
            'v' => LogicalKeyboardKey.keyV,
            'w' => w,
            _ => e,
          };
          await tester.sendKeyEvent(key, character: ch);
          expect(editor.currentTool, same(tool));
        }
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: tool == Tool.textEditing ? '$value\n' : value,
            selection: TextSelection.collapsed(offset: value.length),
          ),
        );
        await tester.pump();
        expect(editor.currentTool, same(tool));
      }

      final original = editor.filenameTextEditingController.text;
      await tester.tap(find.byType(TextFormField));
      await tester.pumpAndSettle();
      for (final value in ['ve', 'E', 'ww']) {
        await type(Pen.currentPen, value);
        expect(editor.filenameTextEditingController.text, value);
      }
      editor.filenameTextEditingController.text = original;
      primaryFocus!.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(t.editor.toolbar.text));
      await tester.pumpAndSettle();
      final page = editor.coreInfo.pages.first;
      expect(page.quill.focusNode.hasFocus, isTrue);
      for (final value in ['ve', 'E', 'ww']) {
        await type(Tool.textEditing, value);
        expect(page.quill.controller.document.toPlainText().trim(), value);
      }
      page.quill.focusNode.unfocus();
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(w);
      expect(editor.currentTool, same(Pen.currentPen));
      await tester.sendKeyEvent(w);
      expect(editor.currentTool, same(Select.currentSelect));
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'read-only, tool panels, dialogs and another note suppress shortcuts',
    (tester) async {
      final editor = await open(tester);
      final pen = Pen.currentPen;
      Future<void> blocked() async {
        await tester.sendKeyEvent(e);
        expect(editor.currentTool, same(pen));
        await tester.sendKeyEvent(w);
        await tester.sendKeyEvent(w);
        expect(editor.currentTool, same(pen));
      }

      editor.coreInfo.readOnlyReason = .corrupted;
      tester.element(find.byType(Editor)).markNeedsBuild();
      await tester.pumpAndSettle();
      await blocked();
      editor.coreInfo.readOnlyReason = null;
      tester.element(find.byType(Editor)).markNeedsBuild();
      await tester.pumpAndSettle();
      for (final label in [
        t.editor.toolbar.toggleColors,
        t.editor.toolbar.export,
      ]) {
        await tester.tap(find.byTooltip(label));
        await tester.pumpAndSettle();
        await blocked();
        await tester.tap(find.byTooltip(label));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('Kalem (W)'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(t.editor.fwSelection.allSettings));
      await tester.pumpAndSettle();
      await blocked();
      await tester.tap(find.byTooltip('Kalem (W)'));
      await tester.pumpAndSettle();
      final nav = Navigator.of(editor.context);
      final dialog = showDialog<void>(
        context: editor.context,
        builder: (_) => const AlertDialog(content: TextField()),
      );
      await tester.pumpAndSettle();
      await blocked();
      await tester.tap(find.byType(TextField).last);
      await tester.pumpAndSettle();
      await blocked();
      tester.testTextInput.enterText('ve E ww');
      await tester.pump();
      expect(find.text('ve E ww'), findsOneWidget);
      nav.pop();
      await dialog;
      await tester.pumpAndSettle();

      nav.push(
        MaterialPageRoute<void>(builder: (_) => Editor(customTitle: '2')),
      );
      await tester.pumpAndSettle();
      final next = tester.state<EditorState>(find.byType(Editor));
      expect(next, isNot(same(editor)));
      Future<void> ctrlE() async {
        await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
        await tester.sendKeyEvent(e);
        await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      }

      await ctrlE();
      expect(next.currentTool, isA<Eraser>());
      expect(editor.currentTool, same(pen));
      await ctrlE();
      expect(next.currentTool, same(pen));
      await tester.sendKeyEvent(e);
      expect(next.currentTool, isA<Eraser>());
      expect(editor.currentTool, same(pen));
      await tester.sendKeyEvent(w);
      expect(next.currentTool, same(pen));
      nav.pop();
      await tester.pumpAndSettle();
      expect(next.mounted, isFalse);
      await ctrlE();
      expect(editor.currentTool, isA<Eraser>());
      await ctrlE();
      expect(editor.currentTool, same(pen));
      await tester.sendKeyEvent(w);
      expect(editor.currentTool, same(pen));
      await tester.sendKeyEvent(w);
      expect(editor.currentTool, same(Select.currentSelect));
      await tester.pumpAndSettle();
    },
  );

  testWidgets('selection popup blocks E, switching after close preserves ink', (
    tester,
  ) async {
    final editor = await open(tester);
    final page = editor.coreInfo.pages.first;
    final p = page.renderBox!.globalToLocal(
      tester.getCenter(find.byType(Editor)),
    );
    final ink = mark(page, [p, p + const Offset(110, 44)]);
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
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(t.editor.fwSelection.more));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(e);
    expect(editor.currentTool, same(select));
    await tester.tapAt(const Offset(170, 180));
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(e);
    expect(editor.currentTool, isA<Eraser>());
    await tester.pumpAndSettle();
    expect(page.strokes, [ink]);
    expect(editor.history.canUndo, isFalse);
  });
}
