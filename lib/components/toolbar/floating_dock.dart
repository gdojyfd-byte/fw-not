import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/dock_effects.dart';
import 'package:saber/components/toolbar/dock_layout.dart';
import 'package:saber/components/toolbar/lasso_options.dart';
import 'package:saber/data/editor/dock_position.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/i18n/strings.g.dart';

class FloatingDock extends StatefulWidget {
  const new({
    super.key,
    required this.canvas,
    required this.hidden,
    required this.buttons,
    required this.panel,
  });

  final Widget canvas;
  final bool hidden;
  final List<Widget> buttons;
  final Widget? Function(Axis) panel;

  static const surface = Color(0xff18141f);
  static const line = Color(0xff3b3252);
  static const purple = Color(0xff7c5cff);
  static const lavender = Color(0xffb49cff);

  @override
  State<FloatingDock> createState() => _FloatingDockState();
}

class _FloatingDockState extends State<FloatingDock>
    with SingleTickerProviderStateMixin {
  late final _snap = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 430),
    value: 1,
  );
  PointerDownEvent? _start;
  late Offset _origin;
  Offset? _drag;
  Offset? _release;
  DockPosition? _target;

  void _gripDown(PointerDownEvent e) {
    // A fresh grip down supersedes a lost up/cancel. Other page contacts
    // (including a resting hand) are unrelated to this pointer.
    _cancel();
    if (Pen.currentStroke != null) return;
    setState(() => _start = e);
  }

  void _cancel() {
    if (_start == null) return;
    setState(() {
      _start = null;
      _drag = null;
      _target = null;
    });
  }

  void _move(PointerMoveEvent e, Rect dock, Size size) {
    final start = _start;
    if (start == null || e.pointer != start.pointer) return;
    final delta = e.position - start.position;
    if (Pen.currentStroke != null) return _cancel();
    if (_drag == null) {
      if (delta.distance < 8) return;
      _origin = dock.topLeft;
      _snap.stop();
    }
    setState(() {
      _target = DockPosition.nearest(e.localPosition, size);
      _drag = _origin + delta;
    });
  }

  void _up(PointerUpEvent e, Rect dock) {
    if (e.pointer != _start?.pointer) return;
    if (_target == null || Pen.currentStroke != null) return _cancel();
    _start = null;
    _release = dock.center;
    stows.editorDock.value = _target!.name;
    setState(() {
      _drag = null;
      _target = null;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _snap.value = 1;
    } else {
      _snap.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final custom = stows.accentColor.value;
    final accent = custom ?? FloatingDock.purple;
    final highlight = custom == null
        ? FloatingDock.lavender
        : Color.lerp(custom, Colors.white, .38)!;
    final reduce = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return ListenableBuilder(
          listenable: Listenable.merge([stows.editorDock, _snap]),
          builder: (context, _) {
            final position = stows.dockPosition;
            final end = DockLayout.target(
              size,
              position,
              widget.buttons.length + 1,
            );
            final animating = !reduce && _snap.isAnimating;
            final t = animating ? _snap.value : 1.0;
            final eased = Curves.easeOutBack.transform(min(1.0, t * 1.35));
            final offset =
                _drag ??
                (animating
                    ? Offset.lerp(_release!, end.center, eased)! -
                          end.size.center(Offset.zero)
                    : end.topLeft);
            final dock =
                Offset(
                  offset.dx.clamp(0.0, max(0.0, size.width - end.width)),
                  offset.dy.clamp(0.0, max(0.0, size.height - end.height)),
                ) &
                end.size;
            return DockLayout(
              position: position,
              bounds: widget.hidden ? Rect.zero : dock,
              child: Listener(
                onPointerMove: (e) => _move(e, dock, size),
                onPointerUp: (e) => _up(e, dock),
                onPointerCancel: (e) {
                  if (e.pointer == _start?.pointer) _cancel();
                },
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    widget.canvas,
                    if (!widget.hidden && !dock.isEmpty) ...[
                      if (_drag != null || animating)
                        IgnorePointer(
                          child: CustomPaint(
                            painter: DockEffects(highlight, _target, dock, t),
                          ),
                        ),
                      if (_drag == null && !animating)
                        _panel(position, dock, size),
                      Positioned.fromRect(
                        key: const ValueKey('fw-dock'),
                        rect: dock,
                        child: _surface(position, accent, highlight),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _surface(DockPosition position, Color accent, Color highlight) {
    const cell = DockLayout.cell;
    final vertical = position.vertical;
    final axis = vertical ? Axis.vertical : Axis.horizontal;
    final grip = MouseRegion(
      cursor: _drag == null
          ? SystemMouseCursors.grab
          : SystemMouseCursors.grabbing,
      child: Tooltip(
        message: t.editor.toolbar.moveDock,
        triggerMode: TooltipTriggerMode.manual,
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: _gripDown,
          child: SizedBox.square(
            dimension: 48,
            child: Center(
              child: Transform.scale(
                scale:
                    _start != null && !MediaQuery.disableAnimationsOf(context)
                    ? 1.16
                    : 1,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      if (_start != null)
                        BoxShadow(
                          color: accent,
                          blurRadius: 12,
                          spreadRadius: 6,
                        ),
                    ],
                  ),
                  child: SizedBox(
                    width: vertical ? 20 : 12,
                    height: vertical ? 12 : 20,
                    child: Wrap(
                      direction: vertical ? Axis.vertical : Axis.horizontal,
                      spacing: 4,
                      runSpacing: 4,
                      children: [
                        for (var i = 0; i < 6; i++)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: _start == null
                                  ? const Color(0xffb8accd)
                                  : Colors.white,
                            ),
                            child: const SizedBox.square(dimension: 4),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    const slot = SizedBox.square(dimension: cell);
    final separator = SizedBox(
      width: vertical ? cell : DockLayout.separator,
      height: vertical ? DockLayout.separator : cell,
      child: Center(
        child: ColoredBox(
          color: FloatingDock.line,
          child: SizedBox(width: vertical ? 26 : 1, height: vertical ? 1 : 26),
        ),
      ),
    );
    final tools = position.corner
        ? SingleChildScrollView(
            physics: _drag == null
                ? null
                : const NeverScrollableScrollPhysics(),
            child: Wrap(children: [slot, ...widget.buttons]),
          )
        : Flex(
            direction: axis,
            children: [
              slot,
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: axis,
                  child: Flex(
                    direction: axis,
                    mainAxisSize: .min,
                    children: [
                      ...widget.buttons.take(2),
                      separator,
                      ...widget.buttons.skip(2).take(7),
                      separator,
                      ...widget.buttons.skip(9),
                    ],
                  ),
                ),
              ),
            ],
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        color: FloatingDock.surface,
        borderRadius: BorderRadius.circular(position.corner ? 24 : 29),
        border: Border.all(
          color: _drag != null ? highlight : FloatingDock.line,
          width: _drag != null ? 2 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: _drag != null
                ? accent.withValues(alpha: .5)
                : const Color(0x60140832),
            offset: const Offset(0, 6),
            blurRadius: 24,
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.all(DockLayout.padding),
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  scrollbars: false,
                  dragDevices: {...PointerDeviceKind.values},
                ),
                child: TooltipVisibility(visible: _drag == null, child: tools),
              ),
            ),
            Positioned(
              left: DockLayout.padding - 1,
              top: DockLayout.padding - 1,
              child: grip,
            ),
          ],
        ),
      ),
    );
  }

  Widget _panel(DockPosition position, Rect dock, Size size) {
    const gap = DockLayout.gap;
    final a = position.alignment;
    final side = DockLayout.panelOnSide(size, position);
    final menu = widget.panel(side ? Axis.vertical : Axis.horizontal);
    if (menu == null) return const SizedBox.shrink();
    final area = Rect.fromLTRB(
      side && a.x < 0 ? dock.right + gap : gap,
      !side && a.y < 0 ? dock.bottom + gap : gap,
      side && a.x > 0 ? dock.left - gap : size.width - gap,
      !side && a.y > 0 ? dock.top - gap : size.height - gap,
    );
    if (area.width < 48 || area.height < 48) return const SizedBox.shrink();
    if (menu is LassoOptions)
      return Positioned.fromRect(rect: area, child: menu);
    return Positioned.fromRect(
      rect: area,
      child: Align(
        alignment: a,
        child: Material(
          elevation: 6,
          clipBehavior: Clip.antiAlias,
          color: ColorScheme.of(context).surfaceContainerHigh,
          borderRadius: BorderRadius.circular(22),
          child: menu,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _snap.dispose();
    super.dispose();
  }
}
