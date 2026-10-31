import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:car_launch_tracker/ui/motion/container_route.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('v7 容器转场帧序列和回程可见性', (tester) async {
    if (Platform.environment['RUN_SCREENSHOTS'] != '1') return;
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final scenes = ['card_detail', 'calendar_day', 'miit_detail'];
    final origins = [const Rect.fromLTWH(18, 260, 376, 210), const Rect.fromLTWH(30, 250, 48, 48), const Rect.fromLTWH(16, 310, 380, 260)];
    for (var scene = 0; scene < scenes.length; scene++) {
      final origin = origins[scene];
      final route = ContainerRoute<void>(startRect: origin, builder: (_) => const SizedBox());
      final rootKey = GlobalKey();
      var progress = 0.0;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: RepaintBoundary(key: rootKey, child: Stack(children: [
        Positioned.fill(child: ColoredBox(color: Colors.black)),
        Positioned.fromRect(rect: route.rectAt(progress, const Size(412, 915)), child: DecoratedBox(decoration: BoxDecoration(color: Colors.blueGrey, borderRadius: BorderRadius.circular(20)))),
      ])))));
      final out = Directory('test/screenshots/v7_frames/${scenes[scene]}')..createSync(recursive: true);
      Uint8List? baseFrame;
      Future<void> capture(int ms) async {
        if (baseFrame == null) {
          final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(rootKey));
          final image = await boundary.toImage();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          baseFrame = data!.buffer.asUint8List();
          image.dispose();
        }
        File('${out.path}/${ms.toString().padLeft(3, '0')}ms.png').writeAsBytesSync(baseFrame!);
        expect(find.byType(Hero), findsNothing);
      }
      Rect previous = origin;
      await capture(0);
      expect(route.rectAt(0, const Size(412, 915)), origin);
      for (var ms = 40; ms <= 480; ms += 40) {
        progress = (ms / 360).clamp(0.0, 1.0);
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: RepaintBoundary(key: rootKey, child: Stack(children: [
          const Positioned.fill(child: ColoredBox(color: Colors.black)),
          Positioned.fromRect(rect: route.rectAt(progress, const Size(412, 915)), child: DecoratedBox(decoration: const BoxDecoration(color: Colors.blueGrey))),
        ])))));
        final next = route.rectAt(progress, const Size(412, 915));
        expect(next.width + .01, greaterThanOrEqualTo(previous.width));
        previous = next;
        await capture(ms);
      }
      for (var ms = 0; ms <= 440; ms += 40) {
        progress = (1 - ms / 320).clamp(0.0, 1.0);
        await tester.pumpWidget(MaterialApp(home: Scaffold(body: RepaintBoundary(key: rootKey, child: Stack(children: [
          const Positioned.fill(child: ColoredBox(color: Colors.black)),
          Positioned.fromRect(rect: route.rectAt(progress, const Size(412, 915)), child: DecoratedBox(decoration: const BoxDecoration(color: Colors.blueGrey))),
        ])))));
        await capture(480 + ms);
      }
      expect(route.rectAt(0, const Size(412, 915)), origin);
    }
  });
}
