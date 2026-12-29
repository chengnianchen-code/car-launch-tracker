import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:car_launch_tracker/main.dart';
import 'package:car_launch_tracker/models/car.dart';
import 'package:car_launch_tracker/models/categories.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';
import 'package:car_launch_tracker/ui/home_screen.dart';
import 'package:car_launch_tracker/ui/settings_screen.dart';
import 'package:car_launch_tracker/ui/detail_screen.dart';
import 'package:car_launch_tracker/ui/category_screen.dart';
import 'package:car_launch_tracker/ui/edit_screen.dart';
import 'package:car_launch_tracker/ui/miit_batch_screen.dart';
import 'package:car_launch_tracker/ui/motion/focal_rect.dart';
import 'package:car_launch_tracker/ui/theme.dart';

import 'fixtures/october_snapshot.dart';

void main() {
  for (final palette in [AppColors.light, AppColors.dark]) {
    testWidgets('六个页面采用指定主题 ${palette.brightness.name}', (tester) async {
      final json = octoberSnapshot();
      final data = CarsData.parse(json);
      final dir = Directory.systemTemp.createTempSync('theme-pages');
      addTearDown(() => dir.deleteSync(recursive: true));
      SharedPreferences.setMockInitialValues({
        'theme_mode': palette.brightness.name,
      });
      final store = SettingsStore();
      final repo = CarRepository(
        snapshotLoader: () async => json,
        settings: store,
        cacheDirProvider: () async => dir,
        client: MockClient(
          (req) async => http.Response(
            req.url.path.endsWith('/cars.json') ? json : '{"miit_pending":{}}',
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        ),
      );
      for (final page in [
        const HomeScreen(),
        CategoryScreen(category: categoryById('listed')!),
        MiitBatchScreen(batch: data.miitBatches.first),
        DetailScreen(car: data.cars.first),
        const EditScreen(),
        const SettingsScreen(),
      ]) {
        await tester.pumpWidget(
          CarLaunchApp(
            key: ValueKey(page.runtimeType),
            settings: store,
            repository: repo,
            home: page,
            networkStatusCheck: () async => true,
          ),
        );
        await tester.pumpAndSettle();
        final context = tester.element(find.byType(Scaffold).first);
        expect(Theme.of(context).scaffoldBackgroundColor, palette.bg);
        for (final origin in tester.widgetList<MotionOrigin>(
          find.byType(MotionOrigin),
        )) {
          expect(origin.color, palette.surface);
        }
        if (page is CategoryScreen) {
          expect(
            tester
                .widgetList<Material>(find.byType(Material))
                .any((m) => m.color == palette.surface),
            isTrue,
          );
        }
        if (page is DetailScreen) {
          expect(
            tester
                .widgetList<Text>(find.byType(Text))
                .where((t) => ['混动', '燃油', '纯电', '待确认'].contains(t.data))
                .any(
                  (t) => [
                    palette.hybridColor,
                    palette.iceColor,
                    palette.nevColor,
                    palette.gray,
                  ].contains(t.style?.color),
                ),
            isTrue,
          );
        }
      }
    });
  }
}
