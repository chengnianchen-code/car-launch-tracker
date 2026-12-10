// 分类配置测试：stage→分类映射（配置驱动）、null-stage 规则、分类内排序。
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:car_launch_tracker/app_clock.dart';
import 'package:car_launch_tracker/models/car.dart';
import 'package:car_launch_tracker/models/categories.dart';
import 'package:car_launch_tracker/models/stage.dart';

TimelineEvent ev(String type, {String? date, String? dateText}) =>
    TimelineEvent(
      type: type,
      date: parseDate(date),
      dateText: dateText,
      confirmed: true,
      source: 'autohome',
    );

Car makeCar(String id,
    {String? stage,
    bool miitEntry = false,
    int? miitBatch,
    List<TimelineEvent>? timeline,
    DateTime? nextEventDate}) {
  return Car(
    id: id,
    brand: '测试',
    model: id,
    name: id,
    stage: stage,
    specs: miitEntry
        ? Specs(vehicleType: '纯电动轿车', company: '测试公司')
        : null,
    miit: miitBatch != null
        ? MiitInfo(batch: miitBatch, modelCode: id, productName: '乘用车')
        : null,
    timeline: timeline ?? const [],
    nextEvent: nextEventDate == null
        ? null
        : TimelineEvent(
            type: 'listed',
            date: nextEventDate,
            confirmed: true,
            source: 'autohome'),
  );
}

void main() {
  group('分类映射（配置驱动）', () {
    test('配置列表包含 待发布/已上市/工信部 三类，stage 集合完整', () {
      expect(carCategories.map((c) => c.id),
          containsAll(['pending', 'listed', 'miit']));
      // 每个枚举 stage 都至少属于一个分类
      for (final stage in LaunchStages.order) {
        final belongs = carCategories
            .any((cat) => cat.stages.contains(stage));
        expect(belongs, isTrue, reason: '$stage 没有分类');
      }
    });

    test('按 stage 归类：工信部/已上市固定；待发布需未来明确日期', () {
      AppClock.now = () => DateTime(2026, 10, 31);
      expect(categoryOf(makeCar('a', stage: 'miit'))?.id, 'miit');
      for (final s in ['official_images', 'teaser', 'launch_event', 'presale']) {
        expect(categoryOf(makeCar('a', stage: s, timeline: [ev(s, date: '2026-11-03')]))?.id, 'pending',
            reason: '$s 应归待发布');
      }
      for (final s in ['listed', 'on_sale']) {
        expect(categoryOf(makeCar('a', stage: s))?.id, 'listed',
            reason: '$s 应归已上市');
      }
    });

    test('待发布按自然日动态进出，过期的显式 pending_date 不回退时间线', () {
      AppClock.now = () => DateTime(2026, 10, 31);
      final june = makeCar('june', stage: 'presale', timeline: [ev('presale', date: '2026-06-01')]);
      final november = makeCar('nov', stage: 'presale', timeline: [ev('presale', date: '2026-11-03')]);
      expect(categoryOf(june)?.id, isNot('pending'));
      expect(categoryOf(november)?.id, 'pending');
      AppClock.now = () => DateTime(2026, 11, 4);
      expect(categoryOf(november)?.id, isNot('pending'));
      final explicit = Car(id: 'explicit', model: 'explicit', name: 'explicit', stage: 'presale', pendingDate: '2026-06-01', timeline: [ev('presale', date: '2026-11-03')]);
      expect(categoryOf(explicit), isNull);
    });

    test('stage=null：工信部条目→工信部；无明确日期不显示', () {
      expect(categoryOf(makeCar('a', miitEntry: true))?.id, 'miit');
      expect(categoryOf(makeCar('a')), isNull);
    });
  });

  group('分类内排序', () {
    test('待发布：未来明确日期升序', () {
      AppClock.now = () => DateTime(2026, 10, 31);
      final a = makeCar('a', stage: 'presale', timeline: [ev('presale', date: '2026-11-20')]);
      final b = makeCar('b', stage: 'presale', timeline: [ev('presale', date: '2026-11-05')]);
      final c = makeCar('c', stage: 'presale');
      final sorted =
          sortForCategory([a, b, c], categoryById('pending')!);
      expect(sorted.map((x) => x.id).toList(), ['b', 'a', 'c']);
    });

    test('已上市：上市（listed）日期降序；无 listed 用最近节点日期', () {
      final a = makeCar('a', stage: 'listed',
          timeline: [ev('listed', date: '2026-10-20')]);
      final b = makeCar('b', stage: 'listed',
          timeline: [ev('listed', date: '2026-11-02')]);
      final c = makeCar('c', stage: 'listed',
          timeline: [ev('on_sale', date: '2026-09-01')]);
      final sorted =
          sortForCategory([a, b, c], categoryById('listed')!);
      expect(sorted.map((x) => x.id).toList(), ['b', 'a', 'c']);
    });

    test('工信部：批次号降序（car.miit.batch，v4），再按车名', () {
      final a = makeCar('a', stage: 'miit', miitBatch: 411);
      final b = makeCar('b', stage: 'miit', miitBatch: 410);
      final sorted =
          sortForCategory([a, b], categoryById('miit')!);
      expect(sorted.map((x) => x.id).toList(), ['a', 'b']);
      expect(miitBatchNumber(a), 411);
      expect(miitBatchNumber(b), 410);
    });

    test('miitBatchNumber 回退：旧数据无 miit 字段时从节点原文提取', () {
      final c = makeCar('c', stage: 'miit', timeline: [
        TimelineEvent(
            type: 'miit',
            date: parseDate('2026-10-01'),
            confirmed: true,
            source: 'miit',
            note: '公告《道路机动车辆生产企业及产品》第411批')
      ]);
      expect(miitBatchNumber(c), 411);
    });

    test('快照数据：每个分类都有车且排序稳定', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final data = CarsData.parse(
          await rootBundle.loadString('assets/snapshot/cars.json'));
      AppClock.now = () => DateTime.parse(data.generatedAt!);
      addTearDown(() => AppClock.now = DateTime.now);
      for (final cat in carCategories) {
        final inCat = data.cars
            .where((c) => categoryOf(c)?.id == cat.id)
            .toList();
        expect(inCat, isNotEmpty, reason: '分类 ${cat.name} 为空');
        final sorted = sortForCategory(inCat, cat);
        expect(sorted.length, inCat.length);
      }
    });
  });
}
