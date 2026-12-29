import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import 'package:car_launch_tracker/main.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';
import 'package:car_launch_tracker/ui/settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final entry in {
    'ok': '成功',
    'partial': '部分来源异常',
    'rolled_back': '失败，已保留上一版',
    '': '暂无更新记录',
  }.entries) {
    testWidgets('设置显示 ${entry.value}，可测试静态数据源、刷新及恢复默认', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final dir = Directory.systemTemp.createTempSync('settings-test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final settings = SettingsStore();
      final calls = <String>[];
      const stamp = '2026-12-10T09:00:00+08:00';
      final repository = CarRepository(
        settings: settings,
        cacheDirProvider: () async => dir,
        client: MockClient((req) async {
          final file = req.url.pathSegments.last;
          calls.add('${req.method} /$file');
          final body = switch ('/$file') {
            '/cars.json' => {
              'generated_at': stamp,
              'schema_version': 5,
              'cars': [
                {
                  'id': 'test',
                  'name': '测试车型',
                  'verification': {'status': 'verified'},
                },
                if (calls.where((c) => c == 'GET /cars.json').length > 2)
                  {
                    'id': 'more',
                    'name': '新增车型',
                    'verification': {'status': 'verified'},
                  },
              ],
            },
            '/status.json' => {
              'checked_at': stamp,
              if (entry.key.isNotEmpty)
                'last_update': {
                  'status': entry.key,
                  'data_generated_at': stamp,
                },
            },
            _ => throw StateError('意外请求'),
          };
          return http.Response.bytes(
            utf8.encode(jsonEncode(body)),
            req.method == 'POST' ? 202 : 200,
          );
        }),
      );
      await repository.load();
      await tester.pumpWidget(
        CarLaunchApp(
          repository: repository,
          settings: settings,
          networkStatusCheck: () async => true,
          home: const SettingsScreen(),
        ),
      );
      await tester.pumpAndSettle();
      for (final (label, value) in [
        ('浅色', 'light'),
        ('深色', 'dark'),
        ('自动', 'auto'),
      ]) {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(await settings.themeMode(), value);
        if (value != 'auto') {
          expect(
            Theme.of(tester.element(find.byType(Scaffold))).brightness.name,
            value,
          );
        }
      }
      expect(find.textContaining('日出 / '), findsOneWidget);
      expect(find.text('收录共 1 辆'), findsOneWidget);
      expect(find.text('本周即将发布 0 辆'), findsOneWidget);
      expect(find.text('自动更新状态'), findsOneWidget);
      expect(find.text(entry.value), findsOneWidget);
      await tester.ensureVisible(find.text('测试连接'));
      await tester.tap(find.text('测试连接'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('连接成功 · cdn.jsdelivr.net · 1 辆'),
        findsOneWidget,
      );
      expect(find.text('通知 Mac 立即抓取'), findsNothing);
      await tester.ensureVisible(find.text('立即刷新数据'));
      await tester.tap(find.text('立即刷新数据'));
      await tester.pumpAndSettle();
      expect(find.text('收录共 2 辆'), findsOneWidget);
      expect(calls, [
        'GET /cars.json',
        'GET /status.json',
        'GET /cars.json',
        'GET /cars.json',
        'GET /status.json',
      ]);
      await tester.ensureVisible(find.text('当前版本 1.3.0 (build 4)'));
      expect(find.text('当前版本 1.3.0 (build 4)'), findsOneWidget);
      expect(find.textContaining('数据版本 v5'), findsOneWidget);
      await settings.setDataUrl('https://test.example/app');
      await tester.ensureVisible(find.text('恢复默认'));
      await tester.tap(find.text('恢复默认'));
      await tester.pumpAndSettle();
      expect(await settings.dataUrl(), SettingsStore.defaultDataUrl);
    });
  }
}
