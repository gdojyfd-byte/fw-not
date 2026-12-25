import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const channel = MethodChannel('probe');
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final samples = <Offset>[];
  final committed = ValueNotifier<List<Offset>>([]);
  runApp(
    Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        samples
          ..clear()
          ..add(event.position);
      },
      onPointerMove: (event) => samples.add(event.position),
      onPointerUp: (event) async {
        samples.add(event.position);
        committed.value = List.of(samples);
        await WidgetsBinding.instance.endOfFrame;
        await channel.invokeMethod<void>('painted', samples.length);
      },
      child: ValueListenableBuilder(
        valueListenable: committed,
        builder: (context, points, _) => CustomPaint(
          painter: Ink(points, View.of(context).devicePixelRatio),
        ),
      ),
    ),
  );
}

class Ink extends CustomPainter {
  Ink(this.points, this.scale);
  final List<Offset> points;
  final double scale;
  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawColor(const Color(0xffddffdd), BlendMode.src);
    if (points.isEmpty) return;
    canvas.drawPath(
      Path()..addPolygon(points, false),
      Paint()
        ..color = const Color(0xff0022dd)
        ..strokeWidth = 14 / scale
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(Ink oldDelegate) => true;
}
