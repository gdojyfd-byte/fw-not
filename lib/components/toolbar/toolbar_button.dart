import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/dock_layout.dart';
import 'package:saber/components/toolbar/floating_dock.dart';
import 'package:saber/data/prefs.dart';

class const ToolbarIconButton({
  super.key,
  required final String tooltip,
  final bool selected = false,
  final bool enabled = true,
  required final VoidCallback onPressed,
  required final Widget child,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final accent = stows.accentColor.value ?? FloatingDock.purple;
    final foreground = !enabled
        ? const Color(0xff92899f)
        : selected
        ? (accent.computeLuminance() > .36
              ? FloatingDock.surface
              : Colors.white)
        : const Color(0xfff0ecf8);
    return SizedBox.square(
      dimension: DockLayout.cell,
      child: Center(
        child: IconButton(
          style: IconButton.styleFrom(
            fixedSize: const Size.square(44),
            // Yaru sets a 34 px maximum and compact density on desktop.
            minimumSize: const Size.square(44),
            maximumSize: const Size.square(44),
            visualDensity: VisualDensity.standard,
            padding: EdgeInsets.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            backgroundColor: selected && enabled ? accent : Colors.transparent,
            foregroundColor: foreground,
            disabledForegroundColor: foreground,
            shape: const CircleBorder(),
            animationDuration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 150),
          ),
          onPressed: enabled ? onPressed : null,
          tooltip: tooltip,
          isSelected: selected,
          icon: IconTheme(
            data: IconThemeData(color: foreground),
            child: child,
          ),
        ),
      ),
    );
  }
}
