// 车图统一深色底与完整展示；无图占位；url 覆盖。
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:car_launch_tracker/main.dart';
import 'package:car_launch_tracker/models/car.dart';
import 'package:car_launch_tracker/repository/car_repository.dart';
import 'package:car_launch_tracker/repository/settings_store.dart';
import 'package:car_launch_tracker/ui/theme.dart';
import 'package:car_launch_tracker/ui/widgets/car_image.dart';

final Uint8List kTinyPng = Uint8List.fromList([
  0x89,
  0x50,
  0x4E,
  0x47,
  0x0D,
  0x0A,
  0x1A,
  0x0A,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x48,
  0x44,
  0x52,
  0x00,
  0x00,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x01,
  0x08,
  0x06,
  0x00,
  0x00,
  0x00,
  0x1F,
  0x15,
  0xC4,
  0x89,
  0x00,
  0x00,
  0x00,
  0x0D,
  0x49,
  0x44,
  0x41,
  0x54,
  0x78,
  0x9C,
  0x62,
  0x00,
  0x01,
  0x00,
  0x00,
  0x05,
  0x00,
  0x01,
  0x0D,
  0x0A,
  0x2D,
  0xB4,
  0x00,
  0x00,
  0x00,
  0x00,
  0x49,
  0x45,
  0x4E,
  0x44,
  0xAE,
  0x42,
  0x60,
  0x82,
]);

Car makeCar({String? imageUrl}) =>
    Car(id: 't', brand: '测试', model: 'T', name: '测试 T', imageUrl: imageUrl);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> pumpImage(
    WidgetTester tester,
    Car car, {
    String? url,
    List<String>? requested,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('car_img_test_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final settings = SettingsStore();
    final repository = CarRepository(
      settings: settings,
      client: MockClient((req) async => http.Response('{"cars": []}', 200)),
      cacheDirProvider: () async => dir,
    );
    await tester.pumpWidget(
      CarLaunchApp(
        repository: repository,
        settings: settings,
        imageProviderFactory: (u) {
          requested?.add(u);
          return MemoryImage(kTinyPng);
        },
        home: Scaffold(
          body: SizedBox(
            width: 200,
            height: 100,
            child: CarImage(car: car, url: url),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('有图：默认完整展示 + 深色底（不裁切车身）', (tester) async {
    await pumpImage(tester, makeCar(imageUrl: 'https://example.com/a.png'));
    final img = tester.widget<Image>(find.byType(Image));
    expect(img.fit, BoxFit.contain);
    // 深色底容器包住图片
    final container = tester.widget<Container>(
      find
          .ancestor(of: find.byType(Image), matching: find.byType(Container))
          .first,
    );
    expect(container.color, tester.element(find.byType(CarImage)).colors.imageBg);
  });

  testWidgets('无图：显示占位（暂无图片）', (tester) async {
    await pumpImage(tester, makeCar());
    expect(find.byType(CarImagePlaceholder), findsOneWidget);
    expect(find.text('暂无图片'), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('url 覆盖：优先显示指定地址（如 miit.photo_url）', (tester) async {
    final requested = <String>[];
    await pumpImage(
      tester,
      makeCar(),
      url: 'https://example.com/miit.png',
      requested: requested,
    );
    expect(find.byType(Image), findsOneWidget);
    // 图片工厂拿到的地址是覆盖的 url（而非 car 的 image_url）
    expect(requested, ['https://example.com/miit.png']);
  });

  testWidgets('无网络时优先显示打包的工信部资产图', (tester) async {
    final requested = <String>[];
    await pumpImage(
      tester,
      makeCar(),
      url: 'images/miit/V7131943.jpg',
      requested: requested,
    );
    expect(find.byType(Image), findsOneWidget);
    final provider = tester.widget<Image>(find.byType(Image)).image;
    expect(provider, isA<ResizeImage>());
    expect((provider as ResizeImage).imageProvider, isA<AssetImage>());
    expect(requested, isEmpty);
  });

}
