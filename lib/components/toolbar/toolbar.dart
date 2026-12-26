import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:keybinder/keybinder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/components/toolbar/color_bar.dart';
import 'package:saber/components/toolbar/dock_icon.dart';
import 'package:saber/components/toolbar/export_bar.dart';
import 'package:saber/components/toolbar/floating_dock.dart';
import 'package:saber/components/toolbar/fw_panel.dart';
import 'package:saber/components/toolbar/lasso_options.dart';
import 'package:saber/components/toolbar/line_choices.dart';
import 'package:saber/components/toolbar/pen_modal.dart';
import 'package:saber/components/toolbar/quick_tools.dart';
import 'package:saber/components/toolbar/toolbar_button.dart';
import 'package:saber/data/editor/page.dart';
import 'package:saber/data/extensions/color_extensions.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/_tool.dart';
import 'package:saber/data/tools/eraser.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/laser_pointer.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';

class Toolbar extends StatefulWidget {
  const new({
    super.key,
    required this.canvas,
    required this.hidden,
    required this.readOnly,
    required this.setTool,
    required this.getTool,
    required this.canvasPopupOpen,
    required this.setColor,
    required this.quillFocus,
    required this.textEditing,
    required this.toggleTextEditing,
    required this.undo,
    required this.isUndoPossible,
    required this.redo,
    required this.isRedoPossible,
    required this.toggleFingerDrawing,
    required this.pickPhoto,
    required this.paste,
    required this.exportAsSba,
    required this.exportAsPdf,
    required this.exportAsPng,
  });

  final Widget canvas;
  final bool hidden;
  final bool readOnly;

  final ValueChanged<Tool> setTool;
  // Several key events may arrive before the editor rebuilds.
  final Tool Function() getTool;
  Tool get currentTool => getTool();
  final bool Function() canvasPopupOpen;
  final ValueChanged<Color> setColor;

  final ValueNotifier<QuillStruct?> quillFocus;
  final bool textEditing;
  final VoidCallback toggleTextEditing;

  final VoidCallback undo;
  final bool isUndoPossible;
  final VoidCallback redo;
  final bool isRedoPossible;

  final VoidCallback toggleFingerDrawing;

  final VoidCallback pickPhoto;

  final VoidCallback paste;

  final Future Function(BuildContext)? exportAsSba;
  final Future Function(BuildContext)? exportAsPdf;
  final Future Function(BuildContext)? exportAsPng;

  @override
  State<Toolbar> createState() => _ToolbarState();
}

class _ToolbarState extends State<Toolbar> {
  final _lassoKey = GlobalKey();
  final _penKeys = {
    for (final option in ToolOptions.values) option: GlobalKey(),
  };
  final _colorKey = GlobalKey(),
      _textKey = GlobalKey(),
      _exportKey = GlobalKey();

  var showExportOptions = false, showColorOptions = false;
  _Popup popup = .hidden;
  var _slot = 0;
  void _closeOptions() => setState(() => popup = .quick);
  void _choose(Tool tool, {bool shortcut = false}) {
    Tooltip.dismissAllToolTips();
    final same =
        widget.currentTool == tool ||
        tool is Eraser && widget.currentTool is Eraser;
    setState(() {
      showColorOptions = showExportOptions = false;
      popup = !shortcut && same && popup != .hidden ? .hidden : .quick;
    });
    if (!same) widget.setTool(tool);
  }

  Widget? _tools(Axis axis, Color Function(Color) swatch) {
    final tool = widget.currentTool;
    if (popup == .hidden ||
        widget.readOnly ||
        tool is Select && tool.doneSelecting)
      return null;
    if (tool is! Select && tool is! Eraser && tool is! Pen) return null;
    if (tool is Select && popup == .settings) {
      return DockPanel(
        key: const ValueKey('lasso'),
        anchor: _lassoKey,
        width: 320,
        child: TapRegion(
          groupId: _lassoKey,
          onTapOutside: (_) => _closeOptions(),
          child: LassoOptions(close: _closeOptions),
        ),
      );
    }
    if (tool is Pen && popup != .quick) {
      final type = switch (tool) {
        Highlighter() => ToolOptions.highlighter,
        Pencil() => ToolOptions.pencil,
        _ => ToolOptions.pen,
      };
      final slot = stows.quickWidths[tool.toolId]![_slot];
      return DockPanel(
        key: ValueKey((type, popup)),
        anchor: _penKeys[type]!,
        child: switch (popup) {
          .patterns => FwPanel(
            title: t.editor.fwSelection.lineStyle,
            close: _closeOptions,
            child: LineChoices(
              selected: tool.pattern,
              onSelect: (style) {
                tool.pattern = style;
                _closeOptions();
              },
            ),
          ),
          .width => FwPanel(
            title: '${t.editor.penOptions.size} · ${slot.value.round()}',
            close: _closeOptions,
            child: Slider(
              min: tool.sizeMin,
              max: tool.sizeMax,
              divisions: tool.sizeStepsBetweenMinAndMax,
              value: slot.value,
              onChanged: (v) {
                slot.value = tool.options.size = v.roundToDouble();
                widget.setTool(tool);
              },
            ),
          ),
          _ => PenModal(
            getTool: () => switch (type) {
              .highlighter => Highlighter.currentHighlighter,
              .pencil => Pencil.currentPencil,
              .pen => Pen.currentPen,
            },
            setTool: widget.setTool,
            close: _closeOptions,
          ),
        },
      );
    }
    return QuickTools(
      key: ValueKey(tool.toolId),
      tool: tool,
      axis: axis,
      swatch: swatch,
      setColor: widget.setColor,
      selectWidth: (i) {
        final pen = tool as Pen;
        pen.options.size = stows.quickWidths[pen.toolId]![i].value;
        widget.setTool(tool);
      },
      editWidth: (i) => setState(() {
        _slot = i;
        popup = .width;
      }),
      patterns: () => setState(() => popup = .patterns),
      settings: () => setState(() => popup = .settings),
    );
  }

  Timer? _secondW;
  final _contacts = <int>{};

  void _pointer(PointerEvent event) {
    if (event is PointerDownEvent) {
      _secondW?.cancel();
      _contacts.add(event.pointer);
    } else if (event is PointerUpEvent || event is PointerCancelEvent) {
      _contacts.remove(event.pointer);
    }
  }

  bool get _activeEditor =>
      ModalRoute.isCurrentOf(context) == true &&
      TickerMode.valuesOf(context).enabled;

  bool get _blocked {
    final keyboard = HardwareKeyboard.instance;
    return widget.readOnly ||
        !_activeEditor ||
        _contacts.isNotEmpty ||
        Pen.currentStroke != null ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed ||
        keyboard.isLogicalKeyPressed(LogicalKeyboardKey.altGraph) ||
        keyboard.isLogicalKeyPressed(LogicalKeyboardKey.superKey) ||
        showColorOptions ||
        showExportOptions ||
        (popup != .hidden && popup != .quick) ||
        widget.canvasPopupOpen() ||
        widget.quillFocus.value?.focusNode.hasFocus == true ||
        primaryFocus?.context?.findAncestorStateOfType<EditableTextState>() !=
            null;
  }

  KeyEventResult _shortcut(KeyEvent event) {
    if (event is! KeyDownEvent || event.synthesized) return .ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.shiftLeft ||
        key == LogicalKeyboardKey.shiftRight ||
        key == LogicalKeyboardKey.capsLock)
      return .ignored;

    final again = _secondW?.isActive == true;
    _secondW?.cancel();
    if ((key != LogicalKeyboardKey.keyW && key != LogicalKeyboardKey.keyE) ||
        _blocked)
      return .ignored;
    if (key == LogicalKeyboardKey.keyE) {
      _choose(Eraser(), shortcut: true);
    } else if (again) {
      _choose(Select.currentSelect, shortcut: true);
    } else {
      _choose(Pen.currentPen, shortcut: true);
      // Only the second press expires. Selecting the pen never waits.
      _secondW = Timer(
        const Duration(milliseconds: 400),
        () => _secondW = null,
      );
    }
    return .handled;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_activeEditor) _secondW?.cancel();
  }

  @override
  void initState() {
    _assignKeybindings();
    FocusManager.instance.addEarlyKeyEventHandler(_shortcut);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_pointer);

    DynamicMaterialApp.addFullscreenListener(_setState);

    super.initState();
  }

  void _setState() => setState(() {});

  Keybinding? _ctrlF;
  Keybinding? _ctrlE;
  Keybinding? _ctrlC;
  Keybinding? _ctrlShiftS;
  Keybinding? _f11;
  Keybinding? _ctrlV;
  void _assignKeybindings() {
    _ctrlF = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyF),
    ], inclusive: true);
    _ctrlE = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyE),
    ], inclusive: true);
    _ctrlC = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyC),
    ], inclusive: true);
    _ctrlShiftS = Keybinding([
      KeyCode.ctrl,
      KeyCode.shift,
      KeyCode.from(LogicalKeyboardKey.keyS),
    ], inclusive: true);
    _f11 = Keybinding([KeyCode.from(LogicalKeyboardKey.f11)], inclusive: true);
    _ctrlV = Keybinding([
      KeyCode.ctrl,
      KeyCode.from(LogicalKeyboardKey.keyV),
    ], inclusive: true);

    Keybinder.bind(_ctrlF!, widget.toggleFingerDrawing);
    Keybinder.bind(_ctrlE!, toggleEraser);
    Keybinder.bind(_ctrlC!, toggleColorOptions);
    Keybinder.bind(_ctrlShiftS!, toggleExportBar);
    Keybinder.bind(_f11!, toggleFullscreen);
    Keybinder.bind(_ctrlV!, widget.paste);
  }

  void _removeKeybindings() {
    if (_ctrlF != null) Keybinder.remove(_ctrlF!);
    if (_ctrlE != null) Keybinder.remove(_ctrlE!, toggleEraser);
    if (_ctrlC != null) Keybinder.remove(_ctrlC!);
    if (_ctrlShiftS != null) Keybinder.remove(_ctrlShiftS!);
    if (_f11 != null) Keybinder.remove(_f11!);
    if (_ctrlV != null) Keybinder.remove(_ctrlV!);
  }

  void toggleEraser() {
    // Keybinder dispatches Ctrl+E to every mounted editor.
    if (!_activeEditor) return;
    popup = .hidden;
    widget.setTool(Eraser()); // this toggles eraser
  }

  void toggleColorOptions() {
    setState(() {
      showColorOptions = !showColorOptions;
      showExportOptions = false;
    });
  }

  void toggleExportBar() {
    setState(() {
      showExportOptions = !showExportOptions;
      showColorOptions = false;
    });
  }

  void toggleFullscreen() async {
    DynamicMaterialApp.setFullscreen(
      !DynamicMaterialApp.isFullscreen,
      updateSystem: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.brightnessOf(context);
    final invert = stows.editorAutoInvert.value && brightness == .dark;

    final currentColor = switch (widget.currentTool) {
      final Pen pen => pen.color,
      final Select select => select.getDominantStrokeColor(),
      _ => null,
    };

    final labels = t.editor.toolbar;
    final tools = t.editor.fwSelection;
    final desktop = switch (Theme.of(context).platform) {
      .macOS || .linux || .windows => true,
      _ => false,
    };
    final editable = !widget.readOnly;
    Color swatch(Color ink) => ink.withInversion(invert).withAlpha(255);

    Widget penButton(
      Pen pen,
      String label,
      DockIcon icon,
      ToolOptions options,
    ) => ToolbarIconButton(
      key: _penKeys[options],
      tooltip: label,
      selected: widget.currentTool == pen,
      enabled: editable,
      onPressed: () => _choose(pen),
      child: DockGlyph(icon, ink: swatch(pen.color)),
    );

    return FloatingDock(
      canvas: widget.canvas,
      hidden: widget.hidden,
      buttons: [
        ToolbarIconButton(
          tooltip: labels.undo,
          enabled: editable && widget.isUndoPossible,
          onPressed: widget.undo,
          child: const DockGlyph(.undo),
        ),
        ToolbarIconButton(
          tooltip: labels.redo,
          enabled: editable && widget.isRedoPossible,
          onPressed: widget.redo,
          child: const DockGlyph(.redo),
        ),
        TapRegion(
          groupId: _lassoKey,
          child: ToolbarIconButton(
            key: _lassoKey,
            tooltip: desktop ? '${tools.lasso} (W, W)' : labels.select,
            selected: widget.currentTool is Select,
            enabled: editable,
            onPressed: () => _choose(Select.currentSelect),
            child: const DockGlyph(.lasso),
          ),
        ),
        penButton(
          Pen.currentPen,
          desktop ? '${tools.pen} (W)' : Pen.currentPen.name,
          .pen,
          .pen,
        ),
        penButton(Pencil.currentPencil, t.editor.pens.pencil, .pencil, .pencil),
        penButton(
          Highlighter.currentHighlighter,
          t.editor.pens.highlighter,
          .marker,
          .highlighter,
        ),
        ToolbarIconButton(
          key: _colorKey,
          tooltip: labels.toggleColors,
          selected: showColorOptions,
          enabled: editable,
          onPressed: toggleColorOptions,
          child: DockGlyph(
            .colors,
            ink: currentColor == null ? null : swatch(currentColor),
          ),
        ),
        ToolbarIconButton(
          tooltip: t.editor.pens.laserPointer,
          selected: widget.currentTool == LaserPointer.currentLaserPointer,
          onPressed: () {
            popup = .hidden;
            widget.setTool(LaserPointer.currentLaserPointer);
          },
          child: const DockGlyph(.laser),
        ),
        ToolbarIconButton(
          tooltip: desktop ? '${tools.eraser} (E)' : labels.toggleEraser,
          selected: widget.currentTool is Eraser,
          enabled: editable,
          onPressed: () => _choose(Eraser()),
          child: const DockGlyph(.eraser),
        ),
        ToolbarIconButton(
          tooltip: labels.photo,
          enabled: editable,
          onPressed: widget.pickPhoto,
          child: const DockGlyph(.photo),
        ),
        ToolbarIconButton(
          key: _textKey,
          tooltip: labels.text,
          selected: widget.textEditing,
          enabled: editable,
          onPressed: widget.toggleTextEditing,
          child: const DockGlyph(.text),
        ),
        if (!stows.hideFingerDrawingToggle.value)
          ValueListenableBuilder(
            valueListenable: stows.editorFingerDrawing,
            builder: (context, value, child) => ToolbarIconButton(
              tooltip: labels.toggleFingerDrawing,
              selected: value,
              enabled: editable,
              onPressed: widget.toggleFingerDrawing,
              child: const DockGlyph(.finger),
            ),
          ),
        ToolbarIconButton(
          tooltip: labels.fullscreen,
          selected: DynamicMaterialApp.isFullscreen,
          onPressed: toggleFullscreen,
          child: DockGlyph(
            DynamicMaterialApp.isFullscreen ? .exit : .fullscreen,
          ),
        ),
        ToolbarIconButton(
          key: _exportKey,
          tooltip: labels.export,
          selected: showExportOptions,
          onPressed: toggleExportBar,
          child: const DockGlyph(.export),
        ),
      ],
      panel: (axis) {
        if (showExportOptions) {
          return DockPanel(
            key: const ValueKey('export'),
            anchor: _exportKey,
            child: FwPanel(
              title: labels.export,
              close: toggleExportBar,
              child: ExportBar(
                axis: .horizontal,
                toggleExportBar: toggleExportBar,
                exportAsSba: widget.exportAsSba,
                exportAsPdf: widget.exportAsPdf,
                exportAsPng: widget.exportAsPng,
              ),
            ),
          );
        }
        if (showColorOptions) {
          return DockPanel(
            key: const ValueKey('colors'),
            anchor: _colorKey,
            child: ColorBar(
              close: toggleColorOptions,
              setColor: widget.setColor,
              currentColor: currentColor,
              invert: invert,
            ),
          );
        }
        if (widget.textEditing) {
          return DockPanel(
            key: const ValueKey('text'),
            anchor: _textKey,
            width: 390,
            child: ValueListenableBuilder(
              valueListenable: widget.quillFocus,
              builder: (context, quill, _) => quill == null
                  ? const SizedBox.shrink()
                  : FwPanel(
                      title: labels.text,
                      close: widget.toggleTextEditing,
                      preview: ListenableBuilder(
                        listenable: quill.controller,
                        builder: (context, _) {
                          final style = quill.controller
                              .getSelectionStyle()
                              .attributes;
                          return Center(
                            child: Text(
                              'Aa',
                              style: TextStyle(
                                fontSize: 26,
                                fontWeight: style.containsKey('bold')
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                fontStyle: style.containsKey('italic')
                                    ? FontStyle.italic
                                    : FontStyle.normal,
                                decoration: style.containsKey('underline')
                                    ? TextDecoration.underline
                                    : TextDecoration.none,
                              ),
                            ),
                          );
                        },
                      ),
                      child: QuillSimpleToolbar(
                        controller: quill.controller,
                        config: const QuillSimpleToolbarConfig(
                          multiRowsDisplay: true,
                          toolbarSize: 36,
                          headerStyleType: .buttons,
                          showUndo: false,
                          showRedo: false,
                          showFontSize: false,
                          showFontFamily: false,
                          showClearFormat: false,
                        ),
                      ),
                    ),
            ),
          );
        }
        return _tools(axis, swatch);
      },
    );
  }

  @override
  void dispose() {
    DynamicMaterialApp.removeFullscreenListener(_setState);
    if (DynamicMaterialApp.isFullscreen) {
      DynamicMaterialApp.setFullscreen(false, updateSystem: true);
    }

    _secondW?.cancel();
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_pointer);
    FocusManager.instance.removeEarlyKeyEventHandler(_shortcut);
    _removeKeybindings();
    super.dispose();
  }
}

enum ToolOptions { pen, highlighter, pencil }

enum _Popup { hidden, quick, settings, patterns, width }
