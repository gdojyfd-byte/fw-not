import 'dart:math';

import 'package:flutter/rendering.dart' show RenderFlex, RenderWrap;
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/dock_icon.dart';
import 'package:saber/components/toolbar/floating_dock.dart';
import 'package:saber/data/prefs.dart';

/// Local to editor popovers. Do not inherit the app's seed, brightness or
/// platform-specific maximum button sizes.
abstract final class FwPanelTheme {
  static const surface = FloatingDock.surface;
  static const line = FloatingDock.line;
  static const foreground = Colors.white;
  static const radius = BorderRadius.all(Radius.circular(20));
  static const inset = BorderRadius.all(Radius.circular(12));
  static const duration = Duration(milliseconds: 150);

  static Color get accent => stows.accentColor.value ?? FloatingDock.purple;
  static Color get label => stows.accentColor.value == null
      ? FloatingDock.lavender
      : Color.lerp(accent, foreground, .68)!;

  // Retain the chosen hue, including very light custom accents. White text
  // requires a background luminance of at most .183 for 4.5:1 contrast.
  static Color get fill {
    var color = accent.withAlpha(255);
    while (color.computeLuminance() > .183) {
      color = Color.lerp(color, surface, .08)!;
    }
    return color;
  }

  static Color paper(Color ink) => ink.computeLuminance() > .44
      ? surface
      : Color.lerp(foreground, FloatingDock.lavender, .08)!;

  static ThemeData data(BuildContext context) {
    final selected = fill, light = label;
    final scheme = ColorScheme.dark(
      surface: surface,
      surfaceContainer: surface,
      surfaceContainerHigh: line,
      onSurface: foreground,
      onSurfaceVariant: light,
      outline: line,
      primary: selected,
      onPrimary: foreground,
      primaryContainer: selected,
      onPrimaryContainer: foreground,
      secondary: light,
      secondaryContainer: selected,
      onSecondaryContainer: foreground,
      surfaceTint: Colors.transparent,
    );
    final text = Theme.of(context).textTheme
        .apply(bodyColor: foreground, displayColor: foreground);
    final bg = WidgetStateProperty.resolveWith<Color>(
      (s) => s.contains(WidgetState.selected) ? selected : surface,
    );
    final fg = WidgetStateProperty.resolveWith<Color>(
      (s) => s.contains(WidgetState.selected) ? foreground : light,
    );
    return ThemeData(
      platform: Theme.of(context).platform,
      colorScheme: scheme,
      canvasColor: surface,
      textTheme: text,
      dividerColor: line,
      dividerTheme: const DividerThemeData(color: line),
      iconTheme: IconThemeData(color: light),
      sliderTheme: SliderThemeData(
        activeTrackColor: accent,
        inactiveTrackColor: line,
        thumbColor: foreground,
        inactiveTickMarkColor: Colors.transparent,
        activeTickMarkColor: Colors.transparent,
        overlayColor: accent.withValues(alpha: .15),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(foreground),
        trackColor: WidgetStateProperty.resolveWith(
          (s) => s.contains(WidgetState.selected) ? accent : line,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: bg,
          foregroundColor: fg,
          side: const WidgetStatePropertyAll(BorderSide(color: line)),
          shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: inset),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: light,
          disabledForegroundColor: light.withValues(alpha: .65),
          shape: const RoundedRectangleBorder(borderRadius: inset),
        ),
      ),
    );
  }
}

class const FwSurface({super.key, required final Widget child})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: stows.accentColor,
    builder: (context, _, _) => Theme(
      data: FwPanelTheme.data(context),
      child: Material(
        color: FwPanelTheme.surface,
        elevation: 2,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: FwPanelTheme.radius,
          side: BorderSide(color: FwPanelTheme.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    ),
  );
}

class const FwPreview({
  super.key,
  required final Color ink,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      color: FwPanelTheme.paper(ink),
      borderRadius: FwPanelTheme.inset,
      border: Border.all(color: FwPanelTheme.line),
    ),
    child: child,
  );
}

class const FwPanel({
  super.key,
  required final String title,
  required final VoidCallback? close,
  required final Widget child,
  final Widget? preview,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => FwSurface(
    child: Column(
      mainAxisSize: .min,
      crossAxisAlignment: .stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 6, 0),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: FwPanelTheme.foreground,
                  ),
                ),
              ),
              if (close != null)
                IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonLabel,
                  style: IconButton.styleFrom(
                    minimumSize: const Size.square(44),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: FwPanelTheme.label,
                  ),
                  onPressed: close,
                  icon: const DockGlyph(.close),
                ),
            ],
          ),
        ),
        Flexible(
          child: _PanelScroll(
            child: Column(
              mainAxisSize: .min,
              crossAxisAlignment: .stretch,
              children: [
                if (preview != null) ...[preview!, const SizedBox(height: 10)],
                child,
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class _PanelScroll extends StatefulWidget {
  const new({required this.child});
  final Widget child;
  @override
  State<_PanelScroll> createState() => _PanelScrollState();
}

class _PanelScrollState extends State<_PanelScroll> {
  var more = false;
  final _content = GlobalKey();
  double? _height;

  // Measure actual row ends, including wrapped labels and accessibility
  // text. Shrink a partial final row out of the initial viewport, leaving
  // enough room to scroll even if one control is taller than the window.
  void _fitRows(double available) {
    final content = _content.currentContext?.findRenderObject() as RenderBox?;
    if (content == null || !content.hasSize) return;
    var bottom = 0.0;
    void measure(RenderBox box) {
      final end =
          box.localToGlobal(Offset(0, box.size.height), ancestor: content).dy +
          4;
      if (end <= available) {
        bottom = max(bottom, end);
      } else if (box is RenderWrap ||
          box is RenderFlex && box.direction == Axis.vertical) {
        box.visitChildren((child) => measure(child as RenderBox));
      }
    }

    measure(content);
    final height =
        content.size.height + 16 > available &&
            bottom >= 80 &&
            available - bottom < 84
        ? bottom
        : null;
    if (height != _height) setState(() => _height = height);
  }

  bool update(ScrollMetrics m) {
    if (m.axis == Axis.vertical && more != (m.extentAfter > 1)) {
      setState(() => more = m.extentAfter > 1);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fitRows(constraints.maxHeight);
      });
      return SizedBox(
        height: _height,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => update(n.metrics),
          child: NotificationListener<ScrollNotification>(
            onNotification: (n) => update(n.metrics),
            child: Stack(
              children: [
                SingleChildScrollView(
                  primary: false,
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                  child: KeyedSubtree(key: _content, child: widget.child),
                ),
                if (more)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 20,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              FwPanelTheme.surface.withValues(alpha: 0),
                              FwPanelTheme.surface,
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// A dock button can move inside its scroll view. Measure it in the available
/// area's coordinates rather than guessing a slot from the tool index.
class DockPanel extends StatefulWidget {
  const new({
    super.key,
    required this.anchor,
    required this.child,
    this.width = 344,
  });
  final GlobalKey anchor;
  final Widget child;
  final double width;
  @override
  State<DockPanel> createState() => _DockPanelState();
}

class _DockPanelState extends State<DockPanel> {
  Offset? point;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final box =
            widget.anchor.currentContext?.findRenderObject() as RenderBox?;
        if (box == null || !box.hasSize) return;
        final area = context.findRenderObject()! as RenderBox;
        final p = area.globalToLocal(
          box.localToGlobal(box.size.center(Offset.zero)),
        );
        if (p != point) setState(() => point = p);
      });
      return PanelPlacement(
        anchor: point ?? limits.biggest.topCenter(Offset.zero),
        width: widget.width,
        child: widget.child,
      );
    },
  );
}

class const PanelPlacement({
  super.key,
  required final Offset anchor,
  required final double width,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => CustomMultiChildLayout(
    delegate: _PlacePanel(anchor, width),
    children: [
      LayoutId(
        id: 0,
        child: IgnorePointer(
          child: Transform.rotate(
            angle: pi / 4,
            child: ColoredBox(
              color: FwPanelTheme.label,
              child: const SizedBox.square(dimension: 10),
            ),
          ),
        ),
      ),
      LayoutId(id: 1, child: child),
    ],
  );
}

class _PlacePanel extends MultiChildLayoutDelegate {
  new(this.point, this.width);
  final Offset point;
  final double width;
  @override
  void performLayout(Size size) {
    final w = min(width, size.width);
    final panel = layoutChild(
      1,
      BoxConstraints(minWidth: w, maxWidth: w, maxHeight: size.height),
    );
    final h = panel.height;
    final side = point.dy > 0 && point.dy < size.height;
    final x = (point.dx - w / 2).clamp(0.0, size.width - w);
    final y = (point.dy - h / 2).clamp(0.0, size.height - h);
    positionChild(1, Offset(x, y));
    final arrow = Offset(
      side
          ? (point.dx < 0 ? x : x + w)
          : point.dx.clamp(x + min(w / 2, 22.0), x + w - min(w / 2, 22.0)),
      side
          ? point.dy.clamp(y + min(h / 2, 22.0), y + h - min(h / 2, 22.0))
          : (point.dy <= 0 ? y : y + h),
    );
    layoutChild(0, BoxConstraints.tight(const Size.square(10)));
    positionChild(0, arrow - const Offset(5, 5));
  }

  @override
  bool shouldRelayout(_PlacePanel old) =>
      old.point != point || old.width != width;
}

class const PanelTransition({super.key, final Widget? child})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : FwPanelTheme.duration,
    layoutBuilder: (current, outgoing) => Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        for (final previous in outgoing) IgnorePointer(child: previous),
        ?current,
      ],
    ),
    child: child,
  );
}

class const FwChoice({
  super.key,
  required final String label,
  required final bool active,
  required final VoidCallback press,
  final DockIcon? icon,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final color = active ? FwPanelTheme.foreground : FwPanelTheme.label;
    return Semantics(
      label: icon != null ? label : null,
      selected: active,
      button: true,
      child: InkWell(
        onTap: press,
        borderRadius: FwPanelTheme.inset,
        child: Container(
          alignment: Alignment.center,
          width: icon == null ? null : 48,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
          decoration: BoxDecoration(
            borderRadius: FwPanelTheme.inset,
            color: active ? FwPanelTheme.fill : FwPanelTheme.surface,
            border: Border.all(
              color: active ? FwPanelTheme.label : FwPanelTheme.line,
            ),
          ),
          child: icon == null
              ? Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.w600,
                    fontSize: 13,
                  ),
                )
              : IconTheme(
                  data: IconThemeData(color: color),
                  child: DockGlyph(icon!),
                ),
        ),
      ),
    );
  }
}
