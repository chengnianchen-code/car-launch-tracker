import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:car_launch_tracker/models/car.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';
import 'package:car_launch_tracker/ui/app_scope.dart';
import 'package:car_launch_tracker/ui/soft_page_route.dart';
import 'package:car_launch_tracker/ui/widgets/calendar.dart';

Car _car(String id, String name) => Car(
  id: id,
  brand: '测试',
  model: name,
  name: name,
  stage: 'pending',
  imageUrl: null,
  params: const {},
  timeline: [
    TimelineEvent(
      type: 'preheat',
      date: DateTime(2026, 11, 12),
      confirmed: true,
      source: 'test',
    ),
  ],
);

void main() {
  testWidgets('日历多车入口转场关键帧截图', (tester) async {
    if (Platform.environment['RUN_SCREENSHOTS'] != '1') return;
    await tester.runAsync(() async {
      final output = Directory('test/screenshots/v6_calendar_gather')
        ..createSync(recursive: true);
      const rootKey = Key('gather-shot-root');
      final navigatorKey = GlobalKey<NavigatorState>();
      var pushed = false;
      final settings = SettingsStore();
      final repository = CarRepository(
        settings: settings,
        client: MockClient((_) async => http.Response('{}', 500)),
        cacheDirProvider: () async => Directory.systemTemp,
      );
      final cars = [_car('a', '测试甲'), _car('b', '测试乙')];
      await tester.pumpWidget(
        AppScope(
          repository: repository,
          settings: settings,
          imageProviderFactory: (_) =>
              const AssetImage('assets/snapshot/cars.json'),
          child: MaterialApp(
            navigatorKey: navigatorKey,
            builder: (context, child) =>
                RepaintBoundary(key: rootKey, child: child!),
            home: RepaintBoundary(
              child: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: LaunchCalendarCard(
                    eventDates: {'2026-11-12'},
                    initialMonth: DateTime(2026, 11),
                    selectedDate: DateTime(2026, 11, 12),
                    today: DateTime(2026, 11, 1),
                    dayCars: cars,
                    onSelectDate: (_) {},
                    onTapCar: (_) {},
                    onTapCarAt: (car, rect) {
                      if (pushed) return;
                      pushed = true;
                      navigatorKey.currentState!.push(
                        FocalPageRoute<void>(
                          focalRect: rect,
                          builder: (_) => const Scaffold(
                            backgroundColor: Color(0xff111318),
                            body: Center(child: Text('详情')),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(Hero), findsNothing);
      await tester.tap(find.text('测试甲'));
      for (final ms in [0, 90, 180, 300, 450, 600]) {
        if (ms > 0) {
          await tester.pump(
            Duration(
              milliseconds:
                  ms - ([0, 90, 180, 300, 450, 600].where((v) => v < ms).last),
            ),
          );
        } else {
          await tester.pump();
        }
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(rootKey),
        );
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await File('${output.path}/${ms.toString().padLeft(3, '0')}ms.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
      }
    });
  });
}
