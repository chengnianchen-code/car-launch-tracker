import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:car_launch_tracker/models/brand_rank.dart';
import 'package:car_launch_tracker/models/car.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BrandRank rank;
  setUpAll(() async {
    final json = jsonDecode(
      await rootBundle.loadString('assets/rank/brand_rank.json'),
    ) as Map<String, dynamic>;
    rank = BrandRank.fromJson(json);
  });

  Car car(String id, String brand, String name) => Car(
        id: id,
        brand: brand,
        model: name,
        name: name,
      );

  test('新势力按配置顺序置顶', () {
    final cars = [
      car('h', '鸿蒙智行', '车'),
      car('x', '小鹏', '车'),
      car('m', '小米', '车'),
      car('l', '理想', '车'),
      car('n', '蔚来', '车'),
    ]..sort(rank.compareCars);
    expect(cars.map((c) => c.id), ['n', 'l', 'm', 'x', 'h']);
  });

  test('括号中英文内容均规范化移除', () {
    expect(BrandRank.normalizeBrand('大众汽车(VOLKSWAGEN)'), '大众汽车');
    expect(BrandRank.normalizeBrand('阿维塔（AVATR）'), '阿维塔');
  });

  test('乐道归蔚来，问界归鸿蒙智行', () {
    expect(rank.groupOrder('乐道L90'), rank.groupOrder('蔚来'));
    expect(rank.groupOrder('问界M9'), rank.groupOrder('鸿蒙智行'));
  });

  test('未知品牌最后', () {
    expect(rank.groupOrder('某未知品牌'), greaterThan(rank.groupOrder('比亚迪')));
  });

  test('同厂商名次按品牌名、再车名、再 id 排序', () {
    final cars = [
      car('z', '比亚迪', '海豹'),
      car('a', '比亚迪', '海豹'),
      car('b', 'BYD', '秦'),
    ]..sort(rank.compareCars);
    expect(cars.map((c) => c.id), ['b', 'a', 'z']);
  });
}
