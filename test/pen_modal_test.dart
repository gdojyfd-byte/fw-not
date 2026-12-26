import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/toolbar/pen_modal.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/highlighter.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/pen_feel.dart';
import 'package:saber/data/tools/pencil.dart';
import 'package:saber/data/tools/shape_pen.dart';
import 'package:saber/i18n/strings.g.dart';

void main() {
  setUpAll(FlavorConfig.setup);
  testWidgets(
    'PenModal fits tablet and desktop and keeps tool settings separate',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final fountain = Pen.fountainPen();
      final ball = Pen.ballpointPen();
      Future<void> show(Pen pen) async {
        await tester.pumpWidget(
          TranslationProvider(
            child: MaterialApp(
              home: Scaffold(
                body: PenModal(
                  key: ObjectKey(pen),
                  getTool: () => pen,
                  setTool: (p) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      for (final size in [const Size(800, 1280), const Size(1280, 720)]) {
        tester.view.physicalSize = size;
        stows.editorToolbarAlignment.value = size.width > size.height
            ? .left
            : .up;
        for (final pen in [
          fountain,
          ball,
          ShapePen(),
          Pencil(),
          Highlighter(),
        ]) {
          await show(pen);
          expect(
            find.text(t.editor.penOptions.sensitivity),
            pen == fountain ? findsOneWidget : findsNothing,
          );
          expect(
            find.text(t.editor.penOptions.liveliness),
            pen == fountain ? findsOneWidget : findsNothing,
          );
          if (pen == fountain) {
            expect(find.text('50%'), findsOneWidget);
            expect(find.text('35%'), findsOneWidget);
            expect(find.text('60%'), findsOneWidget);
          }
          expect(find.text(t.editor.penOptions.sharpness), findsOneWidget);
        }
      }
      await show(fountain);
      final fluid = find.text(t.editor.penOptions.fluidWriting);
      expect(stows.fluidWriting.value, isTrue);
      await tester.ensureVisible(fluid);
      await tester.tap(fluid);
      await tester.pumpAndSettle();
      expect(stows.fluidWriting.value, isFalse);
      await show(ball);
      await tester.ensureVisible(fluid);
      await tester.tap(fluid);
      await tester.pumpAndSettle();
      expect(stows.fluidWriting.value, isTrue);
      await show(fountain);
      for (final name in [
        t.editor.penOptions.fountain,
        t.editor.penOptions.natural,
      ]) {
        await tester.tap(find.text(name));
        await tester.pumpAndSettle();
        expect(
          stows.penFeels[fountain.toolId]!.value.sharpness,
          name == t.editor.penOptions.fountain ? 1 : 0,
        );
      }
      tester.widget<Slider>(find.byType(Slider).at(3)).onChanged!(0);
      await tester.pump();
      expect(stows.penFeels[fountain.toolId]!.value.liveliness, 0);
      await tester.tap(find.text(t.editor.penOptions.natural));
      await tester.pumpAndSettle();
      expect(
        stows.penFeels[fountain.toolId]!.value.matches(PenFeel.natural),
        isTrue,
      );
      tester.widget<Slider>(find.byType(Slider).at(2)).onChanged!(0);
      await tester.pump();
      expect(stows.penFeels[fountain.toolId]!.value.pressure, 0);
      expect(stows.penFeels[ball.toolId]!.value.active, isFalse);
      final restored = PenFeel.fromJson(
        stows.penFeels[fountain.toolId]!.value.toJson(),
      );
      expect(restored.pressure, 0);
      final hold = find.text(t.editor.penOptions.drawHold);
      await tester.ensureVisible(hold);
      await tester.tap(hold);
      await tester.pumpAndSettle();
      expect(stows.holdShapes.value, isFalse);
      expect(stows.holdToStraighten.value, isFalse);
      final reset = find.text(t.editor.penOptions.reset);
      await tester.ensureVisible(reset);
      await tester.tap(reset);
      await tester.pumpAndSettle();
      expect(stows.penFeels[fountain.toolId]!.value.pressure, .5);
    },
  );
}
