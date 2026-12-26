import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/fw_panel.dart';

class ColorOption extends StatelessWidget {
  const new({
    super.key,
    required this.isSelected,
    this.enabled = true,
    this.onTap,
    this.onLongPress,
    required this.tooltip,
    required this.child,
  });

  final bool isSelected;
  final bool enabled;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? tooltip;
  final Widget child;

  static const double diameter = 34;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip ?? '',
      child: SizedBox.square(
        dimension: 44,
        child: InkWell(
          borderRadius: const .all(.circular(diameter / 2)),
          onTap: enabled ? onTap : null,
          onLongPress: enabled ? onLongPress : null,
          onSecondaryTap: enabled ? onLongPress : null,
          child: Center(
            child: Container(
              width: diameter,
              height: diameter,
              decoration: BoxDecoration(
                shape: .circle,
                border: Border.all(
                  color: isSelected ? FwPanelTheme.accent : FwPanelTheme.line,
                  width: 2,
                ),
              ),
              child: Padding(
                padding: const .all(3),
                child: AnimatedOpacity(
                  opacity: enabled ? 1 : 0.5,
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ColorOptionSeparatorIcon extends StatelessWidget {
  const new({super.key, required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const .symmetric(horizontal: 8, vertical: 4),
      child: Icon(
        icon,
        size: 16,
        color: Color.lerp(
          FwPanelTheme.label,
          FwPanelTheme.accent,
          0.2,
        )!.withValues(alpha: 0.7),
      ),
    );
  }
}
