import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart';
import 'package:keybinder/keybinder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/theming/dynamic_material_app.dart';
import 'package:saber/components/toolbar/color_bar.dart';
import 'package:saber/components/toolbar/dock_icon.dart';
import 'package:saber/components/toolbar/export_bar.dart';
import 'package:saber/components/toolbar/floating_dock.dart';
import 'package:saber/components/toolbar/lasso_options.dart';
import 'package:saber/components/toolbar/pen_modal.dart';
import 'package:saber/components/toolbar/selection_bar.dart';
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
    required this.currentTool,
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
    this.editPoints,
    required this.action,
    required this.ratio,
    required this.duplicateSelection,
    required this.deleteSelection,
    required this.exportAsSba,
    required this.exportAsPdf,
    required this.exportAsPng,
  });

  final Widget canvas;
  final bool hidden;
  final bool readOnly;

  final ValueChanged<Tool> setTool;
  final Tool currentTool;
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

  final VoidCallback? editPoints;
  final void Function(SelectionAction, num?) action;
  final bool ratio;
  final VoidCallback duplicateSelection;
  final VoidCallback deleteSelection;

  final Future Function(BuildContext)? exportAsSba;
  final Future Function(BuildContext)? exportAsPdf;
  final Future Function(BuildContext)? exportAsPng;

  @override
  State<Toolbar> createState() => _ToolbarState();
}

class _ToolbarState extends State<Toolbar> {
  final _lassoKey = GlobalKey();
  var _options = false;
  void _closeOptions() {
    if (_options) setState(() => _options = false);
  }

  var showExportOptions = false;
  var showColorOptions = false;
  final toolOptionsType = ValueNotifier(ToolOptions.hide);

  @override
  void initState() {
    _assignKeybindings();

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
    if (_ctrlE != null) Keybinder.remove(_ctrlE!);
    if (_ctrlC != null) Keybinder.remove(_ctrlC!);
    if (_ctrlShiftS != null) Keybinder.remove(_ctrlShiftS!);
    if (_f11 != null) Keybinder.remove(_f11!);
    if (_ctrlV != null) Keybinder.remove(_ctrlV!);
  }

  void toggleEraser() {
    toolOptionsType.value = .hide;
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

    if (widget.currentTool != Select.currentSelect &&
        toolOptionsType.value == .select)
      toolOptionsType.value = .hide;
    if (widget.currentTool == Select.currentSelect) {
      // Enable selection bar only when selection is done
      toolOptionsType.value = Select.currentSelect.doneSelecting
          ? .select
          : .hide;
    }

    final labels = t.editor.toolbar;
    final editable = !widget.readOnly;
    Color swatch(Color ink) => ink.withInversion(invert).withAlpha(255);

    Widget penButton(
      Pen pen,
      String label,
      DockIcon icon,
      ToolOptions options,
    ) => ToolbarIconButton(
      tooltip: label,
      selected: widget.currentTool == pen,
      enabled: editable,
      onPressed: () {
        setState(() {
          showColorOptions = showExportOptions = false;
          toolOptionsType.value =
              widget.currentTool == pen && toolOptionsType.value != options
              ? options
              : .hide;
        });
        if (widget.currentTool != pen) widget.setTool(pen);
      },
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
            tooltip: labels.select,
            selected: widget.currentTool is Select,
            enabled: editable,
            onPressed: () {
              setState(() {
                showColorOptions = showExportOptions = false;
                toolOptionsType.value = .hide;
              });
              Tooltip.dismissAllToolTips();
              if (widget.currentTool is Select) {
                setState(() => _options = !_options);
              } else {
                widget.setTool(Select.currentSelect);
              }
            },
            child: const DockGlyph(.lasso),
          ),
        ),
        penButton(Pen.currentPen, Pen.currentPen.name, .pen, .pen),
        penButton(Pencil.currentPencil, t.editor.pens.pencil, .pencil, .pencil),
        penButton(
          Highlighter.currentHighlighter,
          t.editor.pens.highlighter,
          .marker,
          .highlighter,
        ),
        ToolbarIconButton(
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
            toolOptionsType.value = .hide;
            widget.setTool(LaserPointer.currentLaserPointer);
          },
          child: const DockGlyph(.laser),
        ),
        ToolbarIconButton(
          tooltip: labels.toggleEraser,
          selected: widget.currentTool is Eraser,
          enabled: editable,
          onPressed: toggleEraser,
          child: const DockGlyph(.eraser),
        ),
        ToolbarIconButton(
          tooltip: labels.photo,
          enabled: editable,
          onPressed: widget.pickPhoto,
          child: const DockGlyph(.photo),
        ),
        ToolbarIconButton(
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
          tooltip: labels.export,
          selected: showExportOptions,
          onPressed: toggleExportBar,
          child: const DockGlyph(.export),
        ),
      ],
      panel: (axis) {
        if (_options && widget.currentTool is Select)
          return LassoOptions(anchor: _lassoKey, close: _closeOptions);
        if (showExportOptions) {
          return ExportBar(
            axis: axis,
            toggleExportBar: toggleExportBar,
            exportAsSba: widget.exportAsSba,
            exportAsPdf: widget.exportAsPdf,
            exportAsPng: widget.exportAsPng,
          );
        }
        if (showColorOptions) {
          return ColorBar(
            axis: axis,
            setColor: widget.setColor,
            currentColor: currentColor,
            invert: invert,
          );
        }
        if (widget.textEditing) {
          return ValueListenableBuilder(
            valueListenable: widget.quillFocus,
            builder: (context, quill, _) => quill == null
                ? const SizedBox.shrink()
                : QuillSimpleToolbar(
                    controller: quill.controller,
                    config: QuillSimpleToolbarConfig(
                      axis: axis,
                      multiRowsDisplay: false,
                      // A text dropdown cannot fit a one-button-wide rail.
                      toolbarSize: 36,
                      headerStyleType: .buttons,
                      buttonOptions: QuillSimpleToolbarButtonOptions(
                        selectHeaderStyleButtons:
                            QuillToolbarSelectHeaderStyleButtonsOptions(
                              axis: axis,
                            ),
                      ),
                      showUndo: false,
                      showRedo: false,
                      showFontSize: false,
                      showFontFamily: false,
                      showClearFormat: false,
                    ),
                  ),
          );
        }
        return switch (toolOptionsType.value) {
          .hide => null,
          .pen => PenModal(
            getTool: () => Pen.currentPen,
            setTool: widget.setTool,
          ),
          .highlighter => PenModal(
            getTool: () => Highlighter.currentHighlighter,
            setTool: widget.setTool,
          ),
          .pencil => PenModal(
            getTool: () => Pencil.currentPencil,
            setTool: widget.setTool,
          ),
          .select => SelectionBar(
            key: ObjectKey(Select.currentSelect.selectResult),
            editPoints: widget.editPoints,
            duplicateSelection: widget.duplicateSelection,
            deleteSelection: widget.deleteSelection,
            action: widget.action,
            ratio: widget.ratio,
          ),
        };
      },
    );
  }

  @override
  void dispose() {
    DynamicMaterialApp.removeFullscreenListener(_setState);
    if (DynamicMaterialApp.isFullscreen) {
      DynamicMaterialApp.setFullscreen(false, updateSystem: true);
    }

    toolOptionsType.dispose();
    _removeKeybindings();
    super.dispose();
  }
}

enum ToolOptions { hide, pen, highlighter, pencil, select }
