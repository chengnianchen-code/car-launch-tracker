// 数据解析（真实快照）与阶段/排序/日历逻辑测试。
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:car_launch_tracker/models/car.dart';
import 'package:car_launch_tracker/models/stage.dart';

Future<CarsData> loadSnapshot() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final json = await rootBundle.loadString('assets/snapshot/cars.json');
  return CarsData.parse(json);
}

TimelineEvent ev(
  String type, {
  String? date,
  String? dateText,
  bool confirmed = true,
}) {
  return TimelineEvent(
    type: type,
    date: parseDate(date),
    dateText: dateText,
    confirmed: confirmed,
    source: 'autohome',
  );
}

Car car(String id, List<TimelineEvent> timeline) => Car(
      id: id,
      brand: '测试',
      model: id,
      name: id,
      timeline: timeline,
    );

void main() {
  final today = DateTime(2026, 10, 30);

  group('数据解析（真实快照）', () {
    test('快照结构完整、数据量合理', () async {
      final data = await loadSnapshot();
      expect(data.schemaVersion, 1);
      expect(data.generatedAt, isNotNull);
      expect(data.sources.length, greaterThanOrEqualTo(2));
      expect(data.sources.map((s) => s.id), containsAll(['miit', 'autohome']));
      expect(data.cars.length, greaterThan(200)); // 数据量会变化，只断言下限
      expect(data.cars.every((c) => c.id.isNotEmpty), isTrue);
      expect(data.cars.every((c) => c.name.isNotEmpty), isTrue);
    });

    test('抽查一台普通车：字段齐全', () async {
      final data = await loadSnapshot();
      final qin = data.cars.where((c) => c.id == '比亚迪-秦max').toList();
      expect(qin, hasLength(1));
      final c = qin.single;
      expect(c.brand, '比亚迪');
      expect(c.model, '秦MAX');
      expect(c.name, '比亚迪 秦MAX');
      expect(c.imageUrl, startsWith('http'));
      expect(c.stage, 'listed');
      expect(c.timeline.length, greaterThanOrEqualTo(3));
      expect(c.highlights, isNotEmpty);
      // 未确认节点存在（详情页"待确认"标签的数据基础）
      expect(c.timeline.any((t) => !t.confirmed), isTrue);
      // 来源追溯
      expect(c.fieldSources['name']?.source, 'autohome');
    });

    test('抽查一台工信部车：无图 + specs + 批次备注', () async {
      final data = await loadSnapshot();
      final miitCars =
          data.cars.where((c) => c.stage == 'miit').toList();
      expect(miitCars, isNotEmpty);
      final c = miitCars.first;
      expect(c.imageUrl, isNull);
      expect(c.images, isEmpty);
      expect(c.specs, isNotNull);
      expect(c.specs!.vehicleType, isNotNull);
      expect(c.specs!.company, isNotNull);
      final miitEvent = c.timeline.firstWhere((t) => t.type == 'miit');
      expect('${miitEvent.note ?? ''} ${miitEvent.dateText ?? ''}',
          contains('批'));
    });
  });

  group('isHappened（阶段规则 1）', () {
    test('date <= 今天 → 已发生', () {
      expect(isHappened(ev('listed', date: '2026-10-30'), today), isTrue);
      expect(isHappened(ev('listed', date: '2026-10-31'), today), isFalse);
      expect(isHappened(ev('listed', date: '2026-11-01'), today), isFalse);
    });

    test('date=null：date_text 含"将于"→ 未来；否则已发生', () {
      expect(isHappened(ev('listed', dateText: '将于11月上市'), today), isFalse);
      expect(isHappened(ev('listed', dateText: '11月上市'), today), isTrue);
      expect(isHappened(ev('presale', dateText: '预售'), today), isTrue);
    });
  });

  group('computeStage（SCHEMA 阶段规则）', () {
    test('规则1：取已发生节点中流程最靠后的', () {
      expect(
        computeStage([
          ev('miit', date: '2026-01-01'),
          ev('listed', date: '2026-08-20'),
        ], today),
        'listed',
      );
      expect(
        computeStage([
          ev('launch_event', date: '2026-10-12'),
          ev('presale', dateText: '预售'),
        ], today),
        'presale',
      );
    });

    test('规则2：全部未发生 → 最早未来节点的前一状态', () {
      // 未来上市 → 预热中
      expect(
        computeStage([ev('listed', date: '2026-11-01')], today),
        'teaser',
      );
      // 未来预售 → 发布会
      expect(
        computeStage([ev('presale', date: '2026-12-01')], today),
        'launch_event',
      );
      // 未来发布会 → 预热中
      expect(
        computeStage([ev('launch_event', date: '2026-11-20')], today),
        'teaser',
      );
      // 未来开售 → 已上市
      expect(
        computeStage([ev('on_sale', date: '2027-01-01')], today),
        'listed',
      );
      // 未来官图 → 已上工信部
      expect(
        computeStage([ev('official_images', date: '2026-11-02')], today),
        'miit',
      );
      // 多个未来节点：取日期最早的；date=null 的未来节点排最后
      expect(
        computeStage([
          ev('listed', dateText: '将于12月上市'),
          ev('presale', date: '2026-11-10'),
        ], today),
        'launch_event', // 最早未来 = presale(11-10)
      );
    });

    test('规则3：无节点 → null', () {
      expect(computeStage([], today), isNull);
    });
  });

  group('computeNextEvent', () {
    test('返回日期最早的未来节点；date=null 的未来节点排最后', () {
      final next = computeNextEvent([
        ev('presale', date: '2026-12-01'),
        ev('listed', dateText: '将于11月上市'),
        ev('launch_event', date: '2026-11-20'),
      ], today);
      expect(next?.type, 'launch_event');
      expect(next?.date, DateTime(2026, 11, 20));
    });

    test('只有 date=null 的未来节点 → 返回它', () {
      final next = computeNextEvent(
          [ev('listed', dateText: '将于11月上市')], today);
      expect(next?.type, 'listed');
      expect(next?.date, isNull);
    });

    test('无未来节点 → null', () {
      expect(
        computeNextEvent([ev('listed', date: '2026-08-20')], today),
        isNull,
      );
    });
  });

  group('sortByRecentActivity（最近动态排序）', () {
    test('有未来节点的在前，按未来日期升序', () {
      final a = car('a', [ev('listed', date: '2026-11-20')]);
      final b = car('b', [ev('listed', date: '2026-11-05')]);
      final c = car('c', [ev('listed', date: '2026-01-01')]); // 纯过去
      final sorted =
          sortByRecentActivity([c, a, b].map(_withNextEvent(today)).toList(), today);
      expect(sorted.map((x) => x.id).toList(), ['b', 'a', 'c']);
    });

    test('date=null 的未来节点排在日期确定之后', () {
      final a = car('a', [ev('listed', date: '2026-11-05')]);
      final b = car('b', [ev('listed', dateText: '将于12月上市')]);
      final sorted =
          sortByRecentActivity([b, a].map(_withNextEvent(today)).toList(), today);
      expect(sorted.map((x) => x.id).toList(), ['a', 'b']);
    });

    test('无未来节点：按最近节点日期倒序', () {
      final a = car('a', [ev('listed', date: '2026-09-10')]);
      final b = car('b', [ev('listed', date: '2026-10-20')]);
      final c = car('c', [ev('miit', date: '2026-08-01')]);
      final sorted =
          sortByRecentActivity([a, b, c].map(_withNextEvent(today)).toList(), today);
      expect(sorted.map((x) => x.id).toList(), ['b', 'a', 'c']);
    });

    test('快照整体排序稳定且首辆有未来节点', () async {
      final data = await loadSnapshot();
      final sorted = sortByRecentActivity(data.cars, DateTime(2026, 10, 12));
      expect(sorted.length, data.cars.length);
      expect(sorted.first.nextEvent, isNotNull);
    });
  });

  group('buildCalendarMarks / carsOnDate', () {
    test('发布会主色点，预售/上市/开售次色点，其他类型与 date=null 不标', () {
      final cars = [
        car('a', [
          ev('launch_event', date: '2026-10-12'),
          ev('miit', date: '2026-10-16'),
          ev('teaser', dateText: '将于11月预热'),
        ]),
        car('b', [ev('listed', date: '2026-10-12')]),
        car('c', [ev('on_sale', date: '2026-10-12')]),
      ];
      final marks = buildCalendarMarks(cars);
      expect(marks['2026-10-12']?.launch, isTrue);
      expect(marks['2026-10-12']?.other, isTrue);
      expect(marks['2026-10-16'], isNull); // miit 不进日历
      expect(marks.length, 1);
    });

    test('carsOnDate 按日期取车并排序', () {
      final cars = [
        car('b', [ev('listed', date: '2026-10-12')]),
        car('a', [ev('presale', date: '2026-10-12')]),
        car('c', [ev('listed', date: '2026-10-13')]),
      ];
      final on12 = carsOnDate(cars, DateTime(2026, 10, 12));
      expect(on12.map((x) => x.id).toList(), ['a', 'b']);
    });
  });

  group('CarFilter', () {
    Car withStage(String id, String? stage) => Car(
          id: id,
          brand: '测试',
          model: id,
          name: id,
          stage: stage,
        );

    test('各筛选项按阶段匹配', () {
      expect(CarFilter.all.matches(withStage('x', null)), isTrue);
      expect(
          CarFilter.upcoming.matches(withStage('x', 'launch_event')), isTrue);
      expect(CarFilter.upcoming.matches(withStage('x', 'teaser')), isTrue);
      expect(
          CarFilter.upcoming.matches(withStage('x', 'official_images')),
          isTrue);
      expect(CarFilter.upcoming.matches(withStage('x', 'presale')), isFalse);
      expect(CarFilter.presale.matches(withStage('x', 'presale')), isTrue);
      expect(CarFilter.listed.matches(withStage('x', 'listed')), isTrue);
      expect(CarFilter.listed.matches(withStage('x', 'on_sale')), isTrue);
      expect(CarFilter.miit.matches(withStage('x', 'miit')), isTrue);
      expect(CarFilter.miit.matches(withStage('x', 'listed')), isFalse);
    });
  });
}

/// 仓库合并后 nextEvent 已算好；测试里手动算一遍等价逻辑。
Car Function(Car) _withNextEvent(DateTime today) {
  return (c) => c.copyWith(
        nextEvent: computeNextEvent(c.timeline, today),
        clearNextEvent: computeNextEvent(c.timeline, today) == null,
      );
}
