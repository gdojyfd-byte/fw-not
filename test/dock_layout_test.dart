import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:saber/components/toolbar/dock_layout.dart';
import 'package:saber/data/editor/dock_position.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';

void main() {
  setUpAll(FlavorConfig.setup);

  test(
    'import each legacy alignment once and preserve an explicit corner',
    () async {
      for (final old in AxisDirection.values) {
        final prefs = Stows();
        prefs.editorToolbarAlignment.value = old;
        await prefs.loadEditorDock();
        expect(prefs.dockPosition.name, old.name);
        prefs.editorDock.value = DockPosition.bottomRight.name;
        await prefs.loadEditorDock();
        expect(prefs.dockPosition, DockPosition.bottomRight);
        expect(prefs.editorToolbarAlignment.value, old);
      }
    },
  );

  for (final size in [
    const Size(1280, 744),
    const Size(800, 1224),
    const Size(320, 220),
  ]) {
    test('all anchors, paste, undo and shape options stay clear at $size', () {
      final screen = Offset.zero & size;
      for (final position in DockPosition.values) {
        expect(
          DockPosition.nearest(position.alignment.alongSize(size), size),
          position,
        );
        final dock = DockLayout.target(size, position, 15);
        expect(dock.intersect(screen), dock);
        for (final menu in [
          const Size(96, 48),
          const Size(220, 48),
          const Size(176, 44),
        ]) {
          for (final start in [
            dock.center,
            size.bottomRight(Offset.zero),
            size.bottomCenter(Offset.zero),
          ]) {
            final bounds = DockLayout.avoid(dock, size, menu, start) & menu;
            expect(bounds.intersect(screen), bounds);
            expect(
              bounds.overlaps(dock),
              isFalse,
              reason: '$position $bounds vs $dock',
            );
          }
        }
      }
    });
  }
}
