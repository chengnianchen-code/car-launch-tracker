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
    testWidgets('设置显示 ${entry.value}，可测试连接、刷新和通知 Mac', (tester) async {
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
          calls.add('${req.method} ${req.url.path}');
          final body = switch (req.url.path) {
            '/cars.json' => {
              'generated_at': stamp,
              'cars': [
                if (calls.where((c) => c == 'GET /cars.json').length > 1)
                  {'id': 'test', 'name': '测试车型'},
              ],
            },
            '/status.json' => {
              if (entry.key.isNotEmpty)
                'last_update': {
                  'status': entry.key,
                  'data_generated_at': stamp,
                },
            },
            '/health' => {
              'ok': true,
              'ip': '192.168.29.120',
              'generated_at': stamp,
            },
            '/update/trigger' => {'message': '已触发 Mac 抓取'},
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
      expect(find.text('收录共 0 辆'), findsOneWidget);
      expect(find.text('本周即将发布 0 辆'), findsOneWidget);
      expect(find.text('自动更新状态'), findsOneWidget);
      expect(find.text(entry.value), findsOneWidget);
      await tester.ensureVisible(find.text('测试连接'));
      await tester.tap(find.text('测试连接'));
      await tester.pumpAndSettle();
      expect(find.textContaining('连接成功 · 192.168.29.120'), findsOneWidget);
      await tester.ensureVisible(find.text('通知 Mac 立即抓取'));
      await tester.tap(find.text('通知 Mac 立即抓取'));
      await tester.pumpAndSettle();
      expect(find.text('已触发 Mac 抓取'), findsOneWidget);
      await tester.tap(find.text('立即刷新数据'));
      await tester.pumpAndSettle();
      expect(find.text('收录共 1 辆'), findsOneWidget);
      expect(calls, [
        'GET /cars.json',
        'GET /status.json',
        'GET /health',
        'POST /update/trigger',
        'GET /cars.json',
        'GET /status.json',
      ]);
      await tester.ensureVisible(find.text('当前版本  1.1.0 (build 2)'));
      expect(find.text('当前版本  1.1.0 (build 2)'), findsOneWidget);
    });
  }
}
