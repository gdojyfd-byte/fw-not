import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/dock_icon.dart';
import 'package:saber/components/toolbar/floating_dock.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/i18n/strings.g.dart';

/// Measure the actual button after scroll, wrap and safe-area layout.
class LassoOptions extends StatefulWidget {
  const new({super.key, required this.anchor, required this.close});
  final GlobalKey anchor;
  final VoidCallback close;
  @override
  State<LassoOptions> createState() => _LassoOptionsState();
}

class _LassoOptionsState extends State<LassoOptions> {
  Offset? button;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final anchor =
            widget.anchor.currentContext?.findRenderObject() as RenderBox?;
        if (anchor == null || !anchor.hasSize) return;
        final area = context.findRenderObject()! as RenderBox;
        final point = area.globalToLocal(
          anchor.localToGlobal(anchor.size.center(Offset.zero)),
        );
        if (point != button) setState(() => button = point);
      });
      final p = button;
      if (p == null) return const SizedBox.expand();
      final w = limits.maxWidth, h = limits.maxHeight;
      final side = p.dx < 0 || p.dx > w;
      final width = min(320.0, w), height = min(488.0, h);
      final left = side
          ? (p.dx < 0 ? 0.0 : w - width)
          : (p.dx - width / 2).clamp(0.0, w - width);
      final top = side
          ? (p.dy - height / 2).clamp(0.0, h - height)
          : (p.dy < 0 ? 0.0 : h - height);
      final arrow = Offset(
        side
            ? (p.dx < 0 ? left : left + width)
            : p.dx.clamp(left + 16, left + width - 16),
        side
            ? p.dy.clamp(top + 16, top + height - 16)
            : (p.dy < 0 ? top : top + height),
      );
      return Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            left: arrow.dx - 6,
            top: arrow.dy - 6,
            child: Transform.rotate(
              angle: pi / 4,
              child: const ColoredBox(
                color: FloatingDock.lavender,
                child: SizedBox.square(dimension: 12),
              ),
            ),
          ),
          Positioned(
            left: left,
            top: top,
            width: width,
            height: height,
            child: TapRegion(
              groupId: widget.anchor,
              onTapOutside: (_) => widget.close(),
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 150),
                builder: (context, t, child) =>
                    Opacity(opacity: t, child: child),
                child: _Settings(widget.close),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _Settings extends StatelessWidget {
  const new(this.close);
  final VoidCallback close;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      stows.lassoTypes,
      stows.lassoRect,
      stows.lassoLocked,
      stows.lassoTouch,
      stows.lassoCapture,
      stows.accentColor,
    ]),
    builder: (context, _) {
      final l = t.editor.fwSelection, bar = t.editor.toolbar;
      final accent = stows.accentColor.value ?? FloatingDock.purple;
      final fill =
          accent.computeLuminance() > .35 || accent.computeLuminance() < .055
          ? FloatingDock.purple
          : accent;
      final light = Color.lerp(accent, Colors.white, .64)!;
      Widget action(
        String label,
        bool active,
        VoidCallback press, {
        DockIcon? icon,
      }) => Semantics(
        label: icon != null ? label : null,
        selected: active,
        button: true,
        child: InkWell(
          onTap: press,
          borderRadius: BorderRadius.circular(13),
          child: Container(
            alignment: Alignment.center,
            width: icon == null ? null : 48,
            key: icon == null ? null : ValueKey(icon),
            padding: const EdgeInsets.symmetric(horizontal: 4),
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(13),
              color: active ? fill : FloatingDock.surface,
              border: Border.all(color: active ? light : FloatingDock.line),
            ),
            child: icon == null
                ? Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: active ? Colors.white : light,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  )
                : IconTheme(
                    data: IconThemeData(color: active ? Colors.white : light),
                    child: DockGlyph(icon),
                  ),
          ),
        ),
      );
      Widget pair(
        String heading,
        String a,
        String b,
        bool first,
        ValueChanged<bool> set,
      ) => Column(
        crossAxisAlignment: .start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Text(heading, style: TextStyle(color: light)),
          ),
          Row(
            children: [
              Expanded(child: action(a, first, () => set(true))),
              const SizedBox(width: 4),
              Expanded(child: action(b, !first, () => set(false))),
            ],
          ),
        ],
      );
      Widget toggle(String label, bool value, ValueChanged<bool> set) => Row(
        children: [
          Expanded(
            child: Text(label, style: const TextStyle(color: Colors.white)),
          ),
          Switch(
            value: value,
            onChanged: set,
            activeTrackColor: fill,
            activeThumbColor: Colors.white,
          ),
        ],
      );
      final rect = stows.lassoRect.value,
          touch = stows.lassoTouch.value,
          mask = stows.lassoTypes.value;
      final labels = [l.pens, l.pencil, l.marker, l.shape, l.photo];
      const icons = [
        DockIcon.pen,
        DockIcon.pencil,
        DockIcon.marker,
        DockIcon.shape,
        DockIcon.photo,
      ];
      return Material(
        key: const ValueKey('lasso-settings'),
        color: FloatingDock.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(21),
          side: const BorderSide(color: FloatingDock.line),
        ),
        clipBehavior: Clip.antiAlias,
        elevation: 8,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
          child: Column(
            crossAxisAlignment: .stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l.lasso,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  action(
                    MaterialLocalizations.of(context).closeButtonLabel,
                    false,
                    close,
                    icon: .close,
                  ),
                ],
              ),
              CustomPaint(
                size: const Size(double.infinity, 64),
                painter: _Preview(rect, touch, light),
              ),
              pair(
                l.form,
                l.free,
                l.rect,
                !rect,
                (v) => stows.lassoRect.value = !v,
              ),
              pair(
                l.rule,
                bar.lassoTouch,
                bar.lassoInside,
                touch,
                (v) => stows.lassoTouch.value = v,
              ),
              toggle(
                l.include,
                stows.lassoLocked.value,
                (v) => stows.lassoLocked.value = v,
              ),
              toggle(
                l.capture,
                stows.lassoCapture.value,
                (v) => stows.lassoCapture.value = v,
              ),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(l.types, style: TextStyle(color: light)),
              ),
              Wrap(
                spacing: 6,
                runSpacing: 4,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < 5; i++)
                    action(labels[i], mask & (1 << i) != 0, () {
                      final next = mask ^ (1 << i);
                      if (next != 0) stows.lassoTypes.value = next;
                    }, icon: icons[i]),
                ],
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Preview extends CustomPainter {
  new(this.rect, this.touch, this.color);
  final bool rect, touch;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = Rect.fromCenter(
      center: center,
      width: min(110, size.width * .55),
      height: 49,
    );
    final path = Path();
    if (rect) {
      path.addRect(r);
    } else {
      path.addOval(r);
    }
    final pen = Paint()..color = color.withValues(alpha: .14);
    canvas.drawPath(path, pen);
    canvas.drawPath(
      path,
      pen
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );
    canvas.drawLine(
      center - Offset(size.width * .34, -12),
      center + const Offset(29, -12),
      pen
        ..color = touch ? Colors.white : const Color(0xff958ba4)
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4,
    );
  }

  @override
  bool shouldRepaint(_Preview old) =>
      old.rect != rect || old.touch != touch || old.color != color;
}
