// Linux Flutter engine entry point. Only the editor receives simulated input.
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:saber/components/canvas/pencil_shader.dart';
import 'package:saber/components/theming/saber_theme.dart';
import 'package:saber/data/file_manager/file_manager.dart';
import 'package:saber/data/flavor_config.dart';
import 'package:saber/data/prefs.dart';
import 'package:saber/data/tools/pen.dart';
import 'package:saber/data/tools/select.dart';
import 'package:saber/i18n/strings.g.dart';
import 'package:saber/pages/editor/editor.dart';

final binding = AutomatedTestWidgetsFlutterBinding();
final surface = GlobalKey();
final editor = GlobalKey<EditorState>();
final env = Platform.environment;
final scenario = env['SCENE']!;
final size = env['WIDTH'] == '800'
    ? const Size(800, 1280)
    : const Size(1440, 900);
final center = Offset(size.width * .5, size.height * .43);
var frame = 0;
var pointer = 0;
var millis = 0;

void check(bool ok) {
  if (!ok) throw StateError('Scenario did not complete: $scenario');
}

Future<void> snap() async {
  await binding.pump(const Duration(milliseconds: 20));
  final boundary =
      surface.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await binding.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    File('/out/${frame++}.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    image.dispose();
  });
}

// Five pressure samples per rendered frame. Playback slows the gesture down.
Future<void> stroke(Offset Function(double) point, {int samples = 60}) async {
  var p = point(0);
  const kind = PointerDeviceKind.stylus;
  binding.handlePointerEvent(
    PointerDownEvent(
      pointer: ++pointer,
      kind: kind,
      position: p,
      pressure: .2,
      timeStamp: Duration(milliseconds: millis),
    ),
  );
  for (int i = 1; i <= samples; i++) {
    final f = i / samples;
    final next = point(f);
    millis += 4;
    binding.handlePointerEvent(
      PointerMoveEvent(
        pointer: pointer,
        kind: kind,
        position: next,
        delta: next - p,
        pressure: .55 - .45 * cos(6 * pi * f),
        timeStamp: Duration(milliseconds: millis),
      ),
    );
    p = next;
    if (i % 5 == 0) await snap();
  }
  millis += 4;
  binding.handlePointerEvent(
    PointerUpEvent(
      pointer: pointer,
      kind: kind,
      position: p,
      timeStamp: Duration(milliseconds: millis),
    ),
  );
  await snap();
}

Future<void> tap(String tooltip) async {
  final box =
      find.byTooltip(tooltip).evaluate().single.renderObject! as RenderBox;
  final p = box.localToGlobal(box.size.center(Offset.zero));
  binding.handlePointerEvent(PointerDownEvent(pointer: ++pointer, position: p));
  binding.handlePointerEvent(PointerUpEvent(pointer: pointer, position: p));
  await snap();
  await binding.pump(const Duration(milliseconds: 400));
}

Future<void> open() async {
  final theme = SaberTheme.createThemeFromSeed(
    Colors.blue,
    env['THEME'] == 'dark' ? .dark : .light,
    .android,
  );
  binding.attachRootWidget(
    binding.wrapWithDefaultView(
      RepaintBoundary(
        key: surface,
        child: TranslationProvider(
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            home: Editor(key: editor, path: '/Çizim'),
          ),
        ),
      ),
    ),
  );
  binding.scheduleFrame();
  for (var i = 0; i < 10; i++) {
    await binding.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 40)),
    );
    await binding.pump(const Duration(milliseconds: 200));
  }
}

int get ink => editor.currentState!.coreInfo.pages.first.strokes.length;
Future<void> replay() async {
  // The automated binding starts at a fixed UTC instant. Only pump advances
  // the virtual tablet clock, independent of compiler and disk speed.
  check(binding.clock.now().isAtSameMomentAs(DateTime.utc(2015)));
  await binding.setSurfaceSize(size);
  await open();
  check(ink == 0);
  if (scenario == 'shape') {
    await stroke(
      (f) => center + Offset(120 * cos(2 * pi * f), 120 * sin(2 * pi * f)),
    );
  } else {
    await stroke((f) => center + Offset(390 * (f - .5), 55 * sin(6 * pi * f)));
  }
  check(ink == 1);
  switch (scenario) {
    case 'write':
      await stroke(
        (f) => center + Offset(390 * (f - .5), 110 - 20 * sin(pi * f)),
        samples: 30,
      );
      check(ink == 2);
    case 'select':
    case 'move':
      await tap(t.editor.toolbar.select);
      await stroke(
        (f) => center + Offset(290 * cos(2 * pi * f), 160 * sin(2 * pi * f)),
      );
      check(Select.currentSelect.selectResult.strokes.isNotEmpty);
      if (scenario == 'move') {
        final selected = Select.currentSelect.selectResult;
        final initial = selected.path.getBounds();
        await stroke((f) => center + Offset(50 * f, 140 * f), samples: 30);
        check(Select.currentSelect.selectResult.path.getBounds() != initial);
      }
    case 'erase':
      await tap(t.editor.toolbar.toggleEraser);
      await stroke(
        (f) => center + Offset(390 * (f - .5), 55 * sin(6 * pi * f)),
      );
      check(ink == 0);
    case 'toolbar':
      await tap(t.editor.toolbar.toggleColors);
    case 'menu':
      await tap(Pen.currentPen.name);
    case 'reopen':
      await binding.runAsync(editor.currentState!.saveToFile);
      binding.attachRootWidget(binding.wrapWithDefaultView(const SizedBox()));
      await binding.pump();
      check(editor.currentState == null);
      await open();
      check(ink == 1);
    case 'shape':
      break;
    default:
      throw StateError('Unknown scenario');
  }
  await binding.pump(const Duration(seconds: 2));
  await snap();
  final error = binding.takeException();
  if (error != null) throw error;
  exit(0);
}

Future<void> main() async {
  binding.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('window_manager'),
    (call) async => call.method == 'setFullScreen' ? true : null,
  );
  FlavorConfig.setup();
  FileManager.documentsDirectory = Directory.systemTemp.createTempSync().path;
  stows.platform.value = TargetPlatform.android;
  stows.lastTool.value = scenario == 'shape' ? .shapePen : .fountainPen;
  await PencilShader.init();
  await LocaleSettings.setLocaleRaw('tr');
  await binding.runTest(replay, () {});
  exit(1);
}
